package app.withlogos.reader

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.*
import java.util.concurrent.Executors

internal enum class Page { INTRO, HOME, CHECK, SETTINGS, AUTH, READ, TOPICS, SAVED, CHAPTER, PROTECTION, SHIELD, PARTNERS, INVITE, REPORT, PAIR }

class ReaderActivity : Activity() {
    internal val prefs by lazy { getSharedPreferences("logos", MODE_PRIVATE) }
    internal val account by lazy { Account(this) }
    internal val reader by lazy { Reading(this) }
    internal val protection by lazy { Protection(this) }
    internal val partners by lazy { Partners(this) }
    private val jobs = Executors.newSingleThreadExecutor()
    internal var page = Page.HOME
    internal var step = 0
    internal var authReturn = Page.HOME
    internal var email = ""
    internal var challenge = ""
    internal var pendingFilter = ""
    private var revision = 0
    private var ownerAtRender: String? = null
    private var pending = false
    internal lateinit var content: LinearLayout
    internal lateinit var footer: LinearLayout
    private lateinit var feedback: TextView
    internal val dark get() = prefs.getBoolean("dark", false)
    internal val canvas get() = color(if (dark) "#1B1B1C" else "#FAF9F6")
    internal val ink get() = color(if (dark) "#F5F1F8" else "#231D29")
    internal val accent get() = color(if (dark) "#CCB3EB" else "#5E4778")
    internal val card get() = color(if (dark) "#29292B" else "#FFFFFF")
    internal val font by lazy { Typeface.createFromAsset(assets, "Urbanist-SemiBold.ttf") }
    internal val bodyFont by lazy { Typeface.createFromAsset(assets, "Satoshi-Regular.otf") }
    internal fun color(hex: String) = Color.parseColor(hex)
    internal fun dp(n: Int) = (n * resources.displayMetrics.density + .5f).toInt()

    override fun onCreate(state: Bundle?) {
        if (dark) setTheme(android.R.style.Theme_Material_NoActionBar)
        super.onCreate(state)
        step = state?.getInt("step") ?: 0
        email = state?.getString("email").orEmpty()
        challenge = state?.getString("challenge").orEmpty()
        pendingFilter = state?.getString("filter").orEmpty()
        authReturn = state?.getString("return")?.let(Page::valueOf) ?: Page.HOME
        val initial = when {
            !prefs.getBoolean("introduced", false) -> Page.INTRO
            prefs.getBoolean("accountPending", false) && account.email == null -> Page.AUTH
            else -> state?.getString("page")?.let(Page::valueOf) ?: Page.HOME
        }
        show(when (initial) { Page.CHAPTER, Page.SAVED, Page.TOPICS -> Page.READ; Page.REPORT -> Page.PARTNERS; else -> initial })
        DnsTunnel.restore(this)
        if (account.email != null) later { account.connect() }
    }
    override fun onSaveInstanceState(out: Bundle) {
        super.onSaveInstanceState(out)
        out.putString("page", page.name)
        out.putString("return", authReturn.name)
        out.putInt("step", step)
        out.putString("email", email)
        out.putString("challenge", challenge)
        out.putString("filter", pendingFilter)
    }
    override fun onResume() {
        super.onResume()
        if (page == Page.PROTECTION || page == Page.SHIELD) show(page)
    }
    override fun onDestroy() { jobs.shutdownNow(); super.onDestroy() }

