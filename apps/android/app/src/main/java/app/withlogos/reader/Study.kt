package app.withlogos.reader

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.text.InputFilter
import android.text.InputType
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.ImageSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.text.style.TypefaceSpan
import android.view.Gravity
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.view.inputmethod.EditorInfo
import android.widget.CheckBox
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.io.IOException
import java.net.URLEncoder
import java.time.LocalDate

/** Bible browsing, search, highlights and notes, reading plans and the verse of the day. */
internal class Study(private val ui: ReaderActivity) {
    companion object {
        val pages = setOf(Page.BIBLE, Page.BOOK, Page.PASSAGE, Page.SEARCH, Page.NOTES, Page.PLANS, Page.PLAN)
        const val MIN_SIZE = 14
        const val MAX_SIZE = 30
        const val DEFAULT_SIZE = 19
    }

    // Navigation state. Saved across configuration changes.
    private var order = 0
    private var chapter = 0
    private var focus = 0
    private var anchor = 0
    private var newTestament = false
    private var passageReturn = Page.BIBLE
    private var searchReturn = Page.READ
    private var query = ""
    private var planId: String? = null
    private var planDay = 0
    private var allDays = false

    // Caches. Rebuilt after process death or a different account signs in.
    private var books: List<Book>? = null
    private var translations: List<Translation>? = null
    private var loaded: Chapter? = null
    private var loadedKey = ""
    private var notes = emptyMap<String, Annotation>()
    private var searched: Pair<String, SearchResult>? = null
    private var plans: List<PlanSummary>? = null
    private val planCache = mutableMapOf<String, Plan>()
    private var progress = emptyMap<String, PlanProgress>()
    private var progressLoaded = false
    private var verseViews = emptyMap<Int, View>()

    private val account get() = ui.account
    private val signedIn get() = account.email != null
    private val prefs get() = ui.prefs
    private val secondary get() = ui.color(if (ui.dark) "#C2BDC5" else "#69666A")
    private val scroller get() = ui.content.parent as? ScrollView
    var size: Int
        get() = prefs.getInt("study.size", DEFAULT_SIZE).coerceIn(MIN_SIZE, MAX_SIZE)
        private set(value) { prefs.edit().putInt("study.size", value.coerceIn(MIN_SIZE, MAX_SIZE)).apply() }
    private var translation: String
        get() = prefs.getString("study.translation", null) ?: "KJV"
        set(value) { prefs.edit().putString("study.translation", value).apply() }
    val last get() = ChapterRef.decode(prefs.getString("study.last", null))

    fun reset() {
        loaded = null; loadedKey = ""; notes = emptyMap(); progress = emptyMap(); progressLoaded = false
    }

    fun save(out: Bundle) {
        if (ui.page == Page.PASSAGE) visibleVerse()?.let { anchor = it }
        out.putInt("study.order", order); out.putInt("study.chapter", chapter)
        out.putInt("study.focus", focus); out.putInt("study.anchor", anchor)
        out.putBoolean("study.new", newTestament); out.putString("study.query", query)
        out.putString("study.passageReturn", passageReturn.name); out.putString("study.searchReturn", searchReturn.name)
        out.putString("study.plan", planId); out.putInt("study.planDay", planDay); out.putBoolean("study.allDays", allDays)
    }

    fun restore(state: Bundle?) {
        state ?: return
        order = state.getInt("study.order"); chapter = state.getInt("study.chapter")
        focus = state.getInt("study.focus"); anchor = state.getInt("study.anchor")
        newTestament = state.getBoolean("study.new"); query = state.getString("study.query").orEmpty()
        passageReturn = state.getString("study.passageReturn")?.let(Page::valueOf) ?: Page.BIBLE
        searchReturn = state.getString("study.searchReturn")?.let(Page::valueOf) ?: Page.READ
        planId = state.getString("study.plan"); planDay = state.getInt("study.planDay"); allDays = state.getBoolean("study.allDays")
    }

    fun back() = ui.show(when (ui.page) {
        Page.BOOK -> Page.BIBLE
        Page.PASSAGE -> passageReturn
        Page.SEARCH -> searchReturn
        Page.PLAN -> Page.PLANS
        else -> Page.READ
    })

    /** Opens a chapter, optionally scrolled to and marking one verse. */
    fun openPassage(bookOrder: Int, number: Int, verse: Int = 0, from: Page = ui.page, day: Int = 0) {
        order = bookOrder; chapter = number; focus = verse; anchor = 0
        if (from != Page.PASSAGE) { passageReturn = from; planDay = day }
        ui.show(Page.PASSAGE)
    }

    fun openSearch(from: Page) { searchReturn = from; ui.show(Page.SEARCH) }

    // ---- Shared building blocks ----

