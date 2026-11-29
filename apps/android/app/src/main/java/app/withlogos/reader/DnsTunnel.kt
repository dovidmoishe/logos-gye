package app.withlogos.reader

import android.app.*
import android.content.Intent
import android.net.*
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
internal fun dnsExchange(url: URL, query: ByteArray, network: Network? = null): ByteArray {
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

class DnsTunnel : VpnService() {
    companion object {
        @Volatile internal var running = false
        internal fun restore(context: android.content.Context) {
            val mode = context.getSharedPreferences("logos", 0).getString("dnsMode", "")
            if (!running && mode in listOf("family", "account") && prepare(context) == null) {
                context.startForegroundService(Intent(context, DnsTunnel::class.java))
            }
        }
    }
    @Volatile private var tun: ParcelFileDescriptor? = null
    private val upstream = ThreadPoolExecutor(4, 4, 0, TimeUnit.SECONDS, ArrayBlockingQueue(48),
        ThreadPoolExecutor.CallerRunsPolicy())
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = getSharedPreferences("logos", 0)
        val mode = prefs.getString("dnsMode", "")
        if (mode !in listOf("family", "account") || prepare(this) != null) { stopSelf(); return START_NOT_STICKY }
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("filter", "DNS protection", NotificationManager.IMPORTANCE_LOW))
        val launch = PendingIntent.getActivity(this, 2, Intent(this, ReaderActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val n = Notification.Builder(this, "filter").setSmallIcon(R.drawable.notification_shield).setContentTitle("Logos protection")
            .setContentText(if (mode == "family") "Cloudflare for Families" else "Logos DNS").setContentIntent(launch).setOngoing(true).build()
        startForeground(80, n)
        val result = runCatching {
            val endpoint = if (mode == "family") URL(familyDns) else {
                val account = Account(this)
                check(account.active != null)
                URL(requireNotNull(account.vault.get("resolver")))
            }
            val descriptor = requireNotNull(Builder().setSession("Logos DNS").setMtu(32767)
                .addAddress("192.0.2.1", 32).addRoute("192.0.2.2", 32).addDnsServer("192.0.2.2")
                .allowFamily(OsConstants.AF_INET6).setConfigureIntent(launch).establish())
            tun?.close()
            tun = descriptor
            running = true
            val expiry = if (mode == "account") Account(this).active?.getLong("expires_at") ?: 0L else Long.MAX_VALUE
            Thread({ forward(descriptor, endpoint, expiry) }, "Logos DNS").start()
        }
        if (result.isFailure) { prefs.edit().remove("dnsMode").apply(); stopSelf(); return START_NOT_STICKY }
        return START_STICKY
    }
    private fun forward(fd: ParcelFileDescriptor, endpoint: URL, expires: Long) {
        val cm = getSystemService(ConnectivityManager::class.java)
        val input = FileInputStream(fd.fileDescriptor)
        val output = FileOutputStream(fd.fileDescriptor)
        val poll = StructPollfd().apply { this.fd = fd.fileDescriptor; events = OsConstants.POLLIN.toShort() }
        val buffer = ByteArray(32767)
        try {
            while (tun === fd && System.currentTimeMillis() / 1000 < expires) {
                if (Os.poll(arrayOf(poll), 750) == 0) continue
                val n = input.read(buffer)
                if (n <= 0) break
                val packet = buffer.copyOf(n)
                val query = DnsPacket.query(packet) ?: continue
                upstream.execute {
                    if (tun !== fd || System.currentTimeMillis() / 1000 >= expires) return@execute
                    val local = DnsPacket.localDenial(query, getSharedPreferences("logos", 0).getStringSet("pauseSites", emptySet()).orEmpty())
                    val answer = local ?: runCatching {
                        val physical = cm.allNetworks.filter { net ->
                            cm.getNetworkCapabilities(net)?.let { it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) &&
                                it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) } == true
                        }.maxByOrNull { net ->
                            val c = cm.getNetworkCapabilities(net)
                            (if (c?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true) 2 else 0) +
                                (if (c?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) 1 else 0)
                        } ?: error("No upstream connection")
                        dnsExchange(endpoint, query, physical).also { require(it.size <= buffer.size - 28) }
                    }.getOrElse { DnsPacket.failure(query) }
                    synchronized(output) { if (tun === fd) runCatching { output.write(DnsPacket.response(packet, answer)) } }
                }
            }
        } catch (_: Exception) {
            // Closing the tunnel wakes its reader on stop or network replacement.
        } finally {
            runOnUiThreadIfCurrent(fd)
        }
    }
    private fun runOnUiThreadIfCurrent(fd: ParcelFileDescriptor) {
        android.os.Handler(mainLooper).post { if (tun === fd) stopSelf() }
    }
    override fun onRevoke() { getSharedPreferences("logos", 0).edit().remove("dnsMode").apply(); stopSelf() }
    override fun onDestroy() {
        running = false
        val old = tun
        tun = null
        old?.close()
        upstream.shutdownNow()
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
