package app.withlogos.reader

import android.accessibilityservice.AccessibilityService
import android.app.Activity
import android.content.Intent
import android.content.SharedPreferences
import android.os.Bundle
import android.view.Gravity
import android.view.accessibility.AccessibilityEvent
import android.widget.*

class PauseService : AccessibilityService(), SharedPreferences.OnSharedPreferenceChangeListener {
    private val prefs by lazy { getSharedPreferences("logos", 0) }
    private var selected = emptySet<String>()
    private val appUpdates = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: Intent) { updateSelection() }
    }
    override fun onServiceConnected() {
        prefs.registerOnSharedPreferenceChangeListener(this)
        registerReceiver(appUpdates, android.content.IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED); addAction(Intent.ACTION_PACKAGE_CHANGED)
            addAction(Intent.ACTION_PACKAGE_REMOVED); addDataScheme("package")
        })
        updateSelection()
    }
    private fun updateSelection() {
        selected = selectedPackages(this)
        // Android treats an empty filter as all packages. Limit an empty selection to Logos itself.
        serviceInfo = serviceInfo.apply { packageNames = selected.ifEmpty { setOf(packageName) }.toTypedArray() }
    }
    override fun onSharedPreferenceChanged(preferences: SharedPreferences?, key: String?) { if (key == "pauseApps" || key == "pauseCategories") updateSelection() }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val app = event?.packageName?.toString() ?: return
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED && app in selected) {
            startActivity(Intent(this, PauseActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
        }
    }
    override fun onInterrupt() {}
    override fun onDestroy() { prefs.unregisterOnSharedPreferenceChangeListener(this); runCatching { unregisterReceiver(appUpdates) }; super.onDestroy() }
}

class PauseActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        fun dp(value: Int) = (value * resources.displayMetrics.density + .5f).toInt()
        val dark = getSharedPreferences("logos", 0).getBoolean("dark", false)
        val canvas = android.graphics.Color.parseColor(if (dark) "#1B1B1C" else "#FAF9F6")
        val ink = android.graphics.Color.parseColor(if (dark) "#F5F1F8" else "#231D29")
        val purple = android.graphics.Color.parseColor(if (dark) "#CCB3EB" else "#5E4778")
        val title = android.graphics.Typeface.createFromAsset(assets, "Urbanist-SemiBold.ttf")
        val panel = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            orientation = LinearLayout.VERTICAL
            setPadding(dp(32), dp(24), dp(32), dp(24))
            setBackgroundColor(canvas)
            fitsSystemWindows = true
        }
        panel.addView(ImageView(this).apply { setImageResource(R.drawable.logos) }, dp(72), dp(72))
        panel.addView(TextView(this).apply {
            setText(R.string.pause_title); textSize = 32f; gravity = Gravity.CENTER
            typeface = title; setTextColor(ink); setPadding(0, dp(22), 0, dp(6))
        })
        panel.addView(TextView(this).apply {
            setText(R.string.pause_detail); textSize = 17f; setTextColor(purple); gravity = Gravity.CENTER
            typeface = android.graphics.Typeface.createFromAsset(assets, "Satoshi-Regular.otf")
        })
        val close = Button(this).apply {
            setText(R.string.pause_close); isAllCaps = false; typeface = title; textSize = 17f
            setTextColor(canvas); background = android.graphics.drawable.GradientDrawable().apply {
                setColor(purple); cornerRadius = dp(24).toFloat()
            }
            setOnClickListener { goHome() }
        }
        panel.addView(close, LinearLayout.LayoutParams(dp(200), dp(48)).apply { topMargin = dp(24) })
        setContentView(panel)
    }
    private fun goHome() {
        startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        finishAndRemoveTask()
    }
    @Deprecated("Platform back callback")
    override fun onBackPressed() = goHome()
}
