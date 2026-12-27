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

internal enum class Page { INTRO, HOME, CHECK, SETTINGS, AUTH, READ, TOPICS, SAVED, CHAPTER, PROTECTION, FILTER, SHIELD, PARTNERS, INVITE, REPORT, PREVIEW, PAIR,
    BIBLE, BOOK, PASSAGE, SEARCH, NOTES, PLANS, PLAN }

class ReaderActivity : Activity() {
    internal val prefs by lazy { getSharedPreferences("logos", MODE_PRIVATE) }
    internal val account by lazy { Account(this) }
    internal val reader by lazy { Reading(this) }
    internal val study by lazy { Study(this) }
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
    internal val ink get() = color(if (dark) "#FFFFFF" else "#000000")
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
        study.restore(state)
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
        study.save(out)
    }
    override fun onResume() {
        super.onResume()
        DnsTunnel.onStateChanged = { if ((page == Page.PROTECTION || page == Page.FILTER) && !pending) show(page) }
        ProtectionCheckIn.changed(this)
        if (page in setOf(Page.PROTECTION, Page.FILTER, Page.SHIELD)) show(page)
    }
    override fun onPause() { DnsTunnel.onStateChanged = null; super.onPause() }
    override fun onDestroy() { jobs.shutdownNow(); super.onDestroy() }

    internal fun show(next: Page) {
        if (account.session != null && account.active == null) clearAccount()
        if (account.owner != ownerAtRender) { reader.reset(); study.reset() }
        ownerAtRender = account.owner
        if (page == Page.READ && next != Page.READ) reader.leave()
        val previousPage = page
        page = next
        revision++
        pending = false
        val surface = if (!dark && next in setOf(Page.PARTNERS, Page.INVITE, Page.REPORT, Page.PREVIEW)) color("#F2F2F7") else canvas
        val root = column().apply { setBackgroundColor(surface); fitsSystemWindows = true }
        window.statusBarColor = surface
        window.navigationBarColor = surface
        window.decorView.systemUiVisibility = if (dark) 0 else View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        val scroller = ScrollView(this).apply { isFillViewport = true }
        content = column().apply { clipToPadding = false; setPadding(dp(24), dp(12), dp(24), dp(16)) }
        scroller.addView(content)
        val stage = FrameLayout(this)
        stage.addView(scroller)
        root.addView(stage, LinearLayout.LayoutParams(-1, 0, 1f))
        footer = column().apply { setPadding(dp(16), 0, dp(16), dp(8)) }
        if (!GlassNavigation.contains(next)) root.addView(footer)
        feedback = TextView(this).apply { setTextColor(accent); accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE }
        if (next == Page.CHECK || next == Page.SETTINGS) {
            val backdrop = if (dark) color("#161517") else color("#CAC8C7")
            window.statusBarColor = backdrop
            val sheet = FrameLayout(this).apply { setBackgroundColor(backdrop) }
            root.background = shape(canvas, 26).apply {
                val r = dp(26).toFloat()
                cornerRadii = floatArrayOf(r,r,r,r,0f,0f,0f,0f)
            }
            root.clipToOutline = true
            content.setPadding(dp(16), 0, dp(16), dp(24))
            sheet.addView(root, FrameLayout.LayoutParams(-1, -1).apply { topMargin = dp(65) })
            setContentView(sheet)
        } else setContentView(root)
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
            Page.FILTER -> protection.filterSettings()
            Page.SHIELD -> protection.shield()
            Page.PAIR -> protection.pair()
            Page.PARTNERS -> partners.open()
            Page.INVITE -> partners.invite()
            Page.REPORT -> partners.report()
            Page.PREVIEW -> partners.preview()
            Page.BIBLE -> study.bible()
            Page.BOOK -> study.book()
            Page.PASSAGE -> study.passage()
            Page.SEARCH -> study.search()
            Page.NOTES -> study.notesList()
            Page.PLANS -> study.plansList()
            Page.PLAN -> study.plan()
        }
        content.addView(feedback, if (content.childCount > 0) 1 else 0)
        if (GlassNavigation.contains(next)) {
            val margin = dp(23)
            val navigation = GlassNavigation(this, next, previousPage, content, scroller)
            stage.addView(navigation, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM).apply {
                setMargins(dp(16), 0, dp(16), margin)
            })
            // Let content pass under the glass and still scroll its last control fully into reach.
            navigation.addOnLayoutChangeListener { _, _, top, _, bottom, _, _, _, _ ->
                val clearance = bottom - top + margin + dp(16)
                if (content.paddingBottom != clearance) {
                    content.setPadding(content.paddingLeft, content.paddingTop, content.paddingRight, clearance)
                }
            }
        }
    }
    internal fun column() = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    internal fun row(parent: LinearLayout = content) = LinearLayout(this).also { parent.addView(it) }
    internal fun box(): LinearLayout = column().also {
        it.setPadding(dp(21), dp(14), dp(21), dp(16))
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
        bar.clipChildren = false
        if (page == Page.CHECK || page == Page.SETTINGS) {
            (bar.layoutParams as LinearLayout.LayoutParams).topMargin = -dp(14)
        }
        if (page in setOf(Page.CHAPTER, Page.PARTNERS, Page.FILTER, Page.SHIELD, Page.PAIR)) {
            bar.minimumHeight = dp(66)
            backButton(bar) { show(when (page) { Page.CHAPTER -> Page.READ; Page.PAIR -> Page.FILTER; else -> Page.PROTECTION }) }
            label(value, 19, bar).apply {
                gravity = Gravity.CENTER; typeface = font; setPadding(0, 0, 0, 0)
                layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
            }
            bar.addView(View(this), dp(44), 1)
            return
        }
        if (page in setOf(Page.HOME, Page.READ, Page.PROTECTION)) {
            bar.setPadding(0, dp(18), 0, 0)
            (bar.layoutParams as LinearLayout.LayoutParams).apply { leftMargin = -dp(7); rightMargin = -dp(7) }
        }
        bar.minimumHeight = dp(if (page == Page.CHECK || page == Page.SETTINGS) 62 else 84)
        (bar.layoutParams as LinearLayout.LayoutParams).bottomMargin = dp(if (page == Page.CHECK) 0 else 12)
        label(value, 35, bar).apply {
            layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
            if (page == Page.HOME || page == Page.READ) translationX = -dp(2).toFloat()
        }
        if (action != null) button(action, bar, click = click).apply {
            layoutParams = LinearLayout.LayoutParams(if (action == "⚙") dp(48) else -2, -2)
            textSize = 18f; typeface = bodyFont
            setPadding(dp(15), dp(7), dp(15), dp(7))
            background = shape(card, 28)
            if (action == "⚙") { contentDescription = "Settings"; textSize = 23f }
        }
    }
    internal fun button(value: String, parent: LinearLayout = content, primary: Boolean = false, click: () -> Unit): Button =
        Button(this).apply {
            stateListAnimator = null; text = value; isAllCaps = false; typeface = font; textSize = 16f
            minWidth = 0; minimumWidth = 0; minHeight = dp(48); gravity = Gravity.CENTER
            setPadding(dp(10), dp(8), dp(10), dp(8))
            setTextColor(if (primary) canvas else accent)
            background = shape(if (primary) ink else card, 18)
            setOnClickListener { click() }
            parent.addView(this, (if (parent.orientation == LinearLayout.HORIZONTAL) LinearLayout.LayoutParams(0, -2, 1f)
                else LinearLayout.LayoutParams(-1, -2)).apply { setMargins(dp(2), dp(3), dp(2), dp(3)) })
        }
    internal fun backButton(parent: LinearLayout, click: () -> Unit) {
        parent.addView(ImageButton(this).apply {
            contentDescription = "Back"
            setImageResource(R.drawable.ic_chevron)
            rotation = 180f
            setColorFilter(ink)
            background = shape(card, 28)
            setOnClickListener { click() }
        }, LinearLayout.LayoutParams(dp(46), dp(46)))
    }

    internal fun divider(parent: LinearLayout) {
        parent.addView(View(this).apply {
            setBackgroundColor(if (dark) color("#484549") else color("#E5E3E3"))
        }, -1, dp(1))
    }

    internal fun sectionLabel(value: String) = label(value, 17, tint = if (dark) color("#BAB6BE") else color("#777279")).apply {
        textSize = 18f
        setPadding(dp(20), dp(14), dp(12), dp(9))
    }

    internal fun listAction(value: String, parent: LinearLayout = content, click: () -> Unit) =
        button(value, parent, click = click).apply {
            typeface = bodyFont
            textSize = 18f
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            setPadding(dp(if (parent == content) 20 else 0), dp(8), dp(10), dp(8))
            minHeight = dp(54)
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
        account.vault.set("resolver", null)
        account.save(null)
        if (prefs.getString("dnsMode", "") == "account" && android.net.VpnService.prepare(this) == null)
            startForegroundService(Intent(this, DnsTunnel::class.java))
        reader.reset()
        study.reset()
    }
    @Deprecated("Platform back callback")
    override fun onBackPressed() {
        when (page) {
            Page.INTRO -> if (step > 0) { step--; show(page) } else if (prefs.getBoolean("introduced", false)) show(Page.SETTINGS) else super.onBackPressed()
            Page.AUTH -> if (challenge.isNotEmpty()) { challenge = ""; show(page) } else if (prefs.getBoolean("accountPending", false)) super.onBackPressed() else show(authReturn)
            Page.HOME -> super.onBackPressed()
            Page.CHAPTER, Page.TOPICS, Page.SAVED -> show(Page.READ)
            Page.INVITE, Page.REPORT, Page.PREVIEW -> show(Page.PARTNERS)
            Page.PARTNERS, Page.SHIELD, Page.FILTER -> show(Page.PROTECTION)
            Page.PAIR -> show(Page.FILTER)
            in Study.pages -> study.back()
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
