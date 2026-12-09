package app.withlogos.reader

import android.app.AlertDialog
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.InputType
import org.json.JSONObject
import java.net.InetAddress
import java.net.URI
import java.net.URL

internal class Protection(private val ui: ReaderActivity) {
    private val pin = PartnerPin(ui)
    private val account get() = ui.account
    private val service get() = Intent(ui, DnsTunnel::class.java)
    private fun test(): Pair<String, String> {
        fun lookup(name: String) = runCatching { InetAddress.getAllByName(name).toList() }.getOrDefault(emptyList())
        val control = lookup("example.com")
        val category = lookup("nudity.testcategory.com")
        return when {
            control.isEmpty() || control.any { it.isAnyLocalAddress } || category.isEmpty() -> "unknown" to "The check was inconclusive. Check your internet connection and try again."
            category.all { it.isAnyLocalAddress } -> "blocked" to "The filter blocked the harmless test site. The comparison site returned an address."
            else -> "open" to "The harmless test site was reachable. Check your filter settings."
        }
    }
    private var justChecked = false

    fun open(): Unit = with(ui) {
        content.setPadding(dp(17), dp(12), dp(17), dp(16))
        title("Protection")
        val mode = prefs.getString("dnsMode", null)
        val active = DnsTunnel.running
        val status = box()
        label("Website filter", 15, status, accent)
        label(when {
            active && DnsTunnel.upstreamUnavailable -> "DNS connection issue"
            active -> "Filter is enabled"
            mode != null -> "Filter is starting"
            else -> "Filter is off"
        }, 27, status)
        label(when {
            DnsTunnel.lockdown -> "Open Android VPN settings and turn off Block connections without VPN to restore ordinary internet access."
            active && DnsTunnel.upstreamUnavailable -> "The VPN is on, but its latest lookup failed. Check your connection and run the filter test."
            active && DnsTunnel.usingAccount -> "Logos DNS is selected. Eligible blocks can count in agreed partner reports."
            active && mode == "account" -> if (account.email == null) "The family filter is on. Sign in and select Logos DNS to resume partner block counts."
                else "The family filter is on. Select Logos DNS to resume partner block counts."
            active -> "Cloudflare for Families is selected. Blocks stay out of partner reports."
            mode != null -> "Android is starting the DNS connection."
            else -> "Set up the filter to block adult websites on this phone."
        }, 16, status)
        when {
            DnsTunnel.lockdown -> button("Open VPN settings", status, primary = true) { vpnSettings() }
            active -> button(checkTitle(), status, primary = true) { checkConnection() }
            else -> button(if (mode == null) "Set up website filter" else "Website filter settings", status, primary = true) { show(Page.FILTER) }
        }
        if (justChecked) prefs.getString("lastCheck", null)?.let { label(it, 15, status) }

        val options = box()
        listAction("App and website shield", options) { show(Page.SHIELD) }.setCompoundDrawablesWithIntrinsicBounds(0, 0, R.drawable.ic_chevron, 0)
        val apps = listOf("pauseApps", "pauseCategories").any { !prefs.getStringSet(it, emptySet()).isNullOrEmpty() }
        val sites = !prefs.getStringSet("pauseSites", emptySet()).isNullOrEmpty()
        val details = buildList {
            if (apps) add(if (appPauseEnabled(this@with)) "App pause on" else "App pause needs permission")
            if (sites) add(if (active) "Website rules on" else "Website rules need the filter")
        }
        label(details.ifEmpty { listOf("No apps or websites selected") }.joinToString(" · "), 15, options)
        divider(options)
        listAction("Accountability partner", options) { show(Page.PARTNERS) }.setCompoundDrawablesWithIntrinsicBounds(0, 0, R.drawable.ic_chevron, 0)
        if (active || DnsTunnel.lockdown) {
            divider(options)
            listAction("Website filter settings", options) { show(Page.FILTER) }.setCompoundDrawablesWithIntrinsicBounds(0, 0, R.drawable.ic_chevron, 0)
        }
    }

