package app.withlogos.reader

import android.app.AlertDialog
import android.content.ComponentName
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.InputType
import android.view.accessibility.AccessibilityManager
import org.json.JSONObject
import java.net.InetAddress
import java.net.URI
import java.net.URL

internal class Protection(private val ui: ReaderActivity) {
    private val account get() = ui.account
    private val service get() = Intent(ui, DnsTunnel::class.java)
    private fun test(): Pair<String, String> {
        fun lookup(name: String) = runCatching { InetAddress.getAllByName(name).toList() }.getOrDefault(emptyList())
        val control = lookup("example.com")
        val category = lookup("nudity.testcategory.com")
        return when {
            control.isEmpty() || control.any { it.isAnyLocalAddress } || category.isEmpty() -> "unknown" to "Inconclusive. Check connectivity and try again."
            category.all { it.isAnyLocalAddress } -> "blocked" to "The safe category test was blocked and the control domain resolved."
            else -> "open" to "The safe category test returned a reachable address. Check your DNS or VPN selection."
        }
    }
    fun open(): Unit = with(ui) {
        title("Protection")
        val panel = box()
        val mode = prefs.getString("dnsMode", "")
        val active = DnsTunnel.running
        label(if (active) "Filter active" else "Filter off", 26, panel)
        label(if (active && mode == "account") "Logos DNS · eligible blocks can count under a partner agreement."
            else "Cloudflare for Families filters adult and malware domains. Its blocks stay out of partner reports.", 16, panel)
        if (!active || mode != "family") button("Use family filter", panel) { prepare("family") }
        if (account.email != null) {
            if (!active || mode != "account") button("Use Logos DNS", panel) { prepare("account") }
            button("Reconnect this phone") { load({ account.connect(true) }) { notice("Phone connected to your account.") } }
        } else button("Sign in for account protection") { signIn(Page.PROTECTION) }
        if (active) button("Remove filter") { confirm("Remove DNS protection?", "Android will resume its previous DNS settings.", "Remove") { stop(); refreshSoon() } }
        button("Run safe connection check", primary = true) {
            load({
                val result = test()
                var message = result.second
                if (account.email != null) {
                    val saved = runCatching { account.connect(); account.request("account/devices/check", fields("installation" to account.installation(), "outcome" to result.first)) }
                    message += if (saved.isSuccess) " Saved to your dashboard." else " Dashboard sync failed. Try again."
                }
                message
            }) { prefs.edit().putString("lastCheck", it).apply(); show(page) }
        }
        prefs.getString("lastCheck", null)?.let { label(it, 15) }
        button("App and website shield") { show(Page.SHIELD) }
        button("Accountability partner") { show(Page.PARTNERS) }
        if (account.email == null) button("Dashboard pairing pass") { show(Page.PAIR) }
        label("A browser’s own secure DNS or another VPN can affect coverage.", 14)
    }
    private fun prepare(mode: String) = with(ui) {
        val provider = if (mode == "family") "Cloudflare for Families" else "Logos DNS"
        confirm("Enable $provider?", "Android will route system DNS queries to $provider over HTTPS. " +
            (if (mode == "account") "Eligible blocks can contribute to agreed partner reports." else "This filter sends no partner reports."), "Continue") {
            load({
                val endpoint = if (mode == "account") {
                    val value = account.connect().optString("resolverURL")
                    val url = URL(value)
                    require(url.protocol == "https" && url.userInfo == null) { "Account DNS is unavailable." }
                    url
                } else URL(familyDns)
                // Verify the chosen resolver before asking Android to replace an active filter.
                val q = byteArrayOf(0, 1, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0) +
                    "nudity.testcategory.com".split('.').flatMap { listOf(it.length.toByte()) + it.toByteArray().toList() }.toByteArray() +
                    byteArrayOf(0, 0, 1, 0, 1)
                val response = dnsExchange(endpoint, q)
                require(response.size >= q.size + 16 && response.takeLast(6) == listOf<Byte>(0, 4, 0, 0, 0, 0)) { "The resolver did not block the safe test. Try again." }
                endpoint.toString()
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
        pendingFilter = ""; startForegroundService(service); refreshSoon()
    }
    fun returnToFamilyFilter() {
        if (DnsTunnel.running && VpnService.prepare(ui) == null) {
            ui.prefs.edit().putString("dnsMode", "family").apply()
            ui.startForegroundService(service)
        } else stop()
    }
    fun stop() { ui.prefs.edit().remove("dnsMode").apply(); ui.stopService(service) }
    private fun refreshSoon() { Handler(Looper.getMainLooper()).postDelayed({ if (!ui.isDestroyed && ui.page == Page.PROTECTION) ui.show(Page.PROTECTION) }, 700) }

    fun shield(): Unit = with(ui) {
        title("Shield")
        val enabled = getSystemService(AccessibilityManager::class.java).getEnabledAccessibilityServiceList(-1).any {
            ComponentName.unflattenFromString(it.id)?.className == PauseService::class.java.name
        }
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
            prefs.edit().remove("pauseApps").remove("pauseCategories").apply(); show(page)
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
        domains.sorted().forEach { site -> button("Remove $site") { prefs.edit().putStringSet("pauseSites", domains - site).apply(); show(page) } }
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
                prefs.edit().putStringSet("pauseApps", selected).apply(); show(page)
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
                prefs.edit().putStringSet("pauseCategories", selected).apply(); show(page)
            }.show()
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
