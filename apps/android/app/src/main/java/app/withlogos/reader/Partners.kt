package app.withlogos.reader

import android.content.Intent
import android.net.Uri
import android.text.InputType
import android.widget.CheckBox
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.ZoneOffset

internal class Partners(private val ui: ReaderActivity) {
    private val account get() = ui.account
    private val scope = "weekly-blocked-counts-v1"
    private val base = "account/agreements"
    private var selected = ""
    private var renewRecipient = ""
    fun open(): Unit = with(ui) {
        content.setPadding(dp(17), dp(30), dp(17), dp(16))
        title("Accountability partner")
        sectionLabel("Partner agreements").setPadding(dp(22), 0, 0, dp(2))
        val agreements = box()
        label("Share weekly grouped counts of blocked adult-category requests after both people agree.", 17, agreements).apply { textSize = 18f; setPadding(0, dp(4), 0, dp(14)) }
        divider(agreements)
        if (account.email == null) listAction("Sign in to manage partners", agreements) { signIn(Page.PARTNERS) }
        else {
            button("Add partner", agreements) { show(Page.INVITE) }
            button("Refresh agreements", agreements) { show(page) }
            load({ (account.request(base) as JSONArray).objects() }) { rows ->
                if (rows.isEmpty()) label("No partners yet.")
                rows.forEach { display(it, rows) }
            }
        }
        listAction("Preview weekly report") { show(Page.PREVIEW) }.apply {
            (layoutParams as android.widget.LinearLayout.LayoutParams).topMargin = dp(12)
            setCompoundDrawablesWithIntrinsicBounds(0, 0, R.drawable.ic_chevron, 0)
        }
        label("Email invitations and report notices lead to Partners. Counts are visible after sign-in.", 17).apply { textSize = 18f; setPadding(dp(20), dp(8), dp(12), dp(14)) }
        listAction("Open dashboard") { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("$origin/dashboard/partners"))) }
    }
    fun preview(): Unit = with(ui) {
        content.setPadding(dp(17), dp(30), dp(17), dp(16))
        val bar = row()
        backButton(bar) { show(Page.PARTNERS) }
        label("Report preview", 35).setPadding(0, dp(3), 0, dp(6))
        sectionLabel("Sample · Nov 16–22")
        val sample = box()
        val count = row(sample)
        label("Grouped blocked requests", 17, count).apply { textSize = 18.2f }.layoutParams = android.widget.LinearLayout.LayoutParams(0, -2, 1f)
        label("2", 17, count)
        divider(sample)
        label("This sample counts blocked requests observed during the week. Activity between observations is unknown.", 17, sample).apply { textSize = 18.2f; breakStrategy = android.graphics.text.LineBreaker.BREAK_STRATEGY_SIMPLE; setPadding(0, dp(24), dp(4), dp(6)) }
        sectionLabel("About these numbers")
        label("Background traffic can generate requests. A request does not establish an intentional visit. Domain names stay private.", 17, box()).apply { textSize = 18.2f; breakStrategy = android.graphics.text.LineBreaker.BREAK_STRATEGY_SIMPLE }
    }
    fun invite(): Unit = with(ui) {
        title("Invite a partner")
        val recipient = input("Partner email or pilot username", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        recipient.setText(renewRecipient)
        renewRecipient = ""
        val consent = CheckBox(this).apply { text = "Share weekly counts from my phone"; setTextColor(ink) }
        content.addView(consent)
        recipient.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) { consent.isChecked = false }
            override fun afterTextChanged(s: android.text.Editable?) {}
        })
        label("Your partner can see totals after accepting. Either person can end sharing.")
        button("Create invitation", primary = true) {
            val who = recipient.text.toString().trim()
            if (!consent.isChecked || who.isBlank()) { notice("Enter a recipient and agree to share weekly counts."); return@button }
            inviteFromPhone(base, fields("username" to who, "scope" to scope))
        }
    }
    private fun inviteFromPhone(path: String, body: JSONObject) {
        ui.load({
            body.put("deviceId", account.connect().getString("id"))
            account.request(path, body)
        }) { ui.show(Page.PARTNERS) }
    }
    private fun change(path: String, body: JSONObject, method: String = "PATCH") {
        ui.load({ account.request(path, body, method) }) { ui.show(Page.PARTNERS) }
    }
    private fun display(item: JSONObject, rows: List<JSONObject>): Unit = with(ui) {
        val panel = box()
        val path = "$base/" + item.getString("id")
        val owner = item.getString("owner")
        val recipient = item.getString("recipient")
        val outgoing = owner.equals(account.email, true)
        val status = item.getString("status")
        label(if (outgoing) recipient else owner, 20, panel)
        label((if (outgoing) "Your report" else "Their report") + " · $status", 15, panel)
        if (!item.isNull("reportingDeviceName")) label("Reporting phone: " + item.getString("reportingDeviceName"), 14, panel)
        val needsRenewal = item.optBoolean("needsRenewal")
        if (needsRenewal && status in listOf("Connected", "Pending")) {
            label("Send a new invitation to confirm the reporting phone and recipient.", 14, panel)
            if (outgoing) button("Renew invitation", panel) {
                renewRecipient = recipient
                show(Page.INVITE)
            }
        }
        fun respond(action: String) = change(path, fields("action" to action, "scope" to scope, "deviceId" to item.optString("reportingDeviceId")))
        if (status == "Pending") {
            label("Expires " + day(item.getLong("expiresAt")), 14, panel)
            if (!outgoing) {
                if (!needsRenewal) button("Accept weekly scope", panel) { respond("accept") }
                button("Decline", panel) { respond("decline") }
            } else button("Cancel invitation", panel) { respond("revoke") }
        } else if (status == "Connected") {
            val reverse = rows.find { it.optString("owner") == recipient && it.optString("recipient") == owner && it.optString("status") in listOf("Pending", "Connected") }
            if (reverse != null) label(if (reverse.optString("status") == "Connected") "Sharing both ways" else "Return invitation pending", 15, panel)
            else if (!outgoing && item.optBoolean("canShareBack")) button("Share my report too", panel) {
                confirm("Share your weekly report?", "Invite $owner to see weekly counts from your phone.", "Send invitation") {
                    inviteFromPhone("$path/share-back", fields("scope" to scope))
                }
            }
            if (!needsRenewal && "@" in recipient) {
                val enabled = item.optBoolean(if (outgoing) "ownerAlerts" else "partnerAlerts")
                label("When both agree, your partner can receive at most one check-in email per hour.", 14, panel)
                button("Check-in emails · " + if (enabled) "On" else "Off", panel) { change("$path/alerts", fields("enabled" to !enabled)) }
                val gap = item.optBoolean(if (outgoing) "ownerGap" else "partnerGap")
                val both = item.optBoolean("ownerGap") && item.optBoolean("partnerGap")
                label(if (both) "Both agreed to protection-gap emails." else "Protection-gap emails need both people’s agreement.", 14, panel)
                label(if (outgoing) "This phone checks DNS and, if you selected apps or categories, the app pause permission. Your partner can receive an email when a setting is off or after 48 hours without an update. An offline phone can miss a check."
                    else "Receive an email if the agreed phone reports a protection setting is off, or if its status is unknown for 48 hours.", 14, panel)
                button("Protection-gap emails · " + if (gap) "On" else "Off", panel) {
                    load({
                        val body = fields("enabled" to !gap)
                        val installation = account.installation()
                        if (outgoing && !gap) {
                            account.connect()
                            body.put("installation", installation)
                            body.put("token", ProtectionCheckIn.token(account, installation))
                        }
                        account.request("$path/protection-gaps", body, "PATCH")
                        if (outgoing && !gap) runOnUiThread {
                            if (account.active != null && account.installation() == installation)
                                ProtectionCheckIn.activate(applicationContext, installation)
                        }
                        else if (outgoing) ProtectionCheckIn.changed(applicationContext)
                    }) { show(Page.PARTNERS) }
                }
            }
            button("View weekly report", panel) { selected = path; show(Page.REPORT) }
            button("Revoke access", panel) { confirm("End sharing?", "This ends this agreement and removes its stored totals.", "Revoke") { respond("revoke") } }
        }
    }
    private fun day(time: Long) = Instant.ofEpochMilli(time).atZone(ZoneOffset.UTC).toLocalDate()
    fun report(): Unit = with(ui) {
        title("Weekly report", "Refresh") { show(Page.REPORT) }
        load({ (account.request("$selected/report") as JSONObject) to (account.request("$selected/activity") as JSONObject) }) { (week, activity) ->
            when (activity.optString("status")) {
                "observed" -> {
                    val count = activity.getInt("groupedRequests")
                    label("This week so far · $count grouped " + if (count == 1) "request" else "requests", 20)
                }
                "awaiting_source" -> label("Activity reporting is waiting for a connected phone.")
                "off" -> Unit
                else -> label("Waiting for the first reported block.")
            }
            label("${day(week.getLong("weekStart"))} – ${day(week.getLong("weekEnd") - 1)} · UTC", 16)
            val obs = week.optJSONObject("observations")
            when (week.getString("status")) {
                "available" -> label("Grouped blocked requests · " + week.getInt("groupedRequests"), 21)
                "awaiting_first_week" -> label("Your first full reporting week is still in progress.")
                else -> if (obs == null || obs.isNull("groupedRequests")) label("No count available. Coverage is unknown.")
                    else label("Grouped requests observed · " + obs.getInt("groupedRequests") + "\nActivity between observations is unknown.")
            }
        }
    }
}