    private fun checkTitle() = if (account.email == null) "Test website filter" else "Test and save result"

    private fun checkConnection(): Unit = with(ui) {
        load({
            val result = test()
            var message = result.second
            if (account.email != null) {
                val saved = runCatching { account.connect(); account.request("account/devices/check", fields("installation" to account.installation(), "outcome" to result.first)) }
                message += if (saved.isSuccess) " Saved to your dashboard." else " Dashboard sync failed. Try again."
            }
            message
        }) {
            val time = java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT, java.text.DateFormat.SHORT).format(java.util.Date())
            prefs.edit().putString("lastCheck", "$time · $it").apply()
            justChecked = true
            show(page)
        }
    }

    fun filterSettings(): Unit = with(ui) {
        content.setPadding(dp(17), dp(12), dp(17), dp(16))
        title("Website filter settings")
        val mode = prefs.getString("dnsMode", null)
        val active = DnsTunnel.running
        sectionLabel("DNS provider")
        val controls = box()
        if (!active || mode != "family") listAction("Use family filter", controls) {
            if (mode == "account") pin.guard { prepare("family") } else prepare("family")
        }
        if (account.email != null) {
            if (!DnsTunnel.usingAccount) listAction("Use Logos DNS", controls) { prepare("account") }
            listAction("Reconnect this phone", controls) {
                val owner = account.owner
                load({
                    val device = account.connect(true)
                    if (mode == "account") verifyResolver(URL(device.getString("resolverURL"))) else null
                }) { replacement ->
                    if (account.owner == owner) {
                        if (replacement != null && prefs.getString("dnsMode", null) == "account") {
                            account.vault.set("resolver", replacement)
                            if (VpnService.prepare(this) == null) startForegroundService(service)
                            justChecked = false
                        }
                        show(Page.FILTER)
                        notice("Phone reconnected to your account.")
                    }
                }
            }
        } else listAction("Sign in for account protection", controls) { signIn(Page.FILTER) }
        if (!mode.isNullOrEmpty()) listAction("Remove filter", controls) {
            if (DnsTunnel.alwaysOn) vpnSettings()
            else pin.guard { confirm("Remove DNS protection?", "Android will resume its previous DNS settings. If Always-on VPN is enabled, turn it off in Android settings first.", "Remove") { stop(); refreshSoon() } }
        }
        listAction("Always-on VPN settings", controls) { vpnSettings() }
        label(if (DnsTunnel.lockdown) "Block connections without VPN is on. Turn it off in Android VPN settings to restore ordinary internet access."
            else "For automatic restart, turn on Always-on VPN for Logos in Android settings. Leave Block connections without VPN off. Logos routes only DNS.", 14)
        sectionLabel("Partner PIN")
        if (pin.enabled) listAction("Remove partner PIN") { pin.remove() }
        else listAction("Set up a partner PIN") { pin.setup() }
        sectionLabel("Connection check")
        val diagnostics = box()
        listAction(checkTitle(), diagnostics) { checkConnection() }
        prefs.getString("lastCheck", null)?.let { label(it, 15, diagnostics) }
        label("A browser’s own secure DNS or another VPN can affect coverage.", 14, diagnostics)
        if (account.email == null) listAction("Dashboard connection") { show(Page.PAIR) }
    }
    private fun vpnSettings() = with(ui) {
        confirm("Open Android VPN settings?", "Choose Logos and turn on Always-on VPN to restart protection after reboot. Leave Block connections without VPN off so websites and other apps can connect.", "Open settings") {
            val settings = Intent(Settings.ACTION_VPN_SETTINGS)
            if (settings.resolveActivity(packageManager) != null) startActivity(settings)
            else startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS))
        }
    }
    private fun verifyResolver(endpoint: URL): String {
        require(endpoint.protocol == "https" && endpoint.userInfo == null) { "Account DNS is unavailable." }
        val labels = "nudity.testcategory.com".split('.')
        val q = byteArrayOf(0, 1, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0) +
            labels.flatMap { listOf(it.length.toByte()) + it.toByteArray().toList() }.toByteArray() + byteArrayOf(0, 0, 1, 0, 1)
        val response = dnsExchange(endpoint, q) { error("Reconnect this phone before selecting Logos DNS.") }
        require(response.size >= q.size + 16 && response.takeLast(6) == listOf<Byte>(0, 4, 0, 0, 0, 0)) {
            "The resolver did not block the safe test. Try again."
        }
        return endpoint.toString()
    }
    private fun prepare(mode: String) = with(ui) {
        val provider = if (mode == "family") "Cloudflare for Families" else "Logos DNS"
        confirm("Enable $provider?", "Android will route system DNS queries to $provider over HTTPS. " +
            (if (mode == "account") "Eligible blocks can contribute to agreed partner reports. If sign-in expires, Cloudflare for Families keeps filtering and partner block counts pause." else "This filter sends no partner reports."), "Continue") {
            load({
                val endpoint = if (mode == "account") {
                    val value = account.connect().optString("resolverURL")
                    val url = URL(value)
                    require(url.protocol == "https" && url.userInfo == null) { "Account DNS is unavailable." }
                    url
                } else URL(familyDns)
                verifyResolver(endpoint)
            }) { url ->
                if (mode == "account") account.vault.set("resolver", url)
                pendingFilter = mode
                val permission = VpnService.prepare(this)
                if (permission != null) startActivityForResult(permission, 61) else activate()
            }
        }
    }
    fun activate(): Unit = with(ui) {
        if (pendingFilter !in listOf("family", "account") || (pendingFilter == "account" && account.email == null)) return@with
        prefs.edit().putString("dnsMode", pendingFilter).apply()
        pendingFilter = ""; justChecked = false; startForegroundService(service); show(Page.PROTECTION); refreshSoon()
    }
    fun stop() { justChecked = false; ui.prefs.edit().remove("dnsMode").apply(); ui.stopService(service) }
    private fun refreshSoon() { Handler(Looper.getMainLooper()).postDelayed({ if (!ui.isDestroyed && ui.page in setOf(Page.PROTECTION, Page.FILTER)) ui.show(ui.page) }, 700) }

    fun shield(): Unit = with(ui) {
        title("App and website shield")
        val enabled = appPauseEnabled(this)
        val chosen = prefs.getStringSet("pauseApps", emptySet()).orEmpty()
        label("App pause", 22)
        label("Show a Logos pause screen when a selected app opens. Logos uses Android Accessibility to match the app name on this phone. Screen contents are never read or sent.")
        button("Choose apps · ${chosen.size}") { picker() }
        button(if (enabled) "Manage app pause permission" else "Enable app pause") {
            confirm("Open Accessibility settings?", "Choose Logos app pause and enable it to pause your selected apps. You can turn it off here anytime.", "Open settings") {
                startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            }
        }
        val categories = prefs.getStringSet("pauseCategories", emptySet()).orEmpty()
        button("Choose app categories · ${categories.size}") { categoryPicker() }
        if (chosen.isNotEmpty() || categories.isNotEmpty()) button("Clear app selections") {
            pin.guard {
                prefs.edit().remove("pauseApps").remove("pauseCategories").apply()
                ProtectionCheckIn.changed(this); show(page)
            }
        }
        label("Website shield", 22)
        label("Block additional domains on this phone while a Logos DNS filter is active. Android browsers show a connection error for blocked HTTPS sites.")
        val domains = prefs.getStringSet("pauseSites", emptySet()).orEmpty()
        val field = input("Domain, e.g. example.org", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI)
        button("Add domain") {
            val domain = field.text.toString().trim().lowercase().trimEnd('.')
            if (!Regex("(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}").matches(domain)) { notice("Enter a domain name."); return@button }
            prefs.edit().putStringSet("pauseSites", domains + domain).apply(); show(page)
        }
        domains.sorted().forEach { site -> button("Remove $site") { pin.guard { prefs.edit().putStringSet("pauseSites", domains - site).apply(); show(page) } } }
    }
    private fun picker(): Unit = with(ui) {
        val apps = selectableApps(this)
        val selected = prefs.getStringSet("pauseApps", emptySet()).orEmpty().toMutableSet()
        AlertDialog.Builder(this).setTitle("Choose apps")
            .setMultiChoiceItems(apps.map { it.loadLabel(packageManager) }.toTypedArray(),
                apps.map { it.activityInfo.packageName in selected }.toBooleanArray()) { _, i, yes ->
                val pkg = apps[i].activityInfo.packageName
                if (yes) selected.add(pkg) else selected.remove(pkg)
            }.setNegativeButton("Cancel", null).setPositiveButton("Save") { _, _ ->
                saveSelection("pauseApps", selected)
            }.show()
    }
    private fun categoryPicker(): Unit = with(ui) {
        val categories = selectableApps(this).map { it.activityInfo.applicationInfo.category }.distinct().filter { it >= 0 }
            .mapNotNull { id -> android.content.pm.ApplicationInfo.getCategoryTitle(this, id)?.let { id.toString() to it.toString() } }.sortedBy { it.second }
        if (categories.isEmpty()) { notice("Installed apps have no declared categories. Use Choose apps instead."); return@with }
        val selected = prefs.getStringSet("pauseCategories", emptySet()).orEmpty().toMutableSet()
        AlertDialog.Builder(this).setTitle("Choose app categories")
            .setMultiChoiceItems(categories.map { it.second }.toTypedArray(), categories.map { it.first in selected }.toBooleanArray()) { _, i, checked ->
                if (checked) selected.add(categories[i].first) else selected.remove(categories[i].first)
            }.setNegativeButton("Cancel", null).setPositiveButton("Save") { _, _ ->
                saveSelection("pauseCategories", selected)
            }.show()
    }
    private fun saveSelection(key: String, selection: Set<String>) = with(ui) {
        val save = {
            prefs.edit().putStringSet(key, selection.toSet()).apply()
            ProtectionCheckIn.changed(this)
            show(page)
        }
        if (selection.containsAll(prefs.getStringSet(key, emptySet()).orEmpty())) save() else pin.guard(save)
    }
    fun pair(): Unit = with(ui) {
        title("Dashboard connection")
        val paired = account.vault.get("paired")?.let(::JSONObject)
        if (paired != null) {
            label(paired.getString("name"), 22)
            label("Share a safe test result with your dashboard.")
            button("Run and share safe check") {
                load({ val result = test(); Api.request("device/checks", fields("outcome" to result.first), paired.getString("credential")); result.second }) { notice("Sent to your dashboard. $it") }
            }
            button("Forget connection") { account.vault.set("paired", null); show(page) }
        } else {
            label("Paste a pairing pass from Devices on your Logos dashboard.")
            val input = input("Pairing pass", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
            button("Connect device") {
                val pass = runCatching { URI(input.text.toString().trim()) }.getOrNull()
                if (pass == null || pass.scheme != "https" || pass.rawAuthority != URI(origin).rawAuthority || pass.rawPath !in listOf("", "/") ||
                    pass.rawQuery != null || !Regex("[a-zA-Z0-9_-]{43}").matches(pass.rawFragment.orEmpty())) { notice("Use a pairing pass from your Logos dashboard."); return@button }
                load({ Api.request("device/pair", fields("code" to pass.rawFragment)) as JSONObject }) {
                    account.vault.set("paired", it.toString()); show(page)
                }
            }
        }
    }
}
