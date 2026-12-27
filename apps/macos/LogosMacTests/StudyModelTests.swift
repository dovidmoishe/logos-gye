import XCTest

/// Decodes API fixtures through the models shared with the iPhone app and checks the Mac's text formatting.
final class StudyModelTests: XCTestCase {
    private let verseJSON = """
    {"verseId":"67699afe-6fc9-475a-b872-d09cd8438263","book":"Genesis","bookOrder":1,"chapter":1,"verse":2,
     "text":"And the earth was without form, and void; and darkness [was] upon the face of the deep.",
     "reference":"Genesis 1:2","translation":{"code":"KJV","name":"Authorized King James Version"}}
    """

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testChapterDecodesWithNeighbours() throws {
        let chapter = try decode(BibleChapter.self, """
        {"book":{"order":1,"name":"Genesis","abbreviation":"Gen","chapters":50,"testament":"OLD"},"chapter":1,
         "verses":[\(verseJSON)],"previous":null,"next":{"order":1,"chapter":2}}
        """)
        XCTAssertEqual(chapter.book.name, "Genesis")
        XCTAssertTrue(chapter.book.isOldTestament)
        XCTAssertNil(chapter.previous)
        XCTAssertEqual(chapter.next, ChapterRef(order: 1, chapter: 2))
        XCTAssertEqual(chapter.verses.first?.translation.code, "KJV")
    }

    func testLibraryVersesWithoutBookOrderDecode() throws {
        // GET /api/reading/library omits bookOrder.
        let verse = try decode(ReadingVerse.self, """
        {"verseId":"e83f95dc-e702-4032-a270-256f9761ac34","book":"John","chapter":3,"verse":16,"text":"For God so loved the world",
         "reference":"John 3:16","translation":{"code":"KJV","name":"Authorized King James Version"}}
        """)
        XCTAssertNil(verse.bookOrder)
    }

    func testSearchKinds() throws {
        let reference = try decode(ScriptureSearch.self, """
        {"kind":"reference","reference":{"order":43,"book":"John","chapter":3,"verse":16},"verses":[\(verseJSON)]}
        """)
        XCTAssertEqual(reference.reference?.order, 43)
        let text = try decode(ScriptureSearch.self, #"{"kind":"text","reference":null,"verses":[]}"#)
        XCTAssertNil(text.reference)
        XCTAssertEqual(text.kind, "text")
    }

    func testAnnotationsAndPlans() throws {
        let saved = try decode(VerseAnnotation.self, #"{"verseId":"67699afe-6fc9-475a-b872-d09cd8438263","color":"purple","note":null,"updatedAt":"2026-12-26T09:00:00.000Z"}"#)
        XCTAssertEqual(saved.color, .purple)
        XCTAssertNil(saved.verse)
        let cleared = try decode(VerseAnnotation.self, #"{"verseId":"67699afe-6fc9-475a-b872-d09cd8438263","color":null,"note":null,"updatedAt":null}"#)
        XCTAssertNil(cleared.color)

        let plan = try decode(ReadingPlan.self, """
        {"id":"john-21","title":"The Gospel of John","description":"One chapter a day.","days":[
          {"day":1,"label":"John 1","readings":[{"order":43,"book":"John","chapter":1}]},
          {"day":2,"label":"John 2","readings":[{"order":43,"book":"John","chapter":2}]},
          {"day":3,"label":"John 3","readings":[{"order":43,"book":"John","chapter":3}]}]}
        """)
        let progress = try decode(ReadingPlanProgress.self, #"{"planId":"john-21","startedAt":"2026-12-01T00:00:00.000Z","completedDays":[1,3]}"#)
        XCTAssertEqual(ScriptureText.nextDay(of: plan, progress: progress)?.day, 2)
        let finished = try decode(ReadingPlanProgress.self, #"{"planId":"john-21","startedAt":"2026-12-01T00:00:00.000Z","completedDays":[1,2,3]}"#)
        XCTAssertNil(ScriptureText.nextDay(of: plan, progress: finished))
    }

    func testSuppliedWordsBecomeItalicWithoutBrackets() throws {
        let verse = try decode(ReadingVerse.self, verseJSON)
        let attributed = ScriptureText.attributed(verse.text)
        XCTAssertFalse(String(attributed.characters).contains("["))
        let italic = attributed.runs.filter { $0.inlinePresentationIntent == .emphasized }.map { String(attributed[$0.range].characters) }
        XCTAssertEqual(italic, ["was"])
        XCTAssertEqual(ScriptureText.plain(verse.text), "And the earth was without form, and void; and darkness was upon the face of the deep.")
    }

    func testCitationAndReferenceRanges() throws {
        let base = try decode(ReadingVerse.self, verseJSON)
        func verse(_ number: Int) throws -> ReadingVerse {
            try decode(ReadingVerse.self, verseJSON
                .replacingOccurrences(of: "\"verse\":2", with: "\"verse\":\(number)")
                .replacingOccurrences(of: "67699afe-6fc9-475a-b872-d09cd8438263", with: UUID().uuidString))
        }
        XCTAssertEqual(ScriptureText.reference(for: [base]), "Genesis 1:2")
        XCTAssertEqual(ScriptureText.reference(for: [try verse(4), try verse(3), base]), "Genesis 1:2–4")
        XCTAssertEqual(ScriptureText.reference(for: [base, try verse(5)]), "Genesis 1:2, 5")
        XCTAssertTrue(ScriptureText.citation(for: [base]).hasSuffix("Genesis 1:2 (KJV)"))
    }

    func testSearchTermsAreEmphasized() {
        let text = ScriptureText.emphasizing("still waters", in: "he leadeth me beside the still Waters.")
        let strong = text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(text[$0.range].characters) }
        XCTAssertEqual(strong, ["still", "Waters"])
    }

    func testTransportReceivesStudyPaths() async throws {
        var seen: [(String, String, Bool)] = []
        let api = StudyAPI { path, method, _, personal in
            seen.append((path, method, personal))
            return Data(#"{"books":[]}"#.utf8)
        }
        _ = try await api.books()
        XCTAssertEqual(seen.first?.0, "reading/books")
        XCTAssertEqual(seen.first?.1, "GET")
        XCTAssertEqual(seen.first?.2, false)
    }
}
