package app.withlogos.reader

import android.app.*
import android.content.Intent
import android.net.*
import android.os.Build
import android.os.Handler
import android.os.ParcelFileDescriptor
import android.system.Os
import android.system.OsConstants
import android.system.StructPollfd
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.URL
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection

internal const val familyDns = "https://family.cloudflare-dns.com/dns-query"
internal fun dnsExchange(url: URL, query: ByteArray, network: Network? = null, onDisconnected: (() -> Unit)? = null): ByteArray {
    require(url.protocol == "https")
    val connection = (network?.openConnection(url) ?: url.openConnection()) as HttpsURLConnection
    try {
        connection.instanceFollowRedirects = false
        connection.connectTimeout = 5500
        connection.readTimeout = 7000
        connection.requestMethod = "POST"
        connection.doOutput = true
        connection.setRequestProperty("Accept", "application/dns-message")
        connection.setRequestProperty("Content-Type", "application/dns-message")
        connection.outputStream.use { it.write(query) }
        check(connection.responseCode == 200 && connection.contentType?.substringBefore(';') == "application/dns-message") { "Resolver unavailable." }
        val answer = connection.inputStream.use { input ->
            val out = java.io.ByteArrayOutputStream()
            val buf = ByteArray(2048)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                require(out.size() + n <= 65507)
                out.write(buf, 0, n)
            }
            out.toByteArray()
        }
        require(answer.size >= 12 && answer[0] == query[0] && answer[1] == query[1] && answer[2].toInt() and 128 != 0)
        if (connection.getHeaderField("X-Logos-Reporting") == "disconnected") onDisconnected?.invoke()
        return answer
    } finally { connection.disconnect() }
}

// The only routed destination is the virtual IPv4 nameserver. AAAA queries use the same path.
internal object DnsPacket {
    private fun word(b: ByteArray, i: Int) = ((b[i].toInt() and 255) shl 8) or (b[i + 1].toInt() and 255)
    private fun put(b: ByteArray, i: Int, n: Int) { b[i] = (n ushr 8).toByte(); b[i+1] = n.toByte() }
    fun query(packet: ByteArray): ByteArray? {
        if (packet.size < 40 || packet[0].toInt() != 0x45 || packet[9].toInt() != 17 ||
            word(packet, 6) and 0x3fff != 0 || word(packet, 2) != packet.size || word(packet, 22) != 53 ||
            word(packet, 24) != packet.size - 20 || packet[30].toInt() and 128 != 0) return null
        return packet.copyOfRange(28, packet.size)
    }
    fun localDenial(query: ByteArray, sites: Set<String>): ByteArray? {
        if (sites.isEmpty() || query.size < 17 || word(query, 4) != 1) return null
        val labels = mutableListOf<String>()
        var at = 12
        while (at < query.size) {
            val length = query[at++].toInt() and 255
            if (length == 0) break
            if (length > 63 || at + length > query.size) return null
            labels.add(String(query, at, length, Charsets.US_ASCII))
            at += length
        }
        if (at + 4 > query.size) return null
        val domain = labels.joinToString(".").lowercase()
        if (sites.none { domain == it || domain.endsWith(".$it") }) return null
        return query.copyOf(at + 4).also {
            it[2] = (0x80 or (it[2].toInt() and 1)).toByte()
            it[3] = 0x83.toByte()
            put(it, 6, 0); put(it, 8, 0); put(it, 10, 0)
        }
    }
    fun failure(query: ByteArray): ByteArray = query.copyOf().also {
        it[2] = (0x80 or (it[2].toInt() and 1)).toByte()
        it[3] = 0x82.toByte()
        // No answer or authority records. Preserve the question and any EDNS additional record.
        put(it, 6, 0); put(it, 8, 0)
    }
    fun response(packet: ByteArray, dns: ByteArray): ByteArray {
        val out = ByteArray(28 + dns.size)
        out[0] = 0x45; put(out, 2, out.size); out[8] = 64; out[9] = 17
        packet.copyInto(out, 12, 16, 20); packet.copyInto(out, 16, 12, 16)
        put(out, 20, 53); put(out, 22, word(packet, 20)); put(out, 24, dns.size + 8)
        dns.copyInto(out, 28)
        var sum = 0
        for (i in 0 until 20 step 2) sum += word(out, i)
        while (sum > 65535) sum = (sum and 65535) + (sum ushr 16)
        put(out, 10, sum.inv())
        return out
    }
}