    private fun header(value: String, action: String? = null, description: String? = null, click: () -> Unit = {}) = with(ui) {
        val bar = row()
        bar.gravity = Gravity.CENTER_VERTICAL
        bar.minimumHeight = dp(66)
        backButton(bar) { back() }
        label(value, 19, bar).apply {
            gravity = Gravity.CENTER; typeface = font; setPadding(dp(6), 0, dp(6), 0)
            maxLines = 2; ellipsize = android.text.TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
            if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        }
        if (action == null) bar.addView(View(this), dp(46), 1)
        else button(action, bar, click = click).apply {
            layoutParams = LinearLayout.LayoutParams(-2, dp(46)).apply { marginStart = dp(4) }
            minWidth = dp(46); minimumWidth = dp(46)
            background = shape(card, 28); setPadding(dp(13), 0, dp(13), 0)
            textSize = 15f
            if (action == "search") {
                text = ""
                setCompoundDrawablesWithIntrinsicBounds(tinted(R.drawable.ic_search, ink), null, null, null)
                setPadding(dp(13), 0, dp(13), 0)
            }
            contentDescription = description ?: action
        }
        bar
    }

    private fun tinted(id: Int, color: Int) = requireNotNull(ui.getDrawable(id)).mutate().apply { setTint(color) }

    private fun message(title: String, detail: String, action: String? = null, click: () -> Unit = {}) = with(ui) {
        val panel = box().apply { setPadding(dp(22), dp(20), dp(22), dp(18)) }
        label(title, 19, panel).setPadding(0, 0, 0, dp(6))
        label(detail, 16, panel, secondary).setLineSpacing(dp(2).toFloat(), 1f)
        if (action != null) button(action, panel, true, click).apply {
            background = shape(accent, 16); (layoutParams as LinearLayout.LayoutParams).topMargin = dp(12)
        }
        panel
    }

    private fun friendly(error: Throwable) = when {
        error is ApiError -> error.message ?: "Please try again."
        error is IOException -> "Check your connection and try again."
        else -> error.localizedMessage ?: "Please try again."
    }

    /** Runs network work through the activity's loader and shows a retryable error state on failure. */
    private fun <T> fetch(work: () -> T, render: (T) -> Unit) {
        val shown = ui.page
        ui.load({ runCatching(work) }) { result ->
            result.onSuccess(render).onFailure { error ->
                // Let the activity handle expired sessions.
                if (error is ApiError && error.status == 401) throw error
                message("Couldn't load this", friendly(error), "Try again") { ui.show(shown) }
            }
        }
    }

    private fun signInPrompt(detail: String) {
        ui.confirm("Sign in to Logos", detail, "Sign in") { ui.signIn(ui.page) }
    }

    private fun refresh() {
        val y = scroller?.scrollY ?: 0
        ui.show(ui.page)
        scroller?.post { scroller?.scrollTo(0, y) }
    }

