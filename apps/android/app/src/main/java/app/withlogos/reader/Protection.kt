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
            control.isEmpty() || control.any { it.isAnyLocalAddress } || category.isEmpty() -> "unknown" to "Inconclusive. Check connectivity and try again."
            category.all { it.isAnyLocalAddress } -> "blocked" to "The safe category test was blocked and the control domain resolved."
            else -> "open" to "The safe category test returned a reachable address. Check your DNS or VPN selection."
        }
    }
    fun open(): Unit = with(ui) {
        content.setPadding(dp(17), dp(12), dp(17), dp(16))
        title("Protection")
        val statusCard = box()
        (statusCard.layoutParams as android.widget.LinearLayout.LayoutParams).apply { topMargin = dp(10); bottomMargin = dp(30) }
        statusCard.setPadding(dp(20), dp(26), dp(20), dp(13))
        val brand = row(statusCard)
        brand.gravity = android.view.Gravity.CENTER_VERTICAL
        brand.addView(android.widget.ImageView(this).apply { setImageResource(R.drawable.logos) }, dp(36), dp(36))
        val words = column().apply { setPadding(dp(16), 0, 0, 0) }
        brand.addView(words)
        label("Logos", 14, words).setPadding(0, 0, 0, dp(2))
        val panel = box()
        val mode = prefs.getString("dnsMode", "")
        val active = DnsTunnel.running
        label(if (active) "Filter active" else if (!mode.isNullOrEmpty()) "Filter starting" else "Filter off", 28, words)
        label(if (DnsTunnel.usingAccount) "Logos DNS · eligible blocks can count under a partner agreement."
            else if (active && mode == "account") "Cloudflare for Families is active. Partner block counts are paused. Reconnect with Use Logos DNS."
            else if (active) "Cloudflare for Families filters adult and malware domains. Its blocks stay out of partner reports."
            else "Run a safe DNS check to see whether this connection blocks the test domain.", 17, panel).apply { textSize = 18.2f }
        divider(panel)
        listAction("Run safe DNS check", panel) {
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
        sectionLabel("App and website shield")
        listAction("Choose apps and websites") { show(Page.SHIELD) }
        label("Selected apps and websites open a Logos pause screen. DNS filtering runs separately.", 17, tint = if (dark) color("#C2BDC5") else color("#777279")).apply { textSize = 18f; setPadding(dp(20), dp(8), dp(14), 0) }
        prefs.getString("lastCheck", null)?.let { result ->
            sectionLabel("Last connection check")
            label(result, 17, box())
        }
        sectionLabel("Accountability")
        val sharing = box().apply { setPadding(dp(21), 0, dp(21), 0) }
        if (account.email == null) {
            listAction("Dashboard connection", sharing) { show(Page.PAIR) }.setCompoundDrawablesWithIntrinsicBounds(0, 0, R.drawable.ic_chevron, 0)
            divider(sharing)
        }
        listAction("Accountability partner", sharing) { show(Page.PARTNERS) }.setCompoundDrawablesWithIntrinsicBounds(0, 0, R.drawable.ic_chevron, 0)
        sectionLabel("DNS settings")
        val controls = box()
        val shortcut = label("›", 24, brand, accent)
        shortcut.gravity = android.view.Gravity.END
        shortcut.layoutParams = android.widget.LinearLayout.LayoutParams(0, -2, 1f)
        statusCard.contentDescription = (if (active) "Filter active" else "Filter off") + ", open DNS settings"
        statusCard.isFocusable = true
        statusCard.setOnClickListener {
            controls.requestRectangleOnScreen(android.graphics.Rect(0, 0, controls.width, controls.height), false)
            controls.sendAccessibilityEvent(android.view.accessibility.AccessibilityEvent.TYPE_VIEW_FOCUSED)
        }
        if (!active || mode != "family") listAction("Use family filter", controls) {
            if (mode == "account") pin.guard { prepare("family") } else prepare("family")
        }
        if (account.email != null) {
            if (!DnsTunnel.usingAccount) listAction("Use Logos DNS", controls) { prepare("account") }
            listAction("Reconnect this phone", controls) { load({ account.connect(true) }) { notice("Phone connected to your account.") } }
        } else listAction("Sign in for account protection", controls) { signIn(Page.PROTECTION) }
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
        label("A browser’s own secure DNS or another VPN can affect coverage.", 14)
    }
    private fun vpnSettings() = with(ui) {
        confirm("Open Android VPN settings?", "Choose Logos and turn on Always-on VPN to restart protection after reboot. Leave Block connections without VPN off so websites and other apps can connect.", "Open settings") {
            val settings = Intent(Settings.ACTION_VPN_SETTINGS)
            if (settings.resolveActivity(packageManager) != null) startActivity(settings)
            else startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS))
        }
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
    fun stop() { ui.prefs.edit().remove("dnsMode").apply(); ui.stopService(service) }
    private fun refreshSoon() { Handler(Looper.getMainLooper()).postDelayed({ if (!ui.isDestroyed && ui.page == Page.PROTECTION) ui.show(Page.PROTECTION) }, 700) }

    fun shield(): Unit = with(ui) {
        title("Shield")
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
