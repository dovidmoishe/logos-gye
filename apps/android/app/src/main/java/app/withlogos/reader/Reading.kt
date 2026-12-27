package app.withlogos.reader

import android.app.AlertDialog
import android.content.Intent
import android.os.SystemClock
import android.view.MotionEvent
import android.widget.CheckBox
import android.widget.ImageView
import android.view.View
import android.graphics.Typeface
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.util.UUID
import kotlin.math.abs

internal class Reading(private val ui: ReaderActivity) {
    private var verses = emptyList<JSONObject>()
    private var position = 0
    private var loaded = false
    private var cursor: String? = null
    private var liked = emptySet<String>()
    private var bookmarks = emptyList<JSONObject>()
    private var topicsDue = false
    private var chapterVerse: JSONObject? = null
    private var seen: String? = null
    private var appeared = 0L
    private val account get() = ui.account
    private val legacy = ui.getSharedPreferences("reader", 0)
    private val offline get() = ui.prefs.getBoolean("offline", false)
    private val key get() = "reading." + (if (offline) "psalm" else account.owner)
    private val bundled by lazy { ui.assets.open("psalm23.json").bufferedReader().use { JSONObject(it.readText()).getJSONArray("verses").objects() } }
    private fun restore() = ui.prefs.getString(key, null)?.let(::JSONObject)
    fun resumeReference() = restore()?.optString("reference")
        ?: legacy.getString("reference", null)?.takeIf { account.email == null || offline }
    fun leave() {
        val old = seen ?: return
        seen = null
        val duration = (SystemClock.elapsedRealtime() - appeared).coerceIn(0, 60000)
        track(if (duration < 900) "VERSE_SKIP" else "VERSE_READ", old, duration)
    }
    fun reset() { seen = null; loaded = false; verses = emptyList(); position = 0; cursor = null; liked = emptySet(); bookmarks = emptyList(); topicsDue = false; chapterVerse = null }
    private fun track(kind: String, id: String, duration: Long = 0) {
        if (account.email == null) return
        val token = account.token
        ui.later { event(kind, id, token, duration) }
    }
    private fun event(kind: String, id: String, token: String, duration: Long = 0) {
        val payload = fields("eventType" to kind, "verseId" to id, "requestId" to UUID.randomUUID().toString(), "durationMs" to duration)
        val reply = Api.request("reading/interactions", payload, token) as JSONObject
        check(reply.getInt("accepted") == 1) { "Could not record this action." }
    }