    private fun scripture(raw: String, into: SpannableStringBuilder = SpannableStringBuilder()): SpannableStringBuilder {
        val formatted = Scripture.format(raw)
        val start = into.length
        into.append(formatted.text)
        formatted.italics.forEach { into.setSpan(StyleSpan(Typeface.ITALIC), start + it.first, start + it.last + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
        return into
    }

    private fun bookName(ref: ChapterRef?) = ref?.let { r -> (books?.firstOrNull { it.order == r.order }?.name ?: loaded?.book?.takeIf { it.order == r.order }?.name)?.let { "$it ${r.chapter}" } }

    private fun loadBooks(): List<Book> {
        books?.let { return it }
        prefs.getString("study.books", null)?.let { cached ->
            runCatching { Book.list(JSONObject(cached)) }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { books = it; return it }
        }
        val json = Api.request("reading/books") as JSONObject
        return Book.list(json).also { books = it; prefs.edit().putString("study.books", json.toString()).apply() }
    }

    // ---- Read page shortcuts and Home ----

    fun shortcuts() = with(ui) {
        val strip = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false; clipToPadding = false }
        val line = LinearLayout(this)
        line.setPadding(dp(24), 0, dp(16), 0)
        strip.addView(line)
        content.addView(strip, LinearLayout.LayoutParams(-1, -2).apply { setMargins(-dp(24), -dp(6), -dp(24), dp(8)) })
        fun chip(name: String, description: String, icon: Int?, go: () -> Unit) = button(name, line, click = go).apply {
            layoutParams = LinearLayout.LayoutParams(-2, dp(44)).apply { marginEnd = dp(8) }
            background = shape(card, 22); setPadding(dp(16), 0, dp(16), 0); textSize = 15f; setTextColor(ink)
            contentDescription = description
            if (icon != null) { setCompoundDrawablesWithIntrinsicBounds(tinted(icon, accent), null, null, null); compoundDrawablePadding = dp(6) }
        }
        chip("Bible", "Bible books", R.drawable.tab_book) { show(Page.BIBLE) }
        chip("Search", "Search the Bible", R.drawable.ic_search) { openSearch(Page.READ) }
        chip("Plans", "Reading plans", null) { show(Page.PLANS) }
        chip("Highlights & Notes", "Highlights & Notes", R.drawable.ic_note) { show(Page.NOTES) }
    }

    fun verseOfTheDay() = with(ui) {
        val today = LocalDate.now().toString()
        val panel = box().apply {
            setPadding(dp(21), dp(16), dp(21), dp(18))
            (layoutParams as LinearLayout.LayoutParams).topMargin = dp(18)
            visibility = View.GONE
        }
        label("Verse of the day", 15, panel, accent).apply {
            typeface = font; setCompoundDrawablesWithIntrinsicBounds(tinted(R.drawable.tab_book, accent), null, null, null)
            compoundDrawablePadding = dp(8); setPadding(0, 0, 0, dp(8))
        }
        val text = label("", 20, panel).apply { typeface = Typeface.SERIF; setLineSpacing(dp(3).toFloat(), 1f) }
        val reference = label("", 15, panel, secondary).apply { setPadding(0, dp(8), 0, 0) }
        fun fill(json: JSONObject) {
            val verse = Verse.parse(json.getJSONObject("verse"))
            text.text = scripture(verse.text)
            reference.text = "${verse.reference} · ${verse.translation}"
            panel.visibility = View.VISIBLE
            panel.contentDescription = "Verse of the day, ${verse.reference}. ${verse.plain}"
            panel.isFocusable = true
            panel.setOnClickListener { openPassage(verse.bookOrder, verse.chapter, verse.number, Page.HOME) }
            panel.accessibilityDelegate = actionLabel("Open in chapter")
        }
        val cached = prefs.getString("study.votd", null)?.let { runCatching { JSONObject(it) }.getOrNull() }
        if (cached?.optString("date") == today) { runCatching { fill(cached) }; return@with }
        later {
            val fresh = runCatching { Api.request("reading/verse-of-the-day?date=$today") as JSONObject }.getOrNull() ?: return@later
            prefs.edit().putString("study.votd", fresh.toString()).apply()
            runOnUiThread { if (panel.isAttachedToWindow) runCatching { fill(fresh) } }
        }
    }

    private fun actionLabel(label: String) = object : View.AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(host, info)
            info.addAction(AccessibilityNodeInfo.AccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, label))
        }
    }

    // ---- Bible books ----

    fun bible(): Unit = with(ui) {
        header("Bible", "search", "Search the Bible") { openSearch(Page.BIBLE) }
        val cached = books ?: prefs.getString("study.books", null)?.let { runCatching { Book.list(JSONObject(it)) }.getOrNull() }
        books = cached
        last?.let { ref ->
            val name = bookName(ref) ?: "Chapter ${ref.chapter}"
            button("Continue reading\n$name") { openPassage(ref.order, ref.chapter, from = Page.BIBLE) }.apply {
                text = SpannableStringBuilder("Continue reading\n$name").apply {
                    setSpan(RelativeSizeSpan(.86f), 17, length, 0); setSpan(ForegroundColorSpan(secondary), 17, length, 0)
                }
                contentDescription = "Continue reading, $name"
                setCompoundDrawablesWithIntrinsicBounds(tinted(R.drawable.tab_book, accent), null, null, null)
                compoundDrawablePadding = dp(10); gravity = Gravity.CENTER_VERTICAL or Gravity.START
                textSize = 17f; minHeight = dp(72); setPadding(dp(17), 0, dp(12), 0); setTextColor(ink)
                (layoutParams as LinearLayout.LayoutParams).bottomMargin = dp(12)
            }
        }
        val picker = row(box().apply { setPadding(dp(4), dp(4), dp(4), dp(4)); background = shape(if (dark) color("#3B383D") else color("#EEEDF0"), 18) })
        for ((testament, name) in listOf(false to "Old Testament", true to "New Testament")) {
            val selected = newTestament == testament
            button(name, picker) { newTestament = testament; show(page) }.apply {
                background = if (selected) shape(card, 15) else null
                minHeight = dp(40); minimumHeight = dp(40); setPadding(0, 0, 0, 0); setTextColor(ink); textSize = 15f
                isSelected = selected
                contentDescription = name + if (selected) ", selected" else ""
            }
        }
        fun render(list: List<Book>) {
            val group = box().apply { setPadding(dp(20), dp(2), dp(12), dp(2)) }
            val shown = list.filter { it.newTestament == newTestament }
            shown.forEachIndexed { index, book ->
                if (index > 0) divider(group)
                listAction(book.name, group) {
                    if (book.chapters == 1) openPassage(book.order, 1, from = Page.BIBLE) else { order = book.order; show(Page.BOOK) }
                }.apply {
                    text = SpannableStringBuilder(book.name).apply {
                        val start = length; append("   ${book.chapters}")
                        setSpan(ForegroundColorSpan(secondary), start, length, 0); setSpan(RelativeSizeSpan(.8f), start, length, 0)
                    }
                    contentDescription = "${book.name}, ${book.chapters} " + if (book.chapters == 1) "chapter" else "chapters"
                    background = null; setTextColor(ink); minHeight = dp(50)
                }
            }
        }
        if (cached != null) render(cached) else fetch({ loadBooks() }) { render(it) }
    }

    fun book(): Unit = with(ui) {
        val book = books?.firstOrNull { it.order == order }
        if (book == null) { fetch({ loadBooks() }) { if (it.any { b -> b.order == order }) show(Page.BOOK) else show(Page.BIBLE) }; return@with }
        header(book.name)
        label("Choose a chapter", 16, tint = secondary).setPadding(dp(4), 0, 0, dp(10))
        val columns = if (resources.configuration.fontScale > 1.3f) 4 else if (resources.configuration.screenWidthDp > 600) 8 else 5
        var line: LinearLayout? = null
        for (number in 1..book.chapters) {
            if ((number - 1) % columns == 0) line = row().apply { (layoutParams as LinearLayout.LayoutParams).bottomMargin = dp(4) }
            val current = last == ChapterRef(book.order, number)
            button(number.toString(), line!!) { openPassage(book.order, number, from = Page.BOOK) }.apply {
                minHeight = dp(54); textSize = 17f; typeface = bodyFont; setTextColor(if (current) canvas else ink)
                background = shape(if (current) accent else card, 16)
                contentDescription = "${book.name} chapter $number" + if (current) ", last read" else ""
            }
        }
        val remainder = book.chapters % columns
        if (remainder != 0) repeat(columns - remainder) { line!!.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f).apply { setMargins(dp(2), 0, dp(2), 0) }) }
    }

    // ---- Chapter reader ----

    private fun key() = "$order:$chapter:$translation:${account.owner}"

    fun passage(): Unit = with(ui) {
        if (order <= 0 || chapter <= 0) return@with show(Page.BIBLE)
        val ready = loaded?.takeIf { loadedKey == key() }
        if (ready == null) {
            header(bookName(ChapterRef(order, chapter)) ?: "Chapter $chapter")
            val wanted = key()
            val signed = signedIn
            val code = translation
            fetch({
                val list = translations ?: runCatching { Translation.list(Api.request("reading/translations") as JSONObject) }.getOrNull()
                runCatching { loadBooks() }
                val use = if (list != null && list.none { it.code == code }) list.firstOrNull()?.code ?: "KJV" else code
                val result = Chapter.parse(Api.request("reading/books/$order/chapters/$chapter?translation=" + URLEncoder.encode(use, "UTF-8")) as JSONObject)
                val marks = if (!signed) emptyList() else try {
                    Annotation.list(account.request("reading/annotations?book=$order&chapter=$chapter") as JSONObject)
                } catch (e: ApiError) { if (e.status == 401) throw e; emptyList() }
                Triple(list, use, result to marks)
            }) { (list, use, data) ->
                translations = list
                if (use != code) translation = use
                loaded = data.first; loadedKey = if (use != code) key() else wanted
                notes = data.second.associateBy { it.verseId }
                show(Page.PASSAGE)
            }
            return@with
        }
        prefs.edit().putString("study.last", ChapterRef(order, chapter).encode()).apply()
        val bar = header(ready.title, "Aa", "Reading options") { readingOptions() }
        bar.getChildAt(1).apply {
            isClickable = true; isFocusable = true
            setOnClickListener { show(Page.BOOK) }
            accessibilityDelegate = actionLabel("Choose another chapter in ${ready.book.name}")
        }
        val list = column()
        content.addView(list, LinearLayout.LayoutParams(-1, -2).apply { setMargins(-dp(10), 0, -dp(10), 0) })
        val views = mutableMapOf<Int, View>()
        for (verse in ready.verses) views[verse.number] = verseRow(verse, list)
        verseViews = views
        label(ready.verses.firstOrNull()?.translation?.let { code -> translations?.firstOrNull { it.code == code }?.name ?: code }.orEmpty(), 14, tint = secondary)
            .setPadding(dp(4), dp(10), 0, dp(6))
        if (planDay > 0 && passageReturn == Page.PLAN) planId?.let { id ->
            val state = progress[id]
            if (state != null && planDay !in state.completed) button("Mark Day $planDay complete", primary = true) { markDay(id, planDay, true) { back() } }
                .apply { background = shape(accent, 18) }
        }
        val nav = row().apply { (layoutParams as LinearLayout.LayoutParams).topMargin = dp(8) }
        fun step(ref: ChapterRef?, forward: Boolean) {
            if (ref == null) { nav.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f)); return }
            val name = bookName(ref) ?: if (forward) "Next chapter" else "Previous chapter"
            button(if (forward) "$name  ›" else "‹  $name", nav) { openPassage(ref.order, ref.chapter) }.apply {
                contentDescription = (if (forward) "Next chapter, " else "Previous chapter, ") + name
                setTextColor(ink); textSize = 15f
            }
        }
        step(ready.previous, false); step(ready.next, true)
        val target = if (anchor > 0) anchor else focus
        if (target > 0) content.post {
            val view = verseViews[target] ?: return@post
            val top = generateSequence(view) { it.parent as? View }.takeWhile { it != content }.sumOf { it.top }
            scroller?.scrollTo(0, (top - dp(if (anchor > 0) 8 else 96)).coerceAtLeast(0))
            anchor = 0
        }
    }

    private fun visibleVerse(): Int? {
        val y = scroller?.scrollY ?: return null
        return verseViews.entries.sortedBy { it.key }.firstOrNull { (_, view) ->
            val top = generateSequence(view) { it.parent as? View }.takeWhile { it != ui.content }.sumOf { it.top }
            top + view.height > y
        }?.key
    }

    private fun verseRow(verse: Verse, parent: LinearLayout): View = with(ui) {
        val mark = notes[verse.id]
        val text = SpannableStringBuilder()
        text.append(verse.number.toString())
        text.setSpan(ForegroundColorSpan(accent), 0, text.length, 0)
        text.setSpan(RelativeSizeSpan(.68f), 0, text.length, 0)
        if (Build.VERSION.SDK_INT >= 28) text.setSpan(TypefaceSpan(font), 0, text.length, 0)
        text.append("  ")
        scripture(verse.text, text)
        if (mark?.note != null) {
            text.append("  ")
            val icon = tinted(R.drawable.ic_note, accent).apply { val s = dp(size - 2); setBounds(0, 0, s, s) }
            text.append("\u200B")
            text.setSpan(ImageSpan(icon, ImageSpan.ALIGN_BASELINE), text.length - 1, text.length, 0)
        }
        val view = TextView(this).apply {
            this.text = text; textSize = size.toFloat(); setTextColor(ink); typeface = Typeface.SERIF
            setLineSpacing(dp(4).toFloat() * size / DEFAULT_SIZE, 1f)
            setPadding(dp(10), dp(5), dp(10), dp(5))
            val fill = mark?.color?.let { color(it.hex(dark)) } ?: android.graphics.Color.TRANSPARENT
            background = shape(fill, 10).apply { if (verse.number == focus) setStroke(dp(2), accent) }
            isClickable = true; isFocusable = true
            contentDescription = buildString {
                append("Verse ${verse.number}. ")
                mark?.color?.let { append("Highlighted ${it.label.lowercase()}. ") }
                if (mark?.note != null) append("Has a note. ")
                append(verse.plain)
            }
            accessibilityDelegate = actionLabel("Highlight, note, copy or share")
            setOnClickListener { verseActions(verse) }
        }
        parent.addView(view, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(2) })
        view
    }

    private fun readingOptions() = with(ui) {
        val sheet = column().apply { setPadding(dp(22), dp(18), dp(22), dp(8)) }
        val dialog = AlertDialog.Builder(this).setView(sheet).setPositiveButton("Done", null).create()
        label("Text size", 17, sheet).typeface = font
        val line = row(sheet)
        val preview = label("Aa · $size", 16, sheet, secondary).apply { gravity = Gravity.CENTER }
        fun change(by: Int) { size += by; preview.text = "Aa · $size"; refresh() }
        val well = if (dark) color("#3B383D") else color("#EEEDF0")
        button("A−", line) { change(-1) }.apply { contentDescription = "Smaller text"; textSize = 15f; background = shape(well, 16) }
        button("A+", line) { change(1) }.apply { contentDescription = "Larger text"; textSize = 21f; background = shape(well, 16) }
        val options = translations.orEmpty()
        if (options.size > 1) {
            label("Translation", 17, sheet).apply { typeface = font; setPadding(0, dp(14), 0, dp(4)) }
            for (option in options) listAction((if (option.code == translation) "✓  " else "    ") + option.name + " (${option.code})", sheet) {
                dialog.dismiss()
                if (option.code != translation) { translation = option.code; anchor = visibleVerse() ?: 0; show(Page.PASSAGE) }
            }.apply { contentDescription = option.name + if (option.code == translation) ", selected" else ""; background = null; setTextColor(ink) }
        }
        dialog.show()
    }

    private fun verseActions(verse: Verse) = with(ui) {
        val mark = notes[verse.id]
        focus = 0
        val sheet = column().apply { setPadding(dp(22), dp(18), dp(22), dp(6)) }
        val dialog = AlertDialog.Builder(this).setView(sheet).create()
        label(verse.reference, 19, sheet).typeface = font
        label("Highlight", 14, sheet, secondary).setPadding(0, dp(6), 0, dp(6))
        val swatches = row(sheet)
        swatches.gravity = Gravity.CENTER_VERTICAL
        for (tone in Highlight.entries) {
            val selected = mark?.color == tone
            swatches.addView(View(this).apply {
                background = shape(color(tone.hex(dark)), 22).apply { setStroke(dp(if (selected) 3 else 1), if (selected) accent else secondary) }
                contentDescription = "${tone.label} highlight" + if (selected) ", selected" else ""
                isSelected = selected; isClickable = true; isFocusable = true
                setOnClickListener {
                    dialog.dismiss()
                    if (!signedIn) signInPrompt("Highlights and notes are saved to your Logos account.")
                    else annotate(verse, if (selected) null else tone, mark?.note)
                }
            }, LinearLayout.LayoutParams(dp(40), dp(40)).apply { marginEnd = dp(10) })
        }
        if (mark?.color != null) button("Clear", swatches) { dialog.dismiss(); annotate(verse, null, mark.note) }.apply {
            layoutParams = LinearLayout.LayoutParams(-2, dp(40)); background = null; contentDescription = "Remove highlight"
        }
        sheet.addView(View(this), -1, dp(12))
        divider(sheet)
        fun action(name: String, go: () -> Unit) = listAction(name, sheet) { dialog.dismiss(); go() }.apply { background = null; setTextColor(ink); setPadding(0, 0, 0, 0) }
        action(if (mark?.note != null) "Edit note" else "Add note") {
            if (!signedIn) signInPrompt("Highlights and notes are saved to your Logos account.") else noteEditor(verse)
        }
        action("Copy") {
            (getSystemService(ClipboardManager::class.java)).setPrimaryClip(ClipData.newPlainText(verse.reference, verse.shareText()))
            if (Build.VERSION.SDK_INT < 33) notice("Copied ${verse.reference}.")
        }
        action("Share") {
            startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, verse.shareText()), "Share verse"))
        }
        dialog.show()
    }

    private fun noteEditor(verse: Verse) = with(ui) {
        val mark = notes[verse.id]
        val frame = column().apply { setPadding(dp(22), dp(8), dp(22), 0) }
        label(verse.plain, 15, frame, secondary).apply { maxLines = 3; ellipsize = android.text.TextUtils.TruncateAt.END }
        val field = EditText(this).apply {
            hint = "Write a note"; setText(mark?.note.orEmpty()); setTextColor(ink); typeface = bodyFont
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            minLines = 3; maxLines = 8; gravity = Gravity.TOP or Gravity.START
            filters = arrayOf(InputFilter.LengthFilter(5000))
            setHintTextColor(secondary)
            background = shape(card, 14).apply { setStroke(dp(1), if (dark) color("#48444B") else color("#DDD6E0")) }
            setPadding(dp(14), dp(12), dp(14), dp(12))
            contentDescription = "Note for ${verse.reference}"
        }
        frame.addView(field, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        val builder = AlertDialog.Builder(this).setTitle("Note · ${verse.reference}").setView(frame)
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Save") { _, _ -> annotate(verse, mark?.color, field.text.toString()) }
        if (mark?.note != null) builder.setNeutralButton("Delete") { _, _ -> annotate(verse, mark.color, null) }
        builder.show()
        field.requestFocus()
    }

    private fun annotate(verse: Verse, color: Highlight?, note: String?) {
        val body = Annotation.body(color, note)
        fetchQuiet({ Annotation.parse(account.request("reading/annotations/${verse.id}", body, "PUT") as JSONObject) }) { saved ->
            notes = if (saved.empty) notes - verse.id else notes + (verse.id to saved.copy(verse = verse))
            refresh()
        }
    }

    /** For actions on an already-rendered page: errors appear as a notice instead of replacing the page. */
    private fun <T> fetchQuiet(work: () -> T, done: (T) -> Unit) {
        ui.load({ runCatching(work) }) { result ->
            result.onSuccess(done).onFailure { error ->
                if (error is ApiError && error.status == 401) throw error
                ui.notice(friendly(error))
            }
        }
    }

    // ---- Search ----

    fun search(): Unit = with(ui) {
        header("Search")
        val field = input("John 3:16, Psalm 23 or words", InputType.TYPE_CLASS_TEXT).apply {
            setText(query); imeOptions = EditorInfo.IME_ACTION_SEARCH
            setCompoundDrawablesWithIntrinsicBounds(tinted(R.drawable.ic_search, secondary), null, null, null)
            compoundDrawablePadding = dp(8); contentDescription = "Search the Bible"
        }
        fun run() {
            val text = field.text.toString().trim()
            if (text.length < 2) { notice("Enter at least 2 characters."); return }
            query = text; searched = null; show(Page.SEARCH)
        }
        field.setOnEditorActionListener { _, id, _ -> if (id == EditorInfo.IME_ACTION_SEARCH) { run(); true } else false }
        button("Search", primary = true) { run() }.apply { background = shape(accent, 16) }
        if (query.isBlank()) {
            label("Search by reference, like John 3:16 or Ps 23, or by words, like “still waters”.", 16, tint = secondary).setPadding(dp(4), dp(12), dp(4), 0)
            field.requestFocus()
            return@with
        }
        val code = translation
        val current = query
        val cached = searched?.takeIf { it.first == current }?.second
        if (cached != null) results(cached, current)
        else fetch({ SearchResult.parse(Api.request("reading/search?q=" + URLEncoder.encode(current, "UTF-8") + "&translation=" + URLEncoder.encode(code, "UTF-8")) as JSONObject) }) {
            searched = current to it; results(it, current)
        }
    }

    private fun results(result: SearchResult, text: String) = with(ui) {
        val target = result.reference
        if (target != null) {
            val name = target.book + " " + target.chapter + (target.verse?.let { ":$it" } ?: "")
            button("Open $name", primary = true) { openPassage(target.order, target.chapter, target.verse ?: 0, Page.SEARCH) }.apply {
                background = shape(ink, 18); (layoutParams as LinearLayout.LayoutParams).topMargin = dp(12)
            }
            if (result.verses.isEmpty()) { message("No verses found", "$name isn't available in this translation."); return@with }
        } else if (result.verses.isEmpty()) {
            message("No matches", "No verses match “$text”. Try fewer words or a reference like John 3:16."); return@with
        } else label(if (result.verses.size >= 50) "Top 50 matches" else "${result.verses.size} " + if (result.verses.size == 1) "match" else "matches", 15, tint = secondary)
            .setPadding(dp(4), dp(14), 0, dp(6))
        val words = if (target == null) text.lowercase().split(Regex("[^\\p{L}\\p{N}']+")).filter { it.length > 1 } else emptyList()
        for (verse in result.verses.take(if (target != null) 200 else 50)) {
            val card = box().apply { isClickable = true; isFocusable = true; setPadding(dp(18), dp(12), dp(18), dp(14)) }
            label(verse.reference, 16, card, accent).apply { typeface = font; setPadding(0, 0, 0, dp(4)) }
            val body = scripture(verse.text)
            val lower = body.toString().lowercase()
            for (word in words) {
                var at = lower.indexOf(word)
                while (at >= 0) { body.setSpan(StyleSpan(Typeface.BOLD), at, at + word.length, 0); at = lower.indexOf(word, at + word.length) }
            }
            label("", 17, card).apply { this.text = body; typeface = Typeface.SERIF; setLineSpacing(dp(2).toFloat(), 1f); setPadding(0, 0, 0, 0) }
            card.contentDescription = "${verse.reference}. ${verse.plain}"
            card.accessibilityDelegate = actionLabel("Open in chapter")
            card.setOnClickListener { openPassage(verse.bookOrder, verse.chapter, verse.number, Page.SEARCH) }
        }
    }

    // ---- Highlights & Notes ----

    fun notesList(): Unit = with(ui) {
        header("Highlights & Notes")
        if (!signedIn) {
            message("Keep what stands out", "Sign in to highlight verses and write notes. They're saved to your Logos account.", "Sign in") { signIn(Page.NOTES) }
            return@with
        }
        fetch({ Annotation.newestFirst(Annotation.list(account.request("reading/annotations") as JSONObject)) }) { rows ->
            val shown = rows.filter { it.verse != null && !it.empty }
            if (shown.isEmpty()) {
                message("No highlights or notes yet", "Open a chapter and tap any verse to highlight it or add a note.", "Open the Bible") { show(Page.BIBLE) }
                return@fetch
            }
            label("${shown.size} " + if (shown.size == 1) "verse" else "verses", 15, tint = secondary).setPadding(dp(4), 0, 0, dp(6))
            for (mark in shown) {
                val verse = mark.verse!!
                val card = box().apply { isClickable = true; isFocusable = true; setPadding(dp(18), dp(12), dp(18), dp(14)) }
                val top = row(card).apply { gravity = Gravity.CENTER_VERTICAL }
                if (mark.color != null) top.addView(View(this).apply { background = shape(color(mark.color.hex(dark)), 8).apply { setStroke(dp(1), secondary) } },
                    LinearLayout.LayoutParams(dp(14), dp(14)).apply { marginEnd = dp(8) })
                label("${verse.reference} · ${verse.translation}", 16, top, accent).apply { typeface = font; setPadding(0, 0, 0, 0) }
                label("", 17, card).apply {
                    text = scripture(verse.text); typeface = Typeface.SERIF; maxLines = 4; ellipsize = android.text.TextUtils.TruncateAt.END
                    setPadding(dp(if (mark.color != null) 6 else 0), dp(6), dp(6), dp(2))
                    if (mark.color != null) background = shape(color(mark.color.hex(dark)), 8)
                }
                mark.note?.let { note ->
                    label(note, 15, card, secondary).apply {
                        maxLines = 4; ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(0, dp(8), 0, 0)
                        setCompoundDrawablesWithIntrinsicBounds(tinted(R.drawable.ic_note, accent), null, null, null); compoundDrawablePadding = dp(6)
                    }
                }
                card.contentDescription = buildString {
                    append(verse.reference); append(". ")
                    mark.color?.let { append("Highlighted ${it.label.lowercase()}. ") }
                    append(verse.plain)
                    mark.note?.let { append(" Note: $it") }
                }
                card.accessibilityDelegate = actionLabel("Open in chapter")
                card.setOnClickListener { openPassage(verse.bookOrder, verse.chapter, verse.number, Page.NOTES) }
            }
        }
    }

    // ---- Reading plans ----

    private fun loadProgress(): Map<String, PlanProgress> = if (!signedIn) emptyMap() else
        PlanProgress.list(account.request("reading/plans/progress") as JSONObject).associateBy { it.planId }.also { progressLoaded = true }

    private fun progressBar(parent: LinearLayout, done: Int, total: Int) = with(ui) {
        parent.addView(ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = total; progress = done
            progressTintList = ColorStateList.valueOf(accent)
            progressBackgroundTintList = ColorStateList.valueOf(if (dark) color("#4B4650") else color("#D6D1D7"))
            contentDescription = "$done of $total days complete"
        }, LinearLayout.LayoutParams(-1, dp(8)).apply { topMargin = dp(8); bottomMargin = dp(4) })
    }

    fun plansList(): Unit = with(ui) {
        header("Reading plans")
        if (!signedIn) label("Sign in to start a plan and keep your place.", 15, tint = secondary).setPadding(dp(4), 0, 0, dp(8))
        val signed = signedIn
        fetch({ (plans ?: PlanSummary.list(Api.request("reading/plans") as JSONObject)) to (if (signed) loadProgress() else emptyMap()) }) { (list, state) ->
            plans = list; progress = state
            if (list.isEmpty()) { message("No plans yet", "Reading plans will appear here."); return@fetch }
            val ordered = list.sortedBy { if (state.containsKey(it.id)) 0 else 1 }
            var section: Boolean? = null
            for (plan in ordered) {
                val mine = state[plan.id]
                if (signed && section != (mine != null)) {
                    section = mine != null
                    sectionLabel(if (mine != null) "Your plans" else "More plans").setPadding(dp(4), dp(10), 0, dp(6))
                }
                val card = box().apply { isClickable = true; isFocusable = true; setPadding(dp(20), dp(14), dp(20), dp(16)) }
                label(plan.title, 19, card).setPadding(0, 0, 0, dp(2))
                label(plan.description, 15, card, secondary).setPadding(0, 0, 0, dp(4))
                if (mine != null) {
                    progressBar(card, mine.done(plan.length), plan.length)
                    label(mine.summary(plan.length), 14, card, accent).setPadding(0, dp(2), 0, 0)
                } else label("${plan.length} days", 14, card, accent).setPadding(0, dp(2), 0, 0)
                card.contentDescription = plan.title + ". " + plan.description + ". " + (mine?.summary(plan.length) ?: "${plan.length} days")
                card.setOnClickListener { planId = plan.id; allDays = false; show(Page.PLAN) }
            }
        }
    }

    fun plan(): Unit = with(ui) {
        val id = planId ?: return@with show(Page.PLANS)
        header("Reading plan")
        val cached = planCache[id]
        val signed = signedIn
        if (cached != null && (!signed || progressLoaded)) return@with planDetail(cached)
        fetch({ (cached ?: Plan.parse(Api.request("reading/plans/" + URLEncoder.encode(id, "UTF-8")) as JSONObject)) to loadProgress() }) { (plan, state) ->
            planCache[id] = plan; progress = state
            planDetail(plan)
        }
    }

    private fun planDetail(plan: Plan) = with(ui) {
        val mine = progress[plan.id]
        val total = plan.days.size
        val intro = box().apply { setPadding(dp(22), dp(18), dp(22), dp(18)) }
        label(plan.title, 26, intro).setPadding(0, 0, 0, dp(4))
        label(plan.description, 16, intro, secondary)
        if (mine == null) {
            label("$total days", 14, intro, accent)
            button("Start plan", intro, true) {
                if (!signedIn) { signInPrompt("Sign in to start this plan and keep track of your days."); return@button }
                fetchQuiet({ PlanProgress.parse(account.request("reading/plans/${plan.id}/start", JSONObject()) as JSONObject) }) {
                    progress = progress + (plan.id to it); refresh()
                }
            }.apply { background = shape(accent, 16); (layoutParams as LinearLayout.LayoutParams).topMargin = dp(10) }
        } else {
            progressBar(intro, mine.done(total), total)
            label(mine.summary(total), 15, intro, accent)
            val next = mine.nextUnread(total)?.let { n -> plan.days.firstOrNull { it.day == n } }
            if (next != null) button("Continue · Day ${next.day}: ${next.label}", intro, true) { openDay(plan, next) }.apply {
                background = shape(accent, 16); (layoutParams as LinearLayout.LayoutParams).topMargin = dp(10)
            } else label("You finished this plan.", 17, intro).typeface = font
            button("Leave plan", intro) {
                confirm("Leave this plan?", "Your checked-off days for ${plan.title} will be removed.", "Leave plan") {
                    fetchQuiet({ account.request("reading/plans/${plan.id}", method = "DELETE") }) {
                        progress = progress - plan.id; refresh()
                    }
                }
            }.apply { background = null; setTextColor(accent) }
        }
        sectionLabel("Days").setPadding(dp(4), dp(10), 0, dp(6))
        val next = mine?.nextUnread(total) ?: 1
        val window = if (allDays || total <= 40) plan.days else plan.days.filter { it.day in (next - 2)..(next + 27) }
        val group = box().apply { setPadding(dp(10), dp(2), dp(14), dp(2)) }
        window.forEachIndexed { index, day ->
            if (index > 0) divider(group)
            val line = row(group).apply { gravity = Gravity.CENTER_VERTICAL }
            val complete = mine != null && day.day in mine.completed
            line.addView(CheckBox(this).apply {
                isChecked = complete; buttonTintList = ColorStateList.valueOf(accent)
                contentDescription = "Mark Day ${day.day} complete"
                setOnClickListener {
                    if (mine == null) { isChecked = false; if (!signedIn) signInPrompt("Sign in to start this plan and keep track of your days.") else notice("Start this plan to check off days."); return@setOnClickListener }
                    markDay(plan.id, day.day, isChecked) { refresh() }
                }
            }, LinearLayout.LayoutParams(dp(48), dp(48)))
            listAction("", line) { openDay(plan, day) }.apply {
                text = SpannableStringBuilder("Day ${day.day}\n${day.label}").apply {
                    val start = indexOf('\n') + 1
                    setSpan(ForegroundColorSpan(secondary), start, length, 0); setSpan(RelativeSizeSpan(.85f), start, length, 0)
                }
                contentDescription = "Open Day ${day.day}, ${day.label}"
                background = null; setTextColor(if (complete) secondary else ink); textSize = 17f; minHeight = dp(58)
            }
        }
        if (window.size < total) button("Show all $total days") { allDays = true; refresh() }
    }

    private fun openDay(plan: Plan, day: PlanDay) {
        val readings = day.readings
        if (readings.size <= 1) { readings.firstOrNull()?.let { planId = plan.id; openPassage(it.order, it.chapter, from = Page.PLAN, day = day.day) }; return }
        AlertDialog.Builder(ui).setTitle("Day ${day.day}").setItems(readings.map { it.label }.toTypedArray()) { _, index ->
            planId = plan.id; openPassage(readings[index].order, readings[index].chapter, from = Page.PLAN, day = day.day)
        }.show()
    }

    private fun markDay(id: String, day: Int, completed: Boolean, done: () -> Unit) {
        fetchQuiet({ PlanProgress.parse(account.request("reading/plans/$id/days/$day", fields("completed" to completed), "PUT") as JSONObject) }) {
            progress = progress + (id to it); done()
        }
    }
}