internal data class ResolverChoice(val accountUrl: URL?, val expiresAt: Long = 0) {
    fun usesAccount(now: Long) = accountUrl != null && now < expiresAt
    fun endpoint(now: Long): URL = if (usesAccount(now)) requireNotNull(accountUrl) else family
    companion object { val family = URL(familyDns) }
}

private fun resolverChoice(context: android.content.Context, mode: String?): ResolverChoice {
    if (mode != "account") return ResolverChoice(null)
    val account = Account(context)
    val session = account.active ?: return ResolverChoice(null)
    return ResolverChoice(account.vault.get("resolver")?.let(::URL), session.getLong("expires_at"))
}

class DnsTunnel : VpnService() {
    companion object {
        @Volatile internal var running = false
            private set
        @Volatile internal var usingAccount = false
            private set
        @Volatile internal var upstreamUnavailable = false
            private set
        @Volatile private var service: DnsTunnel? = null
        internal val lockdown get() = Build.VERSION.SDK_INT >= 29 && service?.isLockdownEnabled == true
        internal val alwaysOn get() = Build.VERSION.SDK_INT >= 29 && service?.isAlwaysOn == true
        internal var onStateChanged: (() -> Unit)? = null

        internal fun restore(context: android.content.Context) {
            val prefs = context.getSharedPreferences("logos", 0)
            if (running || prefs.getString("dnsMode", "") !in listOf("family", "account")) return
            if (prepare(context) != null) {
                prefs.edit().remove("dnsMode").apply()
                ProtectionCheckIn.changed(context)
                return
            }
            try { context.startForegroundService(Intent(context, DnsTunnel::class.java)) }
            catch (_: IllegalStateException) { /* Android can defer background starts until the app opens. */ }
        }
    }
    private val handler by lazy { Handler(mainLooper) }
    private var retryDelay = 2000L
    private val restart = Runnable { configure() }
    private val prefs by lazy { getSharedPreferences("logos", 0) }
    private val launch by lazy {
        PendingIntent.getActivity(this, 2, Intent(this, ReaderActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
    }
    @Volatile private var choice = ResolverChoice(null)
    @Volatile private var tun: ParcelFileDescriptor? = null
    private val upstream = ThreadPoolExecutor(4, 4, 0, TimeUnit.SECONDS, ArrayBlockingQueue(48),
        ThreadPoolExecutor.CallerRunsPolicy())

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        service = this
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("filter", "DNS protection", NotificationManager.IMPORTANCE_LOW))
        startForeground(80, notification("Starting DNS protection…"))
        if (!prefs.contains("dnsMode") && (intent?.action == SERVICE_INTERFACE ||
                (Build.VERSION.SDK_INT >= 29 && isAlwaysOn))) {
            prefs.edit().putString("dnsMode", "family").apply()
        }
        return if (configure()) START_STICKY else START_NOT_STICKY
    }

    private fun configure(): Boolean {
        handler.removeCallbacks(restart)
        val mode = prefs.getString("dnsMode", "")
        if (mode !in listOf("account", "family")) { stopSelf(); return false }
        if (prepare(this) != null) {
            prefs.edit().remove("dnsMode").apply()
            stopSelf()
            return false
        }
        try {
            val resolver = runCatching { resolverChoice(this, mode) }
            choice = resolver.getOrDefault(ResolverChoice(null))
            if (tun == null) {
                val descriptor = requireNotNull(Builder().setSession("Logos DNS").setMtu(32767)
                    .addAddress("192.0.2.1", 32).addRoute("192.0.2.2", 32).addDnsServer("192.0.2.2")
                    .allowFamily(OsConstants.AF_INET6).setConfigureIntent(launch).establish())
                tun = descriptor
                Thread({ forward(descriptor) }, "Logos DNS").start()
            }
            if (resolver.isFailure) retry() else {
                retryDelay = 2000L
                updateStatus()
            }
        } catch (_: Exception) {
            choice = ResolverChoice(null)
            retry()
        }
        return true
    }

    private fun notification(detail: String) = Notification.Builder(this, "filter")
        .setSmallIcon(R.drawable.notification_shield).setContentTitle("Logos protection")
        .setContentText(detail).setContentIntent(launch).setOngoing(true).build()