    fun open(): Unit = with(ui) {
        title("Read", if (offline) "Explore KJV" else "•••") { if (offline) toggleOffline() else menu() }
        study.shortcuts()
        if (verses.isEmpty()) {
            val cached = if (!offline && account.email == null) legacy.getString("featured", null) else null
            verses = cached?.let { runCatching { JSONObject(it).getJSONArray("verses").objects() }.getOrNull() }?.takeIf { it.isNotEmpty() } ?: bundled
            val last = restore()
            if (!offline && last?.has("verseId") == true && verses.none { it.optString("verseId") == last.optString("verseId") }) verses = listOf(last) + verses
            position = verses.indexOfFirst { it.getString("reference") == resumeReference() }.coerceAtLeast(0)
        }
        val v = verses[position]
        val id = v.optString("verseId")
        val panel = column().apply { setPadding(dp(2), 0, 0, dp(24)) }
        panel.minimumHeight = dp((resources.configuration.screenHeightDp - 379).coerceAtLeast(280))
        panel.gravity = android.view.Gravity.CENTER_VERTICAL
        content.addView(panel)
        val landscapes = intArrayOf(
            R.drawable.horizon_0, R.drawable.horizon_1, R.drawable.horizon_2,
            R.drawable.horizon_3, R.drawable.horizon_4, R.drawable.horizon_5
        )
        val art = ImageView(this).apply {
            setImageResource(landscapes[position % landscapes.size])
            adjustViewBounds = true
            scaleType = ImageView.ScaleType.CENTER_CROP
            maxHeight = dp(190)
            background = shape(canvas, 20)
            clipToOutline = true
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        panel.addView(art, android.widget.LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(16) })
        label(v.getString("reference") + " · " + (v.optJSONObject("translation")?.optString("code") ?: "KJV"), 17, panel, accent).apply {
            typeface = font; textSize = 18.5f
            setCompoundDrawablesWithIntrinsicBounds(R.drawable.tab_book, 0, 0, 0)
            compoundDrawablePadding = dp(8)
        }
        val passage = v.getString("text")
        val size = when {
            passage.length < 80 -> 36
            passage.length > 150 -> 25
            else -> 30
        }
        val text = label(passage, size, panel).apply {
            typeface = Typeface.SERIF
            setLineSpacing(dp(4).toFloat(), 1f)
        }
        text.setPadding(0, dp(12), 0, dp(18))
        var down = 0f
        val swipe = View.OnTouchListener { view, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    down = e.y
                    view.parent.requestDisallowInterceptTouchEvent(true)
                }
                MotionEvent.ACTION_MOVE -> {
                    val direction = if (e.y < down) 1 else -1
                    if (abs(e.y - down) > dp(6) && (content.parent as? View)?.canScrollVertically(direction) == true) {
                        view.parent.requestDisallowInterceptTouchEvent(false)
                    }
                }
                MotionEvent.ACTION_UP -> {
                    view.parent.requestDisallowInterceptTouchEvent(false)
                    if (abs(e.y - down) > dp(40)) move(if (e.y < down) 1 else -1) else view.performClick()
                }
                MotionEvent.ACTION_CANCEL -> view.parent.requestDisallowInterceptTouchEvent(false)
            }
            true
        }
        art.setOnTouchListener(swipe)
        text.setOnTouchListener(swipe)
        if (id.isNotBlank()) {
            val line = row(panel)
            button("Read chapter", line) { chapterVerse = v; show(Page.CHAPTER) }
            button(if (bookmarks.any { it.getString("verseId") == id }) "Unsave" else "Save", line) { interact(v, true) }
            if (seen != id && account.email != null && loaded) {
                leave(); appeared = SystemClock.elapsedRealtime(); seen = id; track("VERSE_IMPRESSION", id)
            }
        }
        if (id.isBlank() && v.getString("reference").startsWith("Psalm 23:")) {
            button("Read chapter", panel) { chapterVerse = v; show(Page.CHAPTER) }.apply {
                layoutParams = android.widget.LinearLayout.LayoutParams(-2, -2)
                background = shape(if (dark) color("#373039") else color("#E8E3E8"), 28)
                setPadding(dp(22), 0, dp(22), 0); textSize = 18f; typeface = bodyFont
            }
        }
        val line = row()
        if (offline) {
            if (position > 0) button("Previous", line) { move(-1) }.background = null
            label("${position + 1} of ${verses.size}", 15, line).layoutParams = android.widget.LinearLayout.LayoutParams(0, -2, 1f)
        } else button("•••", line) {
            val like = if (id in liked) "Unlike" else "Like"
            val options = buildList {
                if (id.isNotBlank()) add(like)
                add("Share")
                if (position > 0) add("Previous")
                add("Refresh verses")
            }
            AlertDialog.Builder(this).setItems(options.toTypedArray()) { _, index ->
                when (options[index]) {
                    like -> interact(v, false)
                    "Previous" -> move(-1)
                    "Refresh verses" -> fetch(false)
                    else -> {
                        val share = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, v.getString("text") + "\n" + v.getString("reference") + " · KJV")
                        startActivity(Intent.createChooser(share, "Share verse"))
                        if (id.isNotBlank()) track("VERSE_SHARE", id)
                    }
                }
            }.show()
        }.contentDescription = "Verse actions"
        val more = position == verses.lastIndex && !offline
        button(if (offline && position == verses.lastIndex) "Finish reading" else if (!more) "Next verse" else if (cursor != null) "Keep reading" else if (account.email == null) "Sign in" else "Finish reading", line, true) {
            if (offline && position == verses.lastIndex) show(Page.HOME) else if (more && cursor == null) { if (account.email == null) signIn(Page.READ) else show(Page.HOME) } else move(1)
        }.apply {
            background = null; setTextColor(accent)
            gravity = android.view.Gravity.END or android.view.Gravity.CENTER_VERTICAL
            if (this.text == "Next verse") { contentDescription = "Next verse"; this.text = "↓   Next verse" }
        }
        if (!offline && position == verses.lastIndex) button("Back to Home") { show(Page.HOME) }

        if (!offline && !loaded) fetch(false)
        else remember(v)
    }
    private fun remember(v: JSONObject) { ui.prefs.edit().putString(key, v.toString()).apply() }
    private fun toggleOffline() { leave(); ui.prefs.edit().putBoolean("offline", !offline).apply(); reset(); ui.show(Page.READ) }
    private fun menu() {
        val options = mutableListOf(account.email ?: "Sign in to Logos")
        if (account.email != null) options.addAll(listOf("Reading topics", "Saved verses"))
        options.add(if (offline) "Explore KJV" else "Offline Psalm 23")
        AlertDialog.Builder(ui).setTitle("Reader options").setItems(options.toTypedArray()) { _, i ->
            when (options[i]) { "Reading topics" -> ui.show(Page.TOPICS); "Saved verses" -> ui.show(Page.SAVED)
                "Offline Psalm 23", "Explore KJV" -> toggleOffline(); else -> ui.signIn(Page.READ) }
        }.show()
    }
    private fun move(by: Int) {
        val target = position + by
        if (target in verses.indices) {
            leave(); position = target; remember(verses[target]); ui.show(Page.READ)
        } else if (target > position && cursor != null) fetch(true)
    }
    private data class PageData(val verses: List<JSONObject>, val next: String?, val library: JSONObject?, val needsTopics: Boolean)
    private fun fetch(append: Boolean) {
        val next = if (append) cursor else null
        val signed = account.email != null
        val last = if (append) null else restore()
        ui.load({
            if (signed) {
                val path = next?.let { "reading/feed?cursor=" + URLEncoder.encode(it, "UTF-8") } ?: "reading/feed"
                val feed = try { account.request(path) as JSONObject } catch (e: ApiError) {
                    if (next == null || e.status != 404) throw e
                    account.request("reading/feed") as JSONObject
                }
                val library = if (!append) account.request("reading/library") as JSONObject else null
                val profile = if (!append) account.request("reading/users/me") as JSONObject else null
                PageData(feed.getJSONArray("items").objects().map { it.getJSONObject("verse") },
                    feed.optString("nextCursor").takeUnless { it.isBlank() || it == "null" }, library, profile?.isNull("onboardingCompletedAt") == true)
            } else {
                val response = Api.request("reading/discover") as JSONObject
                PageData(response.getJSONArray("verses").objects(), null, null, false)
            }
        }) { data ->
            if (data.verses.isEmpty()) { ui.notice("No verses available yet. Offline Psalm 23 is in Options."); return@load }
            if (!signed) legacy.edit().putString("featured", fields("verses" to JSONArray(data.verses)).toString()).apply()
            val previousSize = verses.size
            val resume = data.verses.find { it.optString("reference") == last?.optString("reference") } ?: last?.takeIf { signed && it.has("verseId") }
            verses = ((if (append) verses else listOfNotNull(resume)) + data.verses).distinctBy { it.getString("verseId") }
            position = if (append) previousSize.coerceAtMost(verses.lastIndex) else 0
            cursor = data.next
            data.library?.let { liked = it.getJSONArray("liked").strings().toSet(); bookmarks = it.getJSONArray("saved").objects() }
            loaded = true
            if (data.needsTopics && !topicsDue) { topicsDue = true; ui.show(Page.TOPICS) }
            else ui.show(Page.READ)
        }
    }
    private fun interact(v: JSONObject, save: Boolean) {
        if (account.email == null) { ui.signIn(Page.READ); return }
        if (!loaded) { ui.notice("Refresh verses to load your library."); return }
        val id = v.getString("verseId")
        val remove = if (save) bookmarks.any { it.getString("verseId") == id } else id in liked
        val kind = if (save) { if (remove) "VERSE_UNSAVE" else "VERSE_SAVE" } else { if (remove) "VERSE_UNLIKE" else "VERSE_LIKE" }
        ui.load({ event(kind, id, account.token) }) {
            if (save) bookmarks = if (remove) bookmarks.filterNot { it.getString("verseId") == id } else listOf(v) + bookmarks
            else liked = if (remove) liked - id else liked + id
            ui.show(Page.READ)
        }
    }
    fun topics(): Unit = with(ui) {
        title("Reading topics", "Done") { show(Page.READ) }
        load({ (account.request("reading/topics") as JSONObject).getJSONArray("topics").objects() to
            (account.request("reading/library") as JSONObject).getJSONArray("topicIds").strings().toMutableSet() }) { (topics, selected) ->
            topics.forEach { topic ->
                val id = topic.getString("id")
                content.addView(CheckBox(this).apply { text = topic.getString("name"); setTextColor(ink); isChecked = id in selected
                    setOnCheckedChangeListener { _, yes -> if (yes) selected.add(id) else selected.remove(id) } })
            }
            fun persist(ids: Set<String>) {
                load({ account.request("reading/onboarding/topics", fields("topicIds" to JSONArray(ids))) }) {
                    reset(); show(Page.READ)
                }
            }
            button("Save topics", footer, true) { persist(selected) }
            if (topicsDue) button("Skip", footer) { persist(emptySet()) }
        }
    }
    fun saved(): Unit = with(ui) {
        title("Saved verses", "Done") { show(Page.READ) }
        load({ (account.request("reading/library") as JSONObject).getJSONArray("saved").objects() }) { rows ->
            bookmarks = rows
            if (rows.isEmpty()) label("No saved verses yet.")
            for (v in rows) button(v.getString("reference") + "\n" + v.getString("text")) {
                if (offline) prefs.edit().putBoolean("offline", false).apply()
                verses = (listOf(v) + verses.filter { it.has("verseId") }).distinctBy { it.optString("verseId") }
                position = 0; remember(v); show(Page.READ)
            }
        }
    }
    fun chapter(): Unit = with(ui) {
        val v = chapterVerse ?: return@with show(Page.READ)
        if (!v.has("verseId")) {
            content.setPadding(dp(22), dp(34), dp(22), dp(16))
            title("Psalm 23")
            label("King James Version", 16).setPadding(0, dp(4), 0, dp(16))
            bundled.forEachIndexed { index, verse ->
                val line = row()
                val selected = verse.getString("reference") == v.getString("reference")
                line.setPadding(dp(12), dp(12), dp(16), dp(12))
                (line.layoutParams as android.widget.LinearLayout.LayoutParams).bottomMargin = dp(18)
                if (selected) line.background = shape(if (dark) color("#39323D") else color("#EAE7E9"), 12)
                label((index + 1).toString(), 14, line, accent).setPadding(0, 0, dp(12), 0)
                label(verse.getString("text"), 17, line).apply {
                    textSize = 18.1f
                    breakStrategy = android.graphics.text.LineBreaker.BREAK_STRATEGY_SIMPLE
                    setPadding(0, 0, 0, 0)
                }
            }
            return@with
        }
        title(v.getString("book") + " " + v.getInt("chapter"), "Done") { show(Page.READ) }
        fun fetchChapter() = load({ (Api.request("reading/verses/" + v.getString("verseId") + "/chapter") as JSONObject).getJSONArray("verses").objects() }) { rows ->
            for (verse in rows) label(verse.getInt("verse").toString() + "   " + verse.getString("text"), 18)
        }
        fetchChapter()
    }
}
