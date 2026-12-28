import Foundation
import Observation
import SwiftUI

enum Phase: Equatable {
    case idle, loading, loaded
    case failed(String)

    var isLoading: Bool { self == .loading }
    var error: String? { if case .failed(let message) = self { message } else { nil } }
}

/// A verse's highlight and note, kept apart from `VerseAnnotation` so local edits don't depend on its initializer.
struct VerseMark: Hashable {
    var color: HighlightColor?
    var note: String?
    var updatedAt: String?
    var isEmpty: Bool { color == nil && (note?.isEmpty ?? true) }
}

/// Opens a study window, optionally on a chapter. The token keeps two windows on the same chapter distinct.
struct StudyWindowValue: Codable, Hashable {
    var chapter: ChapterRef?
    var verse: Int?
    var token = UUID()
}

enum Preference {
    static let textSize = "reader.textSize"
    static let translation = "reader.translation"
    static let appearance = "appearance"
    static let showMenuBarExtra = "menuBarExtra.visible"
    static let hotKeyEnabled = "quickLookup.hotKey"
    static let lastChapter = "reader.lastChapter"

    static let defaultTextSize = 19.0
    static let textSizes = 13.0...34.0

    static func register() {
        UserDefaults.standard.register(defaults: [
            textSize: defaultTextSize, translation: "KJV", appearance: "system",
            showMenuBarExtra: true, hotKeyEnabled: true,
        ])
    }

    static func adjustTextSize(by step: Double) {
        let defaults = UserDefaults.standard
        let current = defaults.double(forKey: textSize)
        defaults.set(min(max(current + step, textSizes.lowerBound), textSizes.upperBound), forKey: textSize)
    }
}

/// App-wide state shared by every window, the menu bar extra and the quick lookup panel.
@MainActor @Observable final class AppModel {
    static let shared = AppModel()

    let account = Account()
    let protection: Protection

    private(set) var books: [BibleBook] = []
    private(set) var booksPhase = Phase.idle
    private(set) var translations: [BibleTranslation] = []

    private(set) var dailyVerse: DailyVerse?
    private(set) var dailyPhase = Phase.idle

    private(set) var marks: [UUID: VerseMark] = [:]
    private(set) var markedVerses: [UUID: ReadingVerse] = [:]
    private(set) var annotationsPhase = Phase.idle

    private(set) var saved: [ReadingVerse] = []
    private(set) var savedPhase = Phase.idle

    private(set) var plans: [ReadingPlanSummary] = []
    private(set) var plansPhase = Phase.idle
    private(set) var planDetails: [String: ReadingPlan] = [:]
    private(set) var progress: [ReadingPlanProgress] = []
    private(set) var progressPhase = Phase.idle

    /// Set by the first SwiftUI scene so AppKit surfaces (the hotkey panel) can open windows.
    @ObservationIgnored var openWindow: OpenWindowAction?
    /// The study window that was key most recently; lookups from the menu bar and hotkey go there.
    @ObservationIgnored weak var activeWindow: StudyWindowModel?
    /// A search handed to the next study window that opens.
    var pendingSearch: String?
    var pendingPartners = false

    var showMenuBarExtra = UserDefaults.standard.object(forKey: Preference.showMenuBarExtra) as? Bool ?? true {
        didSet {
            if UserDefaults.standard.object(forKey: Preference.showMenuBarExtra) as? Bool != showMenuBarExtra {
                UserDefaults.standard.set(showMenuBarExtra, forKey: Preference.showMenuBarExtra)
            }
        }
    }

    var translation: String { UserDefaults.standard.string(forKey: Preference.translation) ?? "KJV" }

    var study: StudyAPI {
        var api = account.study
        api.translation = translation
        return api
    }

    private init() {
        protection = Protection(account: account)
        Preference.register()
        account.onChange = { [weak self] in self?.accountChanged() }
    }

    /// Bumped on every sign-in, sign-out or account switch so late replies cannot touch the new account's state.
    private var accountEpoch = 0

    private func accountChanged() {
        accountEpoch += 1
        marks = [:]
        markedVerses = [:]
        saved = []
        progress = []
        annotationsPhase = .idle
        savedPhase = .idle
        progressPhase = .idle
        Task { await protection.accountChanged() }
        if account.isSignedIn { Task { await loadPersonal() } }
    }

    func loadPersonal() async {
        async let a: Void = loadAllAnnotations()
        async let p: Void = loadProgress()
        async let s: Void = loadSaved()
        _ = await (a, p, s)
    }

    // MARK: Bible

    func loadBooks() async {
        // Shared state outlives the view that asked for it, so a view disappearing must not cancel the load.
        await Task { await self.fetchBooks() }.value
    }

