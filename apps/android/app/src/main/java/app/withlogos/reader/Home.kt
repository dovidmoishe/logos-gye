package app.withlogos.reader

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.text.InputFilter
import android.text.InputType
import android.view.Gravity
import android.widget.*
import org.json.JSONObject
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

internal fun ReaderActivity.intro() {
    val headings = listOf("Meet Logos.", "Choose your style.", "Your privacy.")
    val details = listOf("Block adult sites. Take a daily pause.", "What kind of encouragement would you like?",
        "Your selected DNS provider receives requests to filter domains. Check-ins stay on this phone. Partner reports require your agreement.")
    val bar = row()
    bar.gravity = Gravity.CENTER_VERTICAL
    bar.minimumHeight = dp(62)
    content.setPadding(dp(30), dp(42), dp(29), dp(16))
    footer.setPadding(dp(24), 0, dp(24), dp(58))
    if (step > 0) button("←", bar) { step--; show(page) }.apply {
        contentDescription = "Back"; background = null; layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
    }
    else bar.addView(ImageView(this).apply { setImageResource(R.drawable.logos) }, dp(36), dp(36))
    label("Step ${step + 1} of 3", 15, bar).apply { gravity = Gravity.END; layoutParams = LinearLayout.LayoutParams(0, -2, 1f) }
    label(headings[step], 38).setPadding(0, dp(40), 0, dp(21))
    label(details[step], 17, tint = secondary).apply {
        textSize = 18.2f
        setLineSpacing(dp(4).toFloat(), 1f)
        breakStrategy = android.graphics.text.LineBreaker.BREAK_STRATEGY_SIMPLE
        setPadding(0, 0, dp(4), dp(if (step == 0) 4 else 19))
    }
    when (step) {
        0 -> content.addView(ImageView(this).apply { setImageResource(R.drawable.journal); scaleType = ImageView.ScaleType.FIT_CENTER }, -1, dp(276))
        1 -> {
            val line = row()
            if (resources.configuration.fontScale >= 1.5f) line.orientation = LinearLayout.VERTICAL
            for ((faith, name) in listOf(false to "Neutral encouragement", true to "Christian encouragement")) {
                val selected = prefs.getBoolean("faith", false) == faith
                val tile = column().apply {
                    background = shape(card, 20).apply { setStroke(dp(1), if (selected) accent else color(if (dark) "#49434E" else "#E1DAE3")) }
                    setPadding(dp(14), dp(16), dp(14), dp(14))
                    contentDescription = name; isSelected = selected; isFocusable = true
                    setOnClickListener { prefs.edit().putBoolean("faith", faith).apply(); show(page) }
                }
                val params = if (line.orientation == LinearLayout.HORIZONTAL) LinearLayout.LayoutParams(0, -2, 1f) else LinearLayout.LayoutParams(-1, -2)
                params.setMargins(dp(if (faith) 6 else 0), 0, dp(if (faith) 0 else 6), dp(8)); line.addView(tile, params)
                val icons = row(tile)
                label(if (faith) "☼" else "❧", 22, icons, android.graphics.Color.WHITE).apply {
                    setPadding(0,0,0,0); gravity = Gravity.CENTER; background = shape(if (faith) accent else android.graphics.Color.BLACK, 24)
                    layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
                }
                label(if (selected) "●" else "○", 20, icons, accent).apply {
                    gravity = Gravity.END or Gravity.CENTER_VERTICAL; layoutParams = LinearLayout.LayoutParams(0, dp(44), 1f)
                }
                label(name, 19, tile).setPadding(0, dp(21), 0, 0)
            }
        }
        2 -> { label("You can remove the filter anytime.", 15); label("For adults setting up their own phone.", 14, footer, secondary).apply { gravity = Gravity.CENTER } }
    }
    button(if (step == 2) "Finish introduction" else "Continue", footer, true) {
        if (step < 2) { step++; show(page) }
        else {
            val first = !prefs.getBoolean("introduced", false) && account.email == null
            prefs.edit().putBoolean("introduced", true).putBoolean("accountPending", first).apply()
            step = 0
            if (first) signIn(Page.HOME) else show(Page.HOME)
        }
    }.apply { background = shape(if (dark) ink else android.graphics.Color.BLACK, 36); minHeight = dp(58); textSize = 18f }
}
private val ReaderActivity.secondary get() = color(if (dark) "#C2BDC5" else "#69666A")
private fun ReaderActivity.stylePicker() {
    val line = row(box())
    line.background = shape(if (dark) color("#3B383D") else color("#EEEDF0"), 18)
    for ((faith, name) in listOf(false to "Neutral", true to "Christian")) {
        val selected = prefs.getBoolean("faith", false) == faith
        button(name, line) { prefs.edit().putBoolean("faith", faith).apply(); show(page) }.apply {
            background = if (selected) shape(card, 16) else null
            minHeight = dp(36); minimumHeight = dp(36); setPadding(0, 0, 0, 0); setTextColor(ink); textSize = 14f
            isSelected = selected
        }
    }
}
internal fun streak(days: Set<String>, today: LocalDate): Int {
    var cursor = if (today.toString() in days) today else today.minusDays(1)
    var count = 0
    while (cursor.toString() in days) { count++; cursor = cursor.minusDays(1) }
    return count
}
internal fun ReaderActivity.home() {
    title("Home", "⚙") { show(Page.SETTINGS) }
    val panel = box().apply {
        background = shape(if (dark) color("#2B292F") else color("#ECE9EB"), 24)
        setPadding(dp(22), dp(20), dp(22), dp(18))
        minimumHeight = dp(282)
        (layoutParams as LinearLayout.LayoutParams).apply { topMargin = -dp(4); bottomMargin = dp(18) }
    }
    val days = prefs.getStringSet("days", emptySet()).orEmpty()
    val now = LocalDate.now()
    val run = streak(days, now)
    label("☼  Check-in streak", 19, panel).setPadding(0, 0, 0, dp(4))
    val metric = label("", 64, panel)
    metric.setPadding(0, dp(4), 0, dp(11))
    val count = run.toString()
    metric.text = android.text.SpannableString("$count " + if (run == 1) "day" else "days").apply {
        setSpan(android.text.style.RelativeSizeSpan(0.28f), count.length, length, 0)
        setSpan(android.text.style.ForegroundColorSpan(if (dark) color("#C5C0C8") else color("#746F77")), count.length, length, 0)
    }
    panel.addView(android.view.View(this).apply { setBackgroundColor(if (dark) color("#4B4650") else color("#D6D1D7")) },
        LinearLayout.LayoutParams(-1, dp(1)).apply { topMargin = dp(5); bottomMargin = dp(12) })
    val week = (6 downTo 0).map { now.minusDays(it.toLong()) }
    val line = row(panel)
    week.forEach { day ->
        val checked = day.toString() in days
        val slot = column().apply {
            gravity = Gravity.CENTER
            contentDescription = "$day, " + if (checked) "checked in" else "no check-in"
        }
        line.addView(slot, LinearLayout.LayoutParams(0, -2, 1f))
        label(day.dayOfWeek.getDisplayName(TextStyle.NARROW, Locale.getDefault()), 14, slot).apply {
            gravity = Gravity.CENTER; setPadding(0, 0, 0, dp(6))
        }
        slot.addView(android.view.View(this).apply {
            background = shape(if (checked) accent else android.graphics.Color.TRANSPARENT, 24).apply {
                setStroke(dp(1), if (checked) accent else secondary)
            }
        }, dp(17), dp(17))
    }
    label("${week.count { it.toString() in days }} of the last 7 days", 15, panel).setPadding(0, dp(21), 0, 0)
    button("Check in", primary = true) { show(Page.CHECK) }.apply { background = shape(accent, 40); minHeight = dp(68); typeface = bodyFont; textSize = 18f
        stateListAnimator = null
        text = "＋  Check in"; contentDescription = "Check in"
    }
    study.verseOfTheDay()
    reader.resumeReference()?.let { button("Continue reading · $it") { show(Page.READ) }.apply {
        text = android.text.SpannableString("Continue reading\n$it").apply {
            setSpan(android.text.style.RelativeSizeSpan(.86f), 17, length, 0)
            setSpan(android.text.style.ForegroundColorSpan(secondary), 17, length, 0)
        }
        setCompoundDrawablesWithIntrinsicBounds(R.drawable.tab_book, 0, 0, 0)
        compoundDrawablePadding = dp(10)
        contentDescription = "Continue reading · $it"
        gravity = Gravity.CENTER_VERTICAL or Gravity.START
        textSize = 18.5f; setLineSpacing(dp(7).toFloat(), 1f)
        minHeight = dp(84); setPadding(dp(17), 0, dp(12), 0); setTextColor(ink)
        (layoutParams as LinearLayout.LayoutParams).topMargin = dp(18)
    } }
}
internal fun ReaderActivity.checkIn() {
    title("Check in", "Done") { show(Page.HOME) }
    sectionLabel("Encouragement").setPadding(dp(22), 0, 0, dp(8))
    stylePicker()
    val faith = prefs.getBoolean("faith", false)
    val panel = box().apply { (layoutParams as LinearLayout.LayoutParams).topMargin = dp(12) }
    label(if (faith) "☼" else "❧", 21, panel, accent)
    label(if (faith) "A moment for prayer" else "Take one breath", 28, panel)
    label(if (faith) "Take a quiet breath. Ask God for the strength to choose your next step."
        else "Let your shoulders drop. Take a slow breath and choose one small thing you want to do next.", 17, panel).apply { textSize = 18.2f; setPadding(0, dp(8), 0, dp(10)) }
    sectionLabel("Voluntary check-in")
    val feelings = listOf("Steady", "Having a hard moment", "Ready to refocus")
    val group = box().apply { setPadding(dp(21), dp(4), dp(21), dp(5)) }
    var feeling = ""
    lateinit var save: Button
    val feelingRow = row(group)
    feelingRow.gravity = Gravity.CENTER_VERTICAL
    label("How are you feeling?", 17, feelingRow).apply {
        textSize = 18.2f
        layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
    }
    val picker = button("Choose a feeling", feelingRow) {}.apply { typeface = bodyFont; textSize = 18f; setPadding(0, 0, 0, 0) }
    picker.setOnClickListener {
        android.app.AlertDialog.Builder(this).setTitle("How are you feeling?").setItems(feelings.toTypedArray()) { _, index ->
            feeling = feelings[index]
            picker.text = feeling
            save.isEnabled = true; save.alpha = 1f
        }.show()
    }
    divider(group)
    save = button("Save check-in", group) {
        val today = LocalDate.now().toString()
        prefs.edit().putStringSet("days", prefs.getStringSet("days", emptySet()).orEmpty() + today)
            .putString("lastDay", today).putString("feeling", feeling).apply()
        show(Page.HOME)
    }
    save.gravity = Gravity.START or Gravity.CENTER_VERTICAL
    save.setPadding(0, 0, 0, 0)
    save.typeface = bodyFont; save.textSize = 18f
    save.isEnabled = false
    save.alpha = .45f
    label("Your latest feeling and check-in dates stay on this phone.", 17, tint = secondary).setPadding(dp(22), 0, dp(30), 0)
    prefs.getString("lastDay", null)?.let { day ->
        label("${prefs.getString("feeling", "")} · $day")
        button("Delete check-in") {
            prefs.edit().putStringSet("days", prefs.getStringSet("days", emptySet()).orEmpty() - day)
                .remove("lastDay").remove("feeling").apply()
            show(page)
        }
    }
}
internal fun ReaderActivity.settings() {
    title("Settings", "Done") { show(Page.HOME) }
    fun toggle(name: String, value: Boolean, parent: LinearLayout, change: () -> Unit) {
        parent.addView(Switch(this).apply {
            text = name; isChecked = value; typeface = bodyFont; textSize = 18f
            setTextColor(ink); minHeight = dp(57)
            switchMinWidth = dp(68)
            thumbTintList = null
            trackTintList = null
            thumbDrawable = android.graphics.drawable.InsetDrawable(shape(android.graphics.Color.WHITE, 22).apply {
                setSize(dp(36), dp(26))
            }, dp(2))
            trackDrawable = android.graphics.drawable.StateListDrawable().apply {
                addState(intArrayOf(android.R.attr.state_checked), shape(accent, 24).apply { setSize(dp(68), dp(30)) })
                addState(intArrayOf(), shape(if (dark) color("#504D53") else color("#C9C8CA"), 24).apply { setSize(dp(68), dp(30)) })
            }
            setOnCheckedChangeListener { _, _ -> change() }
        }, LinearLayout.LayoutParams(-1, -2))
    }
    val appearance = box().apply {
        val frame = layoutParams as LinearLayout.LayoutParams
        frame.topMargin = dp(12)
        setPadding(dp(21), 0, dp(21), 0)
    }
    toggle("Dark appearance", dark, appearance) {
        prefs.edit().putBoolean("dark", !dark).apply(); recreate()
    }
    divider(appearance)
    listAction("View introduction", appearance) { step = 0; show(Page.INTRO) }.gravity = Gravity.START or Gravity.CENTER_VERTICAL
    sectionLabel("Encouragement"); stylePicker()
    val reminder = prefs.getBoolean("reminder", false)
    val reminders = box().apply {
        (layoutParams as LinearLayout.LayoutParams).topMargin = dp(16)
        setPadding(dp(21), dp(3), dp(21), dp(3))
    }
    toggle("Weekly check-in reminder", reminder, reminders) {
        if (!reminder && Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 62)
        else { Reminder.set(this, !reminder); show(page) }
    }
    label("Sundays around 6 PM, local time. The notification simply says “Time for a check-in.”", 16, tint = secondary).setPadding(dp(20), 0, dp(10), dp(18))
    listAction(account.email ?: "Sign in to Logos") { signIn(Page.SETTINGS) }
    listAction("Privacy and support") {
        val link = android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("https://withlogos.app/privacy"))
        try { startActivity(link) } catch (_: android.content.ActivityNotFoundException) { notice("Visit withlogos.app/privacy for help.") }
    }
}
internal fun ReaderActivity.auth() {
    content.setPadding(dp(26), dp(39), dp(26), dp(18))
    val pendingIntro = prefs.getBoolean("accountPending", false)
    val bar = row()
    bar.gravity = Gravity.END
    button(if (pendingIntro) "Continue as guest" else "Done", bar) {
        prefs.edit().putBoolean("accountPending", false).apply(); challenge = ""; show(authReturn)
    }.apply { layoutParams = LinearLayout.LayoutParams(-2, -2); background = shape(card, 32) }
    content.addView(ImageView(this).apply { setImageResource(R.drawable.logos); scaleType = ImageView.ScaleType.FIT_CENTER }, dp(52), dp(52))
    label(if (account.email != null) "Your account" else if (challenge.isBlank()) "Continue with email" else "Check your email", 38).setPadding(0, dp(32), 0, dp(8))
    account.email?.let {
        label(it)
        button("Sign out") {
            val old = account.token
            ProtectionCheckIn.stop(this)
            clearAccount()
            later { Api.request("auth/logout", JSONObject(), old) }
            show(Page.HOME)
        }
        button("Delete account") {
            confirm("Delete your Logos account?",
                "This removes your account, saved Scripture activity, device connections, partner agreements and reports. Private check-ins stay on this phone.",
                "Permanently delete") {
                val owner = account.owner
                val installation = prefs.getString("installation.$owner", null)
                load({
                    account.request("account/delete", fields("confirmation" to "DELETE"))
                    installation?.let { account.vault.set("gapToken.$it", null) }
                    prefs.edit().remove("reading.$owner").remove("installation.$owner").apply {
                        installation?.let { remove("connected.$it") }
                    }.apply()
                    runOnUiThread {
                        if (account.session?.optJSONObject("user")?.optString("id") == owner) {
                            ProtectionCheckIn.stop(this)
                            clearAccount()
                            if (!isDestroyed && !isFinishing) {
                                show(Page.HOME)
                                notice("Your account was deleted.")
                            }
                        }
                    }
                }) {}
            }
        }
        return
    }
    fun send(address: String) {
        if (!android.util.Patterns.EMAIL_ADDRESS.matcher(address).matches()) { notice("Enter a valid email address."); return }
        load({ (Api.request("auth/otp", fields("email" to address)) as JSONObject).getString("challenge") }) {
            email = address; challenge = it; show(Page.AUTH)
        }
    }
    if (challenge.isBlank()) {
        label("We’ll email you a one-time code to sign in or create your account.", 17, tint = secondary).apply { textSize = 18.2f; setPadding(0, 0, 0, dp(24)) }
        label("Email", 16)
        val field = input("you@example.com", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        field.setCompoundDrawablesWithIntrinsicBounds(R.drawable.ic_mail, 0, 0, 0)
        field.compoundDrawablePadding = dp(8)
        field.setText(email)
        val sendButton = button("Send code", primary = true) { send(field.text.toString().trim()) }
        sendButton.apply { background = shape(accent, 14); minHeight = dp(56)
            (layoutParams as LinearLayout.LayoutParams).topMargin = dp(18)
        }
        fun updateSend() {
            sendButton.isEnabled = field.text.isNotBlank()
            sendButton.alpha = if (sendButton.isEnabled) 1f else .35f
        }
        field.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = updateSend()
            override fun afterTextChanged(s: android.text.Editable?) {}
        })
        updateSend()
    } else {
        label("Enter the code sent to $email.")
        label("Email code", 15)
        val field = input("6-digit code", InputType.TYPE_CLASS_NUMBER)
        field.filters = arrayOf(InputFilter.LengthFilter(8))
        button("Verify code", primary = true) {
            val code = field.text.toString()
            if (!code.matches(Regex("(?:[0-9]{6}|[0-9]{8})"))) { notice("Enter the full code from your email."); return@button }
            val payload = fields("email" to email, "challenge" to challenge, "token" to code)
            load({ Api.request("auth/verify", payload) as JSONObject }) {
                account.save(it)
                ProtectionCheckIn.stop(this)
                val installation = account.installation()
                if (account.vault.get("gapToken.$installation") != null) ProtectionCheckIn.activate(this, installation)
                reader.reset(); challenge = ""
                prefs.edit().putBoolean("accountPending", false).apply()
                later { account.connect() }; show(authReturn)
            }
        }
        button("Resend code") { send(email) }
        button("Use another email") { challenge = ""; show(page) }
    }
}
