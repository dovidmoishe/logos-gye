package app.withlogos.reader

import android.content.Context
import android.os.Bundle
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class StudyModelsTest {
    private val verse = """{"verseId":"e83f95dc-e702-4032-a270-256f9761ac34","book":"John","bookOrder":43,"chapter":3,"verse":16,
        "text":"For God so loved the world, that he gave his only begotten Son","reference":"John 3:16",
        "translation":{"code":"KJV","name":"Authorized King James Version"}}"""

    @Test fun chapterDecodesVersesAndNeighbours() {
        val chapter = Chapter.parse(JSONObject("""{"book":{"order":43,"name":"John","abbreviation":"John","chapters":21,"testament":"NEW"},
            "chapter":3,"verses":[$verse],"previous":{"order":43,"chapter":2},"next":{"order":43,"chapter":4}}"""))
        assertEquals("John 3", chapter.title)
        assertTrue(chapter.book.newTestament)
        assertEquals(ChapterRef(43, 2), chapter.previous)
        assertEquals(ChapterRef(43, 4), chapter.next)
        val first = chapter.verses.single()
        assertEquals(16, first.number)
        assertEquals("KJV", first.translation)
        assertEquals("For God so loved the world, that he gave his only begotten Son\nJohn 3:16 · KJV", first.shareText())
    }

    @Test fun firstChapterOfTheBibleHasNoPrevious() {
        val chapter = Chapter.parse(JSONObject("""{"book":{"order":1,"name":"Genesis","abbreviation":"Gen","chapters":50,"testament":"OLD"},
            "chapter":1,"verses":[],"previous":null,"next":{"order":1,"chapter":2}}"""))
        assertNull(chapter.previous)
        assertFalse(chapter.book.newTestament)
    }

    @Test fun annotationsDecodeColorNoteAndVerse() {
        val list = Annotation.list(JSONObject("""{"annotations":[
            {"color":"yellow","note":"God so loved","updatedAt":"2026-12-26T17:13:58.699Z","verse":$verse,"verseId":"e83f95dc-e702-4032-a270-256f9761ac34"},
            {"color":null,"note":"Later note","updatedAt":"2026-12-27T08:00:00.000Z","verse":$verse,"verseId":"b"},
            {"color":"orange","note":null,"updatedAt":"2026-12-20T08:00:00.000Z","verse":$verse,"verseId":"c"}]}"""))
        assertEquals(Highlight.YELLOW, list[0].color)
        assertEquals("God so loved", list[0].note)
        assertEquals("John 3:16", list[0].verse?.reference)
        assertNull(list[1].color)
        // Unknown colors from a newer server are ignored rather than crashing.
        assertNull(list[2].color)
        assertTrue(list[2].empty)
        assertEquals(listOf("b", "e83f95dc-e702-4032-a270-256f9761ac34", "c"), Annotation.newestFirst(list).map { it.verseId })
    }

    @Test fun deletedAnnotationResponseIsEmpty() {
        val saved = Annotation.parse(JSONObject("""{"verseId":"a","color":null,"note":null,"updatedAt":null}"""))
        assertTrue(saved.empty)
        assertNull(saved.updatedAt)
    }

    @Test fun annotationBodySendsExplicitNulls() {
        val body = Annotation.body(null, "   ")
        assertTrue(body.isNull("color"))
        assertTrue(body.isNull("note"))
        val colored = Annotation.body(Highlight.PURPLE, " Grace ")
        assertEquals("purple", colored.getString("color"))
        assertEquals("Grace", colored.getString("note"))
    }

    @Test fun searchDistinguishesReferencesFromWords() {
        val reference = SearchResult.parse(JSONObject("""{"kind":"reference","reference":{"order":19,"book":"Psalms","chapter":23,"verse":null},"verses":[$verse]}"""))
        assertEquals(SearchResult.Target(19, "Psalms", 23, null), reference.reference)
        val text = SearchResult.parse(JSONObject("""{"kind":"text","reference":null,"verses":[$verse]}"""))
        assertNull(text.reference)
        assertEquals(1, text.verses.size)
    }

    @Test fun nextUnreadDaySkipsCompletedDays() {
        val progress = PlanProgress.parse(JSONObject("""{"planId":"john-21","startedAt":"2026-12-26T17:13:58.721Z","completedDays":[1,2,4]}"""))
        assertEquals(3, progress.nextUnread(21))
        assertEquals(3, progress.done(21))
        assertEquals("3 of 21 days · Next: Day 3", progress.summary(21))
        assertEquals(1, PlanProgress("x", null, emptySet()).nextUnread(5))
        val finished = PlanProgress("x", null, setOf(1, 2, 3))
        assertNull(finished.nextUnread(3))
        assertEquals("3 of 3 days · Complete", finished.summary(3))
    }

    @Test fun planDecodesDaysAndReadings() {
        val plan = Plan.parse(JSONObject("""{"id":"psalms-30","title":"Psalms in 30 days","description":"Pray.","days":[
            {"day":1,"label":"Psalms 1–2","readings":[{"order":19,"book":"Psalms","chapter":1},{"order":19,"book":"Psalms","chapter":2}]}]}"""))
        assertEquals(1, plan.days.single().day)
        assertEquals(listOf("Psalms 1", "Psalms 2"), plan.days.single().readings.map { it.label })
    }

    @Test fun translatorAdditionsBecomeItalicRanges() {
        val formatted = Scripture.format("The LORD [is] my shepherd; [] I shall not want.")
        assertEquals("The LORD is my shepherd;  I shall not want.", formatted.text)
        assertEquals(listOf(9..10), formatted.italics)
    }

    @Test fun chapterRefRoundTripsAndRejectsGarbage() {
        assertEquals(ChapterRef(19, 23), ChapterRef.decode(ChapterRef(19, 23).encode()))
        assertNull(ChapterRef.decode("19"))
        assertNull(ChapterRef.decode("a:b"))
        assertNull(ChapterRef.decode(null))
    }

    @Test fun studyPagesSurviveRecreationAndBackReturnsToTheirSource() {
        val context = RuntimeEnvironment.getApplication()
        context.getSharedPreferences("logos", Context.MODE_PRIVATE).edit().putBoolean("introduced", true).putBoolean("offline", true).commit()
        val controller = Robolectric.buildActivity(ReaderActivity::class.java).setup()
        val app = controller.get()
        app.study.openSearch(Page.READ)
        assertEquals(Page.SEARCH, app.page)
        val state = Bundle()
        controller.saveInstanceState(state)
        controller.pause().stop().destroy()
        val restored = Robolectric.buildActivity(ReaderActivity::class.java).setup(state)
        assertEquals(Page.SEARCH, restored.get().page)
        restored.get().onBackPressed()
        assertEquals(Page.READ, restored.get().page)
        restored.pause().stop().destroy()
    }
}
