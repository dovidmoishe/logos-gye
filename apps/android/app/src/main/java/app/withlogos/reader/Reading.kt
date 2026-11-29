package app.withlogos.reader

import android.app.AlertDialog
import android.content.Intent
import android.os.SystemClock
import android.view.MotionEvent
import android.widget.CheckBox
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
        title("Read", "Options") { menu() }
        if (verses.isEmpty()) {
            val cached = if (!offline && account.email == null) legacy.getString("featured", null) else null
            verses = cached?.let { runCatching { JSONObject(it).getJSONArray("verses").objects() }.getOrNull() }?.takeIf { it.isNotEmpty() } ?: bundled
            val last = restore()
            if (!offline && last?.has("verseId") == true && verses.none { it.optString("verseId") == last.optString("verseId") }) verses = listOf(last) + verses
            position = verses.indexOfFirst { it.getString("reference") == resumeReference() }.coerceAtLeast(0)
        }
        val v = verses[position]
        val id = v.optString("verseId")
        val panel = box()
        label(v.getString("reference") + " · " + (v.optJSONObject("translation")?.optString("code") ?: "KJV"), 19, panel, accent)
        val text = label(v.getString("text"), 32, panel)
        text.setPadding(0, dp(28), 0, dp(30))
        var down = 0f
        text.setOnTouchListener { view, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { down = e.y; view.parent.requestDisallowInterceptTouchEvent(true) }
                MotionEvent.ACTION_UP -> { view.parent.requestDisallowInterceptTouchEvent(false); if (abs(e.y - down) > dp(40)) move(if (e.y < down) 1 else -1) else view.performClick() }
            }; true
        }
        if (id.isNotBlank()) {
            val line = row(panel)
            button("Read chapter", line) { chapterVerse = v; show(Page.CHAPTER) }
            button(if (bookmarks.any { it.getString("verseId") == id }) "Unsave" else "Save", line) { interact(v, true) }
            button(if (id in liked) "Unlike" else "Like", panel) { interact(v, false) }
            if (seen != id && account.email != null && loaded) {
                leave(); appeared = SystemClock.elapsedRealtime(); seen = id; track("VERSE_IMPRESSION", id)
            }
        }
        if (id.isBlank() && v.getString("reference").startsWith("Psalm 23:")) {
            button("Read chapter", panel) { chapterVerse = v; show(Page.CHAPTER) }
            label("${position + 1} of ${verses.size}", 14, panel)
        }
        button("Share", panel) {
            val share = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, v.getString("text") + "\n" + v.getString("reference") + " · KJV")
            startActivity(Intent.createChooser(share, "Share verse"))
            if (id.isNotBlank()) track("VERSE_SHARE", id)
        }
        val line = row()
        button("Previous", line) { move(-1) }.isEnabled = position > 0
        val more = position == verses.lastIndex && !offline
        button(if (!more) "Next verse" else if (cursor != null) "Keep reading" else if (account.email == null) "Sign in" else "Finish reading", line, true) {
            if (more && cursor == null) { if (account.email == null) signIn(Page.READ) else show(Page.HOME) } else move(1)
        }.isEnabled = !offline || position < verses.lastIndex
        if (position == verses.lastIndex) button("Back to Home") { show(Page.HOME) }
        if (offline) button("Explore KJV") { toggleOffline() } else button("Refresh verses") { fetch(false) }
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
            title("Psalm 23", "Done") { show(Page.READ) }
            label("King James Version", 15)
            bundled.forEachIndexed { index, row -> label("${index + 1}   " + row.getString("text"), 18,
                tint = if (row.getString("reference") == v.getString("reference")) accent else ink) }
            return@with
        }
        title(v.getString("book") + " " + v.getInt("chapter"), "Done") { show(Page.READ) }
        fun fetchChapter() = load({ (Api.request("reading/verses/" + v.getString("verseId") + "/chapter") as JSONObject).getJSONArray("verses").objects() }) { rows ->
            for (verse in rows) label(verse.getInt("verse").toString() + "   " + verse.getString("text"), 18)
        }
        fetchChapter()
    }
}
