package app.withlogos.reader

import android.animation.ValueAnimator
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.RenderEffect
import android.graphics.Shader
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.view.Gravity
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView

internal class GlassNavigation(
    private val ui: ReaderActivity,
    selected: Page,
    previous: Page,
    content: View,
    scroller: ScrollView
) : FrameLayout(ui) {
    companion object {
        private val pages = listOf(Page.HOME, Page.READ, Page.PROTECTION)
        private fun tab(page: Page) = when (page) {
            Page.CHAPTER, Page.SAVED, in Study.pages -> Page.READ
            Page.FILTER, Page.SHIELD, Page.PARTNERS, Page.REPORT, Page.PREVIEW, Page.INVITE, Page.PAIR -> Page.PROTECTION
            else -> page
        }
        fun contains(page: Page) = tab(page) in pages
    }

    private val selectedIndex = pages.indexOf(tab(selected))
    private var previousIndex = pages.indexOf(tab(previous))
    private val highlight = View(ui)
    private val tabs = LinearLayout(ui)

    init {
        val radius = 48
        val dark = ui.dark
        background = ui.shape(ui.canvas, radius)
        clipToOutline = true
        elevation = ui.dp(2).toFloat()
        if (Build.VERSION.SDK_INT >= 28) {
            outlineAmbientShadowColor = ui.color("#6A577A")
            outlineSpotShadowColor = ui.color(if (dark) "#09070D" else "#887196")
        }

        // Draw only the scroll content behind the dock. Its children and labels stay sharp.
        if (Build.VERSION.SDK_INT >= 31) {
            val backdrop = object : View(ui) {
                private val source = IntArray(2)
                private val target = IntArray(2)
                override fun onDraw(canvas: Canvas) {
                    content.getLocationInWindow(source)
                    getLocationInWindow(target)
                    val save = canvas.save()
                    canvas.translate((source[0] - target[0]).toFloat(), (source[1] - target[1]).toFloat())
                    content.draw(canvas)
                    canvas.restoreToCount(save)
                }
            }
            val blur = ui.dp(12).toFloat()
            backdrop.setRenderEffect(RenderEffect.createBlurEffect(blur, blur, Shader.TileMode.CLAMP))
            addView(backdrop, LayoutParams(-1, -1))
            scroller.setOnScrollChangeListener { _, _, _, _, _ -> backdrop.invalidate() }
            content.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> backdrop.invalidate() }
        }
        fun glass(top: String, bottom: String, rim: String) = GradientDrawable(
            GradientDrawable.Orientation.TL_BR, intArrayOf(ui.color(top), ui.color(bottom))
        ).apply {
            cornerRadius = ui.dp(radius).toFloat()
            setStroke(ui.dp(1), ui.color(rim))
        }
        val surface = View(ui)
        surface.background = if (dark) glass("#FF393939", "#F0333333", "#88625770")
            else glass("#F7FAF9F7", "#FAF6F5F2", "#F8FFFFFF")
        addView(surface, LayoutParams(-1, -1))
        highlight.background = if (dark) glass("#FF242125", "#FF222123", "#66525055")
            else glass("#FFF2F1EF", "#F1E7E5E3", "#EBFFFFFF")
        addView(highlight)

        val inset = ui.dp(5)
        tabs.setPadding(inset, inset, inset, inset)
        val icons = listOf(R.drawable.tab_home, R.drawable.tab_book_filled, R.drawable.tab_shield)
        val names = listOf("Home", "Read", "Protection")
        pages.forEachIndexed { index, page ->
            val active = index == selectedIndex
            val color = if (active) ui.color(if (dark) "#F8F0FF" else "#53346D") else ui.ink
            val tab = Button(ui).apply {
                text = names[index]
                textSize = 11.5f
                typeface = ui.font
                isAllCaps = false
                isSelected = active
                gravity = Gravity.CENTER
                includeFontPadding = false
                minWidth = 0
                minimumWidth = 0
                minHeight = ui.dp(52)
                minimumHeight = ui.dp(52)
                setPadding(ui.dp(3), ui.dp(4), ui.dp(3), ui.dp(4))
                compoundDrawablePadding = ui.dp(2)
                val icon = requireNotNull(ui.getDrawable(icons[index])).mutate()
                icon.setTint(color)
                setCompoundDrawablesWithIntrinsicBounds(null, icon, null, null)
                setTextColor(color)
                stateListAnimator = null
                elevation = 0f
                background = RippleDrawable(ColorStateList.valueOf(ui.color("#23795791")), null, ui.shape(Color.WHITE, radius))
                setOnClickListener { if (ui.page != page) ui.show(page) }
            }
            tabs.addView(tab, LinearLayout.LayoutParams(0, -2, 1f))
        }
        addView(tabs, LayoutParams(-1, -2))
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec).coerceAtMost(ui.dp(if (resources.configuration.fontScale > 1.2f) 360 else 292))
        val exactWidth = MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY)
        tabs.measure(exactWidth, heightMeasureSpec)
        super.onMeasure(exactWidth, MeasureSpec.makeMeasureSpec(tabs.measuredHeight, MeasureSpec.EXACTLY))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        val tab = tabs.getChildAt(selectedIndex)
        highlight.layout(tab.left, tab.top, tab.right, tab.bottom)
        if (previousIndex >= 0 && previousIndex != selectedIndex && ValueAnimator.areAnimatorsEnabled()) {
            highlight.translationX = (tabs.getChildAt(previousIndex).left - tab.left).toFloat()
            highlight.animate().translationX(0f).setDuration(200).setInterpolator(DecelerateInterpolator()).start()
        }
        previousIndex = selectedIndex
    }
}