    private func fetchBooks() async {
        guard books.isEmpty, !booksPhase.isLoading else { return }
        booksPhase = .loading
        do {
            async let books = study.books()
            async let translations = study.translations()
            (self.books, self.translations) = try await (books, translations)
            booksPhase = .loaded
            if !self.translations.isEmpty, !self.translations.contains(where: { $0.code == translation }) {
                UserDefaults.standard.set(self.translations[0].code, forKey: Preference.translation)
            }
        } catch { booksPhase = .failed(error.localizedDescription) }
    }

    func reloadBooks() async {
        books = []
        booksPhase = .idle
        await loadBooks()
    }

    func book(_ order: Int) -> BibleBook? { books.first { $0.order == order } }

    /// Saved verses from the library endpoint carry no book order, so fall back to the book name.
    func chapterRef(for verse: ReadingVerse) -> ChapterRef? {
        if let order = verse.bookOrder ?? books.first(where: { $0.name == verse.book })?.order {
            return ChapterRef(order: order, chapter: verse.chapter)
        }
        return nil
    }

    func chapterTitle(_ ref: ChapterRef) -> String {
        guard let book = book(ref.order) else { return "Chapter \(ref.chapter)" }
        return book.order == 19 ? "Psalm \(ref.chapter)" : "\(book.name) \(ref.chapter)"
    }

    func loadDailyVerse(force: Bool = false) async {
        // Shared state outlives the view that asked for it, so a view disappearing must not cancel the load.
        await Task { await self.fetchDailyVerse(force: force) }.value
    }

    private func fetchDailyVerse(force: Bool = false) async {
        let today = Self.dayString(.now)
        if !force, dailyVerse?.date == today, dailyVerse?.verse.translation.code == translation { return }
        guard !dailyPhase.isLoading else { return }
        dailyPhase = .loading
        do {
            dailyVerse = try await study.verseOfTheDay()
            dailyPhase = .loaded
        } catch { dailyPhase = .failed(error.localizedDescription) }
    }

    static func dayString(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
    }

    func rememberChapter(_ ref: ChapterRef) {
        UserDefaults.standard.set(try? JSONEncoder().encode(ref), forKey: Preference.lastChapter)
    }

    var lastChapter: ChapterRef? {
        UserDefaults.standard.data(forKey: Preference.lastChapter).flatMap { try? JSONDecoder().decode(ChapterRef.self, from: $0) }
    }

    // MARK: Highlights and notes

    func mark(for verse: UUID) -> VerseMark? { marks[verse] }

    func loadAnnotations(in ref: ChapterRef) async {
        guard account.isSignedIn else { return }
        let epoch = accountEpoch
        guard let rows = try? await study.annotations(in: ref), epoch == accountEpoch else { return }
        merge(rows)
    }

    func loadAllAnnotations() async {
        // Shared state outlives the view that asked for it, so a view disappearing must not cancel the load.
        await Task { await self.fetchAllAnnotations() }.value
    }

    private func fetchAllAnnotations() async {
        guard account.isSignedIn else { return }
        let epoch = accountEpoch
        annotationsPhase = .loading
        do {
            let rows = try await study.annotations()
            guard epoch == accountEpoch else { return }
            marks = [:]
            merge(rows)
            annotationsPhase = .loaded
        } catch where epoch == accountEpoch { annotationsPhase = .failed(error.localizedDescription) } catch {}
    }

    private func merge(_ rows: [VerseAnnotation]) {
        for row in rows {
            marks[row.verseId] = VerseMark(color: row.color, note: row.note, updatedAt: row.updatedAt)
            if let verse = row.verse { markedVerses[row.verseId] = verse }
        }
    }

    /// Annotated verses, most recently changed first.
    var annotatedVerses: [(verse: ReadingVerse, mark: VerseMark)] {
        marks.compactMap { id, mark in markedVerses[id].map { ($0, mark) } }
            .sorted { ($0.mark.updatedAt ?? "") > ($1.mark.updatedAt ?? "") }
    }

    /// Saves a highlight and note together. Clearing both removes the annotation.
    func annotate(_ verse: ReadingVerse, color: HighlightColor?, note: String?) async throws {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = trimmed?.isEmpty == false ? trimmed : nil
        let previous = marks[verse.id]
        let epoch = accountEpoch
        markedVerses[verse.id] = verse
        marks[verse.id] = color == nil && note == nil ? nil : VerseMark(color: color, note: note, updatedAt: previous?.updatedAt)
        do {
            let saved = try await study.annotate(verse.id, color: color, note: note)
            guard epoch == accountEpoch else { return }
            if saved.color == nil && saved.note == nil { marks[verse.id] = nil }
            else { marks[verse.id] = VerseMark(color: saved.color, note: saved.note, updatedAt: saved.updatedAt ?? ISO8601DateFormatter().string(from: .now)) }
        } catch {
            if epoch == accountEpoch { marks[verse.id] = previous }
            throw error
        }
    }