    internal fun show(next: Page) {
        if (account.session != null && account.active == null) clearAccount()
        if (account.owner != ownerAtRender) reader.reset()
        ownerAtRender = account.owner
        if (page == Page.READ && next != Page.READ) reader.leave()
        page = next
        revision++
        pending = false
        val root = column().apply { setBackgroundColor(canvas); fitsSystemWindows = true }
        window.statusBarColor = canvas
        window.navigationBarColor = canvas
        window.decorView.systemUiVisibility = if (dark) 0 else View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        val scroller = ScrollView(this).apply { isFillViewport = true }
        content = column().apply { setPadding(dp(24), dp(12), dp(24), dp(16)) }
        scroller.addView(content)
        root.addView(scroller, LinearLayout.LayoutParams(-1, 0, 1f))
        footer = column().apply { setPadding(dp(16), 0, dp(16), dp(8)) }
        root.addView(footer)
        feedback = TextView(this).apply { setTextColor(accent); accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE }
        setContentView(root)
        when (page) {
            Page.INTRO -> intro()
            Page.HOME -> home()
            Page.CHECK -> checkIn()
            Page.SETTINGS -> settings()
            Page.AUTH -> auth()
            Page.READ -> reader.open()
            Page.TOPICS -> reader.topics()
            Page.SAVED -> reader.saved()
            Page.CHAPTER -> reader.chapter()
            Page.PROTECTION -> protection.open()
            Page.SHIELD -> protection.shield()
            Page.PAIR -> protection.pair()
            Page.PARTNERS -> partners.open()
            Page.INVITE -> partners.invite()
            Page.REPORT -> partners.report()
        }
        content.addView(feedback, if (content.childCount > 0) 1 else 0)
        if (next in listOf(Page.HOME, Page.READ, Page.PROTECTION)) {
            val divider = View(this).apply { setBackgroundColor(if (dark) color("#38363A") else color("#E5E0E7")) }
            footer.addView(divider, -1, dp(1))
            val nav = row(footer)
            for ((destination, label) in listOf(Page.HOME to "Home", Page.READ to "Read", Page.PROTECTION to "Protection")) {
                button(label, nav) { if (page != destination) show(destination) }.apply {
                    val resource = when (destination) { Page.HOME -> R.drawable.tab_home; Page.READ -> R.drawable.tab_book; else -> R.drawable.tab_shield }
                    val tint = if (destination == next) accent else if (dark) color("#B9B5BD") else color("#68636B")
                    val icon = requireNotNull(getDrawable(resource)).mutate().apply { setTint(tint) }
                    setCompoundDrawablesWithIntrinsicBounds(null, icon, null, null)
                    setTextColor(tint)
                    textSize = 13f
                    setBackgroundColor(canvas)
                    isSelected = destination == next
                }
            }
        }
    }
    internal fun column() = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    internal fun row(parent: LinearLayout = content) = LinearLayout(this).also { parent.addView(it) }
    internal fun box(): LinearLayout = column().also {
        it.setPadding(dp(18), dp(14), dp(18), dp(16))
        it.background = shape(card, 22)
        content.addView(it, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(12) })
    }
    internal fun shape(fill: Int, radius: Int) = GradientDrawable().apply { setColor(fill); cornerRadius = dp(radius).toFloat() }
    internal fun label(value: String, size: Int = 16, parent: LinearLayout = content, tint: Int = ink): TextView =
        TextView(this).apply {
            text = value; textSize = size.toFloat(); setTextColor(tint)
            typeface = if (size >= 18) font else bodyFont
            setPadding(0, dp(4), 0, dp(8))
            parent.addView(this)
        }
    internal fun title(value: String, action: String? = null, click: () -> Unit = {}) {
        val bar = row()
        bar.gravity = Gravity.CENTER_VERTICAL
        label(value, 32, bar).layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
        if (action != null) button(action, bar, click = click).layoutParams = LinearLayout.LayoutParams(-2, -2)
    }
    internal fun button(value: String, parent: LinearLayout = content, primary: Boolean = false, click: () -> Unit): Button =
        Button(this).apply {
            text = value; isAllCaps = false; typeface = font; textSize = 16f
            minWidth = 0; minimumWidth = 0; minHeight = dp(48); gravity = Gravity.CENTER
            setPadding(dp(10), dp(8), dp(10), dp(8))
            setTextColor(if (primary) canvas else accent)
            background = shape(if (primary) ink else card, 18)
            setOnClickListener { click() }
            parent.addView(this, (if (parent.orientation == LinearLayout.HORIZONTAL) LinearLayout.LayoutParams(0, -2, 1f)
                else LinearLayout.LayoutParams(-1, -2)).apply { setMargins(dp(2), dp(3), dp(2), dp(3)) })
        }
    internal fun input(hintText: String, kind: Int) = EditText(this).apply {
        hint = hintText; inputType = kind; isSingleLine = true; setTextColor(ink); typeface = bodyFont
        setHintTextColor(if (dark) color("#B7B2BA") else color("#68626C"))
        background = shape(card, 16).apply { setStroke(dp(1), if (dark) color("#48444B") else color("#DDD6E0")) }
        setPadding(dp(16), dp(14), dp(16), dp(14))
        content.addView(this, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8); bottomMargin = dp(8) })
    }
    internal fun notice(message: String) {
        feedback.text = message
        feedback.visibility = if (message.isEmpty()) View.GONE else View.VISIBLE
    }
    internal fun confirm(title: String, detail: String, action: String, yes: () -> Unit) {
        AlertDialog.Builder(this).setTitle(title).setMessage(detail).setNegativeButton("Cancel", null)
            .setPositiveButton(action) { _, _ -> yes() }.show()
    }
    internal fun later(work: () -> Unit) { jobs.execute { runCatching(work) } }
    internal fun <T> load(work: () -> T, done: (T) -> Unit) {
        if (pending) return
        val ticket = revision
        pending = true
        notice("Working…")
        jobs.execute {
            val result = runCatching(work)
            runOnUiThread {
                if (isDestroyed || isFinishing || ticket != revision) return@runOnUiThread
                pending = false
                notice("")
                result.mapCatching(done).onFailure { error ->
                    if (error is ApiError && error.status == 401 && account.session != null) {
                        clearAccount(); signIn(Page.HOME); notice("Your session expired. Sign in again.")
                    } else notice(error.localizedMessage ?: "Please try again.")
                }
            }
        }
    }
    internal fun signIn(back: Page) { authReturn = back; email = ""; challenge = ""; show(Page.AUTH) }
    internal fun clearAccount() {
        if (prefs.getString("dnsMode", "") == "account") protection.returnToFamilyFilter()
        account.vault.set("resolver", null)
        account.save(null)
        reader.reset()
    }
    @Deprecated("Platform back callback")
    override fun onBackPressed() {
        when (page) {
            Page.INTRO -> if (step > 0) { step--; show(page) } else if (prefs.getBoolean("introduced", false)) show(Page.SETTINGS) else super.onBackPressed()
            Page.AUTH -> if (challenge.isNotEmpty()) { challenge = ""; show(page) } else if (prefs.getBoolean("accountPending", false)) super.onBackPressed() else show(authReturn)
            Page.HOME -> super.onBackPressed()
            Page.CHAPTER, Page.TOPICS, Page.SAVED -> show(Page.READ)
            Page.INVITE, Page.REPORT -> show(Page.PARTNERS)
            Page.PARTNERS, Page.SHIELD, Page.PAIR -> show(Page.PROTECTION)
            else -> show(Page.HOME)
        }
    }
    override fun onActivityResult(request: Int, result: Int, data: Intent?) {
        super.onActivityResult(request, result, data)
        if (request == 61 && result == RESULT_OK) protection.activate()
    }
    override fun onRequestPermissionsResult(request: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(request, permissions, results)
        if (request == 62) {
            Reminder.set(this, results.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
            show(Page.SETTINGS)
        }
    }
}
