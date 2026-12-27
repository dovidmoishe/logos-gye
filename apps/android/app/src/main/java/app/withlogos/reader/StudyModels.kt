package app.withlogos.reader

import org.json.JSONArray
import org.json.JSONObject

// Plain models for the /api/reading study endpoints. Parsing stays here so it can be unit tested.

internal fun JSONObject.text(name: String): String? = if (!has(name) || isNull(name)) null else getString(name)

internal data class ChapterRef(val order: Int, val chapter: Int) {
    fun encode() = "$order:$chapter"
    companion object {
        fun parse(json: JSONObject?) = json?.let { ChapterRef(it.getInt("order"), it.getInt("chapter")) }
        fun decode(value: String?) = value?.split(":")?.takeIf { it.size == 2 }?.let { (o, c) ->
            val order = o.toIntOrNull(); val chapter = c.toIntOrNull()
            if (order != null && chapter != null) ChapterRef(order, chapter) else null
        }
    }
}

internal data class Book(val order: Int, val name: String, val abbreviation: String, val chapters: Int, val newTestament: Boolean) {
    companion object {
        fun parse(json: JSONObject) = Book(json.getInt("order"), json.getString("name"), json.optString("abbreviation"),
            json.getInt("chapters"), json.optString("testament") == "NEW")
        fun list(json: JSONObject) = json.getJSONArray("books").objects().map(::parse)
    }
}

internal data class Translation(val code: String, val name: String) {
    companion object {
        fun list(json: JSONObject) = json.getJSONArray("translations").objects().map { Translation(it.getString("code"), it.getString("name")) }
    }
}

internal data class Verse(val id: String, val book: String, val bookOrder: Int, val chapter: Int, val number: Int,
                          val text: String, val reference: String, val translation: String) {
    val plain get() = Scripture.plain(text)
    fun shareText() = "$plain\n$reference · $translation"
    companion object {
        fun parse(json: JSONObject) = Verse(json.getString("verseId"), json.getString("book"), json.getInt("bookOrder"),
            json.getInt("chapter"), json.getInt("verse"), json.getString("text"), json.getString("reference"),
            json.optJSONObject("translation")?.optString("code")?.takeIf { it.isNotBlank() } ?: "KJV")
        fun list(array: JSONArray) = array.objects().map(::parse)
    }
}

internal data class Chapter(val book: Book, val number: Int, val verses: List<Verse>, val previous: ChapterRef?, val next: ChapterRef?) {
    val title get() = "${book.name} $number"
    companion object {
        fun parse(json: JSONObject) = Chapter(Book.parse(json.getJSONObject("book")), json.getInt("chapter"),
            Verse.list(json.getJSONArray("verses")), ChapterRef.parse(json.optJSONObject("previous")), ChapterRef.parse(json.optJSONObject("next")))
    }
}

internal enum class Highlight(val api: String, val label: String, private val light: String, private val night: String) {
    YELLOW("yellow", "Yellow", "#FFF0A6", "#5A4F1E"),
    GREEN("green", "Green", "#D5EFC9", "#2D4A2B"),
    BLUE("blue", "Blue", "#CFE2F8", "#24405E"),
    PINK("pink", "Pink", "#F8D4E3", "#5A2B41"),
    PURPLE("purple", "Purple", "#E4D7F6", "#45335E");
    fun hex(dark: Boolean) = if (dark) night else light
    companion object { fun from(value: String?) = entries.firstOrNull { it.api == value } }
}

internal data class Annotation(val verseId: String, val color: Highlight?, val note: String?, val updatedAt: String?, val verse: Verse?) {
    val empty get() = color == null && note.isNullOrBlank()
    companion object {
        fun parse(json: JSONObject) = Annotation(json.getString("verseId"), Highlight.from(json.text("color")),
            json.text("note")?.takeIf { it.isNotBlank() }, json.text("updatedAt"), json.optJSONObject("verse")?.let(Verse::parse))
        fun list(json: JSONObject) = json.getJSONArray("annotations").objects().map(::parse)
        // Both values null deletes the annotation on the server.
        fun body(color: Highlight?, note: String?) = JSONObject().apply {
            put("color", color?.api ?: JSONObject.NULL)
            put("note", note?.trim()?.takeIf { it.isNotEmpty() } ?: JSONObject.NULL)
        }
        fun newestFirst(rows: List<Annotation>) = rows.sortedByDescending { it.updatedAt.orEmpty() }
    }
}

internal data class SearchResult(val reference: Target?, val verses: List<Verse>) {
    data class Target(val order: Int, val book: String, val chapter: Int, val verse: Int?)
    companion object {
        fun parse(json: JSONObject) = SearchResult(
            json.optJSONObject("reference")?.takeIf { json.optString("kind") == "reference" }?.let {
                Target(it.getInt("order"), it.getString("book"), it.getInt("chapter"), if (it.isNull("verse")) null else it.getInt("verse"))
            }, Verse.list(json.getJSONArray("verses")))
    }
}

internal data class PlanSummary(val id: String, val title: String, val description: String, val length: Int) {
    companion object {
        fun list(json: JSONObject) = json.getJSONArray("plans").objects().map {
            PlanSummary(it.getString("id"), it.getString("title"), it.optString("description"), it.getInt("length"))
        }
    }
}

internal data class PlanReading(val order: Int, val book: String, val chapter: Int) {
    val label get() = "$book $chapter"
}
internal data class PlanDay(val day: Int, val label: String, val readings: List<PlanReading>)
internal data class Plan(val id: String, val title: String, val description: String, val days: List<PlanDay>) {
    companion object {
        fun parse(json: JSONObject) = Plan(json.getString("id"), json.getString("title"), json.optString("description"),
            json.getJSONArray("days").objects().map { day ->
                PlanDay(day.getInt("day"), day.getString("label"), day.getJSONArray("readings").objects().map {
                    PlanReading(it.getInt("order"), it.getString("book"), it.getInt("chapter"))
                })
            })
    }
}

internal data class PlanProgress(val planId: String, val startedAt: String?, val completed: Set<Int>) {
    /** The first day not yet checked off, or null when every day is complete. */
    fun nextUnread(length: Int): Int? = (1..length).firstOrNull { it !in completed }
    fun done(length: Int) = completed.count { it in 1..length }
    fun summary(length: Int): String {
        val count = done(length)
        val next = nextUnread(length)
        return "$count of $length days" + if (next == null) " · Complete" else " · Next: Day $next"
    }
    companion object {
        fun parse(json: JSONObject): PlanProgress {
            val days = json.optJSONArray("completedDays") ?: JSONArray()
            return PlanProgress(json.getString("planId"), json.text("startedAt"), List(days.length()) { days.getInt(it) }.toSet())
        }
        fun list(json: JSONObject) = json.getJSONArray("progress").objects().map(::parse)
    }
}

internal object Scripture {
    data class Formatted(val text: String, val italics: List<IntRange>)
    /** KJV marks words supplied by the translators with [brackets]. Show them in italics instead. */
    fun format(raw: String): Formatted {
        val out = StringBuilder()
        val italics = mutableListOf<IntRange>()
        var start = -1
        for (c in raw) when {
            c == '[' && start < 0 -> start = out.length
            c == ']' && start >= 0 -> { if (out.length > start) italics.add(start until out.length); start = -1 }
            else -> out.append(c)
        }
        return Formatted(out.toString(), italics)
    }
    fun plain(raw: String) = format(raw).text
}