    func highlight(_ verses: [ReadingVerse], color: HighlightColor?) async throws {
        for verse in verses { try await annotate(verse, color: color, note: marks[verse.id]?.note) }
    }

    // MARK: Saved verses

    func isSaved(_ verse: UUID) -> Bool { saved.contains { $0.id == verse } }

    func loadSaved() async {
        // Shared state outlives the view that asked for it, so a view disappearing must not cancel the load.
        await Task { await self.fetchSaved() }.value
    }

    private func fetchSaved() async {
        guard account.isSignedIn else { return }
        struct Library: Decodable { let saved: [ReadingVerse] }
        let epoch = accountEpoch
        savedPhase = .loading
        do {
            let data = try await account.perform("reading/library", method: "GET", body: nil, personal: true)
            let rows = try JSONDecoder().decode(Library.self, from: data).saved
            guard epoch == accountEpoch else { return }
            saved = rows
            savedPhase = .loaded
        } catch where epoch == accountEpoch { savedPhase = .failed(error.localizedDescription) } catch {}
    }

    func setSaved(_ verse: ReadingVerse, _ value: Bool) async throws {
        struct Receipt: Decodable { let accepted: Int }
        let before = saved
        let epoch = accountEpoch
        if value { if !isSaved(verse.id) { saved.insert(verse, at: 0) } } else { saved.removeAll { $0.id == verse.id } }
        do {
            let data = try await account.perform("reading/interactions", method: "POST", body: [
                "eventType": value ? "VERSE_SAVE" : "VERSE_UNSAVE", "verseId": verse.id.uuidString.lowercased(),
                "requestId": UUID().uuidString.lowercased(), "durationMs": 0,
            ], personal: true)
            guard try JSONDecoder().decode(Receipt.self, from: data).accepted > 0 else {
                throw APIError(message: "Logos couldn’t record this change.")
            }
        } catch {
            if epoch == accountEpoch { saved = before }
            throw error
        }
    }

    // MARK: Reading plans

    func loadPlans() async {
        // Shared state outlives the view that asked for it, so a view disappearing must not cancel the load.
        await Task { await self.fetchPlans() }.value
    }

    private func fetchPlans() async {
        guard plans.isEmpty, !plansPhase.isLoading else { return }
        plansPhase = .loading
        do {
            plans = try await study.plans()
            plansPhase = .loaded
        } catch { plansPhase = .failed(error.localizedDescription) }
    }

    func reloadPlans() async {
        plans = []
        plansPhase = .idle
        await loadPlans()
        await loadProgress()
    }

    func loadPlan(_ id: String) async throws -> ReadingPlan {
        if let plan = planDetails[id] { return plan }
        let plan = try await study.plan(id)
        planDetails[id] = plan
        return plan
    }

    func loadProgress() async {
        // Shared state outlives the view that asked for it, so a view disappearing must not cancel the load.
        await Task { await self.fetchProgress() }.value
    }

    private func fetchProgress() async {
        guard account.isSignedIn else { return }
        let epoch = accountEpoch
        progressPhase = .loading
        do {
            let rows = try await study.planProgress()
            guard epoch == accountEpoch else { return }
            progress = rows
            progressPhase = .loaded
            for row in rows where planDetails[row.planId] == nil { _ = try? await loadPlan(row.planId) }
        } catch where epoch == accountEpoch { progressPhase = .failed(error.localizedDescription) } catch {}
    }

    func progress(for plan: String) -> ReadingPlanProgress? { progress.first { $0.planId == plan } }

    private func store(_ row: ReadingPlanProgress) {
        if let index = progress.firstIndex(where: { $0.planId == row.planId }) { progress[index] = row }
        else { progress.insert(row, at: 0) }
    }

    func startPlan(_ id: String) async throws {
        _ = try await loadPlan(id)
        let epoch = accountEpoch
        let row = try await study.startPlan(id)
        if epoch == accountEpoch { store(row) }
    }

    func setDay(_ day: Int, of plan: String, completed: Bool) async throws {
        let epoch = accountEpoch
        let row = try await study.mark(plan: plan, day: day, completed: completed)
        if epoch == accountEpoch { store(row) }
    }

    func leavePlan(_ id: String) async throws {
        let epoch = accountEpoch
        try await study.leavePlan(id)
        if epoch == accountEpoch { progress.removeAll { $0.planId == id } }
    }

    /// Today's reading for each plan in progress: the first day not yet completed.
    var todaysReadings: [(plan: ReadingPlan, day: ReadingPlan.Day, progress: ReadingPlanProgress)] {
        progress.compactMap { row in
            guard let plan = planDetails[row.planId], let day = ScriptureText.nextDay(of: plan, progress: row) else { return nil }
            return (plan, day, row)
        }
    }
}