    private val refresh = Runnable { updateStatus() }
    private fun updateStatus() {
        handler.removeCallbacks(refresh)
        val now = System.currentTimeMillis() / 1000
        running = tun != null
        usingAccount = running && choice.usesAccount(now)
        val detail = when {
            upstreamUnavailable && running -> "DNS connection issue · check your network"
            lockdown -> "Turn off Block connections without VPN in Android VPN settings."
            !running -> "Waiting to restart DNS protection…"
            usingAccount -> "Logos DNS"
            prefs.getString("dnsMode", "") == "account" -> "Family filter active · partner block counts paused"
            else -> "Cloudflare for Families"
        }
        getSystemService(NotificationManager::class.java).notify(80, notification(detail))
        onStateChanged?.invoke()
        ProtectionCheckIn.changed(this)
        if (usingAccount) handler.postDelayed(refresh, choice.expiresAt * 1000 - System.currentTimeMillis())
    }

    private fun retry() {
        updateStatus()
        handler.removeCallbacks(restart)
        handler.postDelayed(restart, retryDelay)
        retryDelay = (retryDelay * 2).coerceAtMost(60000)
    }

    private fun upstreamStatus(selected: ResolverChoice, failed: Boolean) {
        if (upstreamUnavailable != failed) handler.post {
            if (choice === selected && upstreamUnavailable != failed && tun != null) {
                upstreamUnavailable = failed
                updateStatus()
            }
        }
    }

    private fun forward(fd: ParcelFileDescriptor) {
        val cm = getSystemService(ConnectivityManager::class.java)
        val input = FileInputStream(fd.fileDescriptor)
        val output = FileOutputStream(fd.fileDescriptor)
        val poll = StructPollfd().apply { this.fd = fd.fileDescriptor; events = OsConstants.POLLIN.toShort() }
        val buffer = ByteArray(32767)
        try {
            while (tun === fd) {
                if (Os.poll(arrayOf(poll), 750) == 0) continue
                val n = input.read(buffer)
                if (n <= 0) break
                val packet = buffer.copyOf(n)
                val query = DnsPacket.query(packet) ?: continue
                upstream.execute {
                    if (tun !== fd) return@execute
                    val local = DnsPacket.localDenial(query, getSharedPreferences("logos", 0).getStringSet("pauseSites", emptySet()).orEmpty())
                    val selected = choice
                    val answer = local ?: runCatching {
                        val physical = cm.allNetworks.filter { net ->
                            cm.getNetworkCapabilities(net)?.let { it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) &&
                                it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) } == true
                        }.maxByOrNull { net ->
                            val c = cm.getNetworkCapabilities(net)
                            (if (c?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true) 2 else 0) +
                                (if (c?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) 1 else 0)
                        } ?: error("No upstream connection")
                        dnsExchange(selected.endpoint(System.currentTimeMillis() / 1000), query, physical) {
                            handler.post {
                                if (choice === selected && selected.accountUrl != null) {
                                    val vault = Vault(this)
                                    if (vault.get("resolver") == selected.accountUrl.toString()) vault.set("resolver", null)
                                    configure()
                                }
                            }
                        }.also {
                            require(it.size <= buffer.size - 28)
                            upstreamStatus(selected, (it[3].toInt() and 15) == 2)
                        }
                    }.getOrElse {
                        upstreamStatus(selected, true)
                        DnsPacket.failure(query)
                    }
                    synchronized(output) { if (tun === fd) runCatching { output.write(DnsPacket.response(packet, answer)) } }
                }
            }
        } catch (_: Exception) {
            // Closing the tunnel wakes its reader on stop or network replacement.
        } finally {
            handler.post {
                if (tun === fd) { tun = null; fd.close(); retry() }
            }
        }
    }
    override fun onRevoke() {
        handler.post { prefs.edit().remove("dnsMode").apply(); stopSelf() }
    }
    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        running = false
        upstreamUnavailable = false
        usingAccount = false
        service = null
        val old = tun
        tun = null
        old?.close()
        upstream.shutdownNow()
        stopForeground(STOP_FOREGROUND_REMOVE)
        onStateChanged?.invoke()
        ProtectionCheckIn.changed(this)
        super.onDestroy()
    }
}
