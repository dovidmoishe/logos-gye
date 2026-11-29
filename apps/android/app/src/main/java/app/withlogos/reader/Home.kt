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
    if (step > 0) button("Back", bar) { step--; show(page) }
    else bar.addView(ImageView(this).apply { setImageResource(R.drawable.logos) }, dp(42), dp(42))
    label("Step ${step + 1} of 3", 15, bar).apply { gravity = Gravity.END; layoutParams = LinearLayout.LayoutParams(0, -2, 1f) }
    label(headings[step], 38).setPadding(0, dp(52), 0, dp(10))
    label(details[step], 18)
    when (step) {
        0 -> content.addView(ImageView(this).apply { setImageResource(R.drawable.journal); scaleType = ImageView.ScaleType.FIT_CENTER }, -1, dp(250))
        1 -> stylePicker()
        2 -> { label("You can remove the filter anytime.", 15); label("For adults setting up their own phone.", 14, footer) }
    }
    button(if (step == 2) "Finish introduction" else "Continue", footer, true) {
        if (step < 2) { step++; show(page) }
        else {
            val first = !prefs.getBoolean("introduced", false) && account.email == null
            prefs.edit().putBoolean("introduced", true).putBoolean("accountPending", first).apply()
            step = 0
            if (first) signIn(Page.HOME) else show(Page.HOME)
        }
    }
}
private fun ReaderActivity.stylePicker() {
    val line = row()
    for ((faith, name) in listOf(false to "Neutral", true to "Christian")) {
        button(name, line, prefs.getBoolean("faith", false) == faith) {
            prefs.edit().putBoolean("faith", faith).apply(); show(page)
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
    title("Home", "Settings") { show(Page.SETTINGS) }
    val panel = box().apply { background = shape(if (dark) color("#2E2834") else color("#EFEAF2"), 24) }
    val days = prefs.getStringSet("days", emptySet()).orEmpty()
    val now = LocalDate.now()
    val run = streak(days, now)
    label("Check-in streak", 20, panel)
    label("$run " + if (run == 1) "day" else "days", 50, panel)
    val week = (6 downTo 0).map { now.minusDays(it.toLong()) }
    val line = row(panel)
    week.forEach { day ->
        val checked = day.toString() in days
        label(day.dayOfWeek.getDisplayName(TextStyle.NARROW, Locale.getDefault()) + if (checked) "\n●" else "\n○", 16, line, accent).apply {
            gravity = Gravity.CENTER; layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
            contentDescription = "$day, " + if (checked) "checked in" else "no check-in"
        }
    }
    label("${week.count { it.toString() in days }} of the last 7 days", 14, panel)
    button("Check in", primary = true) { show(Page.CHECK) }.apply { background = shape(accent, 16) }
    reader.resumeReference()?.let { button("Continue reading · $it") { show(Page.READ) } }
}
internal fun ReaderActivity.checkIn() {
    title("Check in", "Done") { show(Page.HOME) }
    stylePicker()
    val faith = prefs.getBoolean("faith", false)
    val panel = box()
    label(if (faith) "A moment for prayer" else "Take one breath", 24, panel)
    label(if (faith) "Take a quiet breath. Ask God for the strength to choose your next step."
        else "Let your shoulders drop. Take a slow breath and choose one small thing you want to do next.", 17, panel)
    label("How are you feeling?", 19)
    val choices = RadioGroup(this)
    content.addView(choices)
    listOf("Steady", "Having a hard moment", "Ready to refocus").forEach { name ->
        choices.addView(RadioButton(this).apply { text = name; setTextColor(ink) })
    }
    val save = button("Save check-in", primary = true) {
        val selected = choices.findViewById<RadioButton>(choices.checkedRadioButtonId) ?: return@button
        val today = LocalDate.now().toString()
        prefs.edit().putStringSet("days", prefs.getStringSet("days", emptySet()).orEmpty() + today)
            .putString("lastDay", today).putString("feeling", selected.text.toString()).apply()
        show(Page.HOME)
    }
    save.isEnabled = false
    choices.setOnCheckedChangeListener { _, id -> save.isEnabled = id != -1 }
    label("Your latest feeling and check-in dates stay on this phone.", 14)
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
    button("Dark appearance · " + if (dark) "On" else "Off") {
        prefs.edit().putBoolean("dark", !dark).apply(); recreate()
    }
    button("View introduction") { step = 0; show(Page.INTRO) }
    label("Encouragement", 20); stylePicker()
    val reminder = prefs.getBoolean("reminder", false)
    button("Weekly check-in reminder · " + if (reminder) "On" else "Off") {
        if (!reminder && Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 62)
        else { Reminder.set(this, !reminder); show(page) }
    }
    label("Sundays around 6 PM, local time.", 14)
    button(account.email ?: "Sign in to Logos") { signIn(Page.SETTINGS) }
}
internal fun ReaderActivity.auth() {
    content.addView(ImageView(this).apply { setImageResource(R.drawable.logos); scaleType = ImageView.ScaleType.FIT_CENTER }, dp(52), dp(52))
    title(if (account.email != null) "Your account" else if (challenge.isBlank()) "Sign in to Logos" else "Check your email")
    account.email?.let {
        label(it)
        button("Sign out") {
            val old = account.token
            clearAccount()
            later { Api.request("auth/logout", JSONObject(), old) }
            show(Page.HOME)
        }
        button("Done") { show(authReturn) }; return
    }
    fun send(address: String) {
        if (!android.util.Patterns.EMAIL_ADDRESS.matcher(address).matches()) { notice("Enter a valid email address."); return }
        load({ (Api.request("auth/otp", fields("email" to address)) as JSONObject).getString("challenge") }) {
            email = address; challenge = it; show(Page.AUTH)
        }
    }
    if (challenge.isBlank()) {
        label("Get a sign-in code by email.")
        val field = input("Email address", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        field.setText(email)
        button("Send code", primary = true) { send(field.text.toString().trim()) }
    } else {
        label("Enter the code sent to $email.")
        val field = input("Email code", InputType.TYPE_CLASS_NUMBER)
        field.filters = arrayOf(InputFilter.LengthFilter(8))
        button("Verify code", primary = true) {
            val code = field.text.toString()
            if (!code.matches(Regex("(?:[0-9]{6}|[0-9]{8})"))) { notice("Enter the full code from your email."); return@button }
            val payload = fields("email" to email, "challenge" to challenge, "token" to code)
            load({ Api.request("auth/verify", payload) as JSONObject }) {
                account.save(it); reader.reset(); challenge = ""
                prefs.edit().putBoolean("accountPending", false).apply()
                later { account.connect() }; show(authReturn)
            }
        }
        button("Resend code") { send(email) }
        button("Use another email") { challenge = ""; show(page) }
    }
    val pendingIntro = prefs.getBoolean("accountPending", false)
    button(if (pendingIntro) "Continue as guest" else "Done") {
        prefs.edit().putBoolean("accountPending", false).apply(); challenge = ""; show(authReturn)
    }
}
