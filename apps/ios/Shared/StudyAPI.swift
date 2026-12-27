import Foundation

// Shared by the iPhone and Mac apps. Platform clients supply `StudyAPI.Transport`,
// which owns the API origin, the bearer session and error handling.

struct ReadingVerse: Codable, Identifiable, Hashable {
    let verseId: UUID
    let book: String
    let bookOrder: Int?
    let chapter: Int
    let verse: Int
    let reference: String
    let text: String
    struct Translation: Codable, Hashable { let code: String; let name: String }
    let translation: Translation
    var id: UUID { verseId }
}

struct BibleTranslation: Decodable, Identifiable, Hashable {
    let code: String
    let name: String
    let language: String
    let license: String
    var id: String { code }
}

struct BibleBook: Decodable, Identifiable, Hashable {
    let order: Int
    let name: String
    let abbreviation: String
    let chapters: Int
    let testament: String
    var id: Int { order }
    var isOldTestament: Bool { testament == "OLD" }
}

struct ChapterRef: Codable, Hashable {
    let order: Int
    let chapter: Int
}

struct BibleChapter: Decodable {
    let book: BibleBook
    let chapter: Int
    let verses: [ReadingVerse]
    let previous: ChapterRef?
    let next: ChapterRef?
}

struct ScriptureSearch: Decodable {
    struct Reference: Decodable { let order: Int; let book: String; let chapter: Int; let verse: Int? }
    /// "reference" when the query parsed as a passage such as "John 3:16", otherwise "text".
    let kind: String
    let reference: Reference?
    let verses: [ReadingVerse]
}

struct DailyVerse: Decodable {
    let date: String
    let verse: ReadingVerse
}

enum HighlightColor: String, Codable, CaseIterable, Identifiable {
    case yellow, green, blue, pink, purple
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    /// sRGB components shared by both apps so a highlight looks the same everywhere.
    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .yellow: (0.98, 0.84, 0.29)
        case .green: (0.49, 0.83, 0.55)
        case .blue: (0.45, 0.70, 0.96)
        case .pink: (0.96, 0.56, 0.72)
        case .purple: (0.71, 0.58, 0.93)
        }
    }
}

struct VerseAnnotation: Decodable, Identifiable, Hashable {
    let verseId: UUID
    let color: HighlightColor?
    let note: String?
    let updatedAt: String?
    /// Present when listing annotations, absent in the reply to a save.
    let verse: ReadingVerse?
    var id: UUID { verseId }
}

struct ReadingPlanSummary: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    let length: Int
}

struct ReadingPlan: Decodable, Identifiable {
    struct Reading: Decodable, Hashable { let order: Int; let book: String; let chapter: Int }
    struct Day: Decodable, Identifiable, Hashable { let day: Int; let label: String; let readings: [Reading]; var id: Int { day } }
    let id: String
    let title: String
    let description: String
    let days: [Day]
}

struct ReadingPlanProgress: Decodable, Identifiable, Hashable {
    let planId: String
    let startedAt: String
    let completedDays: [Int]
    var id: String { planId }
}

struct StudyAPI {
    /// Performs `/api/<path>` and returns the body of a 2xx response. `personal` requests carry the session.
    typealias Transport = (_ path: String, _ method: String, _ body: [String: Any]?, _ personal: Bool) async throws -> Data

    let transport: Transport
    var translation = "KJV"

    private struct Translations: Decodable { let translations: [BibleTranslation] }
    private struct Books: Decodable { let books: [BibleBook] }
    private struct Annotations: Decodable { let annotations: [VerseAnnotation] }
    private struct Plans: Decodable { let plans: [ReadingPlanSummary] }
    private struct Progress: Decodable { let progress: [ReadingPlanProgress] }

    private func get<T: Decodable>(_ path: String, personal: Bool = false) async throws -> T {
        try JSONDecoder().decode(T.self, from: await transport("reading/" + path, "GET", nil, personal))
    }
    private func send<T: Decodable>(_ path: String, method: String, body: [String: Any]) async throws -> T {
        try JSONDecoder().decode(T.self, from: await transport("reading/" + path, method, body, true))
    }
    private var query: String { "translation=" + translation }
    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? value
    }

    func translations() async throws -> [BibleTranslation] { (try await get("translations") as Translations).translations }
    func books() async throws -> [BibleBook] { (try await get("books") as Books).books }
    func chapter(_ ref: ChapterRef) async throws -> BibleChapter {
        try await get("books/\(ref.order)/chapters/\(ref.chapter)?\(query)")
    }
    func search(_ text: String) async throws -> ScriptureSearch {
        try await get("search?q=\(Self.encode(text))&\(query)")
    }
    func verseOfTheDay(_ date: Date = .now) async throws -> DailyVerse {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
        return try await get("verse-of-the-day?date=\(day)&\(query)")
    }

    func annotations(in ref: ChapterRef? = nil) async throws -> [VerseAnnotation] {
        let path = ref.map { "annotations?book=\($0.order)&chapter=\($0.chapter)" } ?? "annotations"
        return (try await get(path, personal: true) as Annotations).annotations
    }
    /// Saving with neither a color nor a note removes the annotation.
    func annotate(_ verse: UUID, color: HighlightColor?, note: String?) async throws -> VerseAnnotation {
        try await send("annotations/" + verse.uuidString.lowercased(), method: "PUT",
                       body: ["color": color?.rawValue ?? NSNull(), "note": note ?? NSNull()])
    }

    func plans() async throws -> [ReadingPlanSummary] { (try await get("plans") as Plans).plans }
    func plan(_ id: String) async throws -> ReadingPlan { try await get("plans/" + id) }
    func planProgress() async throws -> [ReadingPlanProgress] { (try await get("plans/progress", personal: true) as Progress).progress }
    func startPlan(_ id: String) async throws -> ReadingPlanProgress { try await send("plans/\(id)/start", method: "POST", body: [:]) }
    func mark(plan id: String, day: Int, completed: Bool) async throws -> ReadingPlanProgress {
        try await send("plans/\(id)/days/\(day)", method: "PUT", body: ["completed": completed])
    }
    func leavePlan(_ id: String) async throws { _ = try await transport("reading/plans/" + id, "DELETE", nil, true) }
}
