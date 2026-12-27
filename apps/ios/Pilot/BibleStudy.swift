import SwiftUI

/// Screens pushed onto the Read tab's navigation stack.
enum StudyRoute: Hashable {
    case library
    case book(BibleBook)
    case chapter(ChapterRef, verse: Int?)
    case annotations
    case plans
    case plan(id: String, title: String)
}

extension View {
    func studyDestinations() -> some View {
        navigationDestination(for: StudyRoute.self) { route in
            switch route {
            case .library: BibleLibrary()
            case .book(let book): ChapterGrid(book: book)
            case let .chapter(ref, verse): BibleChapterReader(start: ref, verse: verse)
            case .annotations: AnnotationList()
            case .plans: PlanList()
            case let .plan(id, title): PlanDetail(id: id, title: title)
            }
        }
    }
}

@MainActor final class BibleStore: ObservableObject {
    @Published private(set) var books: [BibleBook] = []
    @Published private(set) var translations: [BibleTranslation] = []
    @Published var translation: String { didSet { UserDefaults.standard.set(translation, forKey: "study.translation") } }
    @Published var textScale: Double { didSet { UserDefaults.standard.set(textScale, forKey: "study.textScale") } }
    @Published private(set) var lastChapter: ChapterRef?
    static let textScales = 0.8...1.8

    init() {
        let defaults = UserDefaults.standard
        translation = defaults.string(forKey: "study.translation") ?? "KJV"
        let scale = defaults.double(forKey: "study.textScale")
        textScale = Self.textScales.contains(scale) ? scale : 1
        lastChapter = defaults.data(forKey: "study.lastChapter").flatMap { try? JSONDecoder().decode(ChapterRef.self, from: $0) }
    }

    func api(_ account: ReaderAccount) -> StudyAPI {
        var api = account.study
        api.translation = translation
        return api
    }

    func loadCatalog(_ account: ReaderAccount) async throws {
        let api = api(account)
        if books.isEmpty { books = try await api.books() }
        if translations.isEmpty, let list = try? await api.translations() {
            translations = list
            if let first = list.first, !list.contains(where: { $0.code == translation }) { translation = first.code }
        }
    }

    func book(_ order: Int) -> BibleBook? { books.first { $0.order == order } }
    func name(_ ref: ChapterRef) -> String { (book(ref.order)?.name ?? "Chapter") + " \(ref.chapter)" }

    func remember(_ ref: ChapterRef) {
        lastChapter = ref
        UserDefaults.standard.set(try? JSONEncoder().encode(ref), forKey: "study.lastChapter")
    }
}

extension HighlightColor {
    var color: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue) }
}

enum ScriptureText {
    /// KJV marks words supplied by the translators with brackets; show them in italics instead.
    static func styled(_ text: String) -> AttributedString {
        var result = AttributedString()
        var buffer = ""
        var supplied = false
        func flush() {
            guard !buffer.isEmpty else { return }
            var part = AttributedString(buffer)
            if supplied { part.inlinePresentationIntent = .emphasized }
            result += part
            buffer = ""
        }
        for character in text {
            if character == "[" || character == "]" {
                flush()
                supplied = character == "["
            } else { buffer.append(character) }
        }
        flush()
        return result
    }

    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
    }

    static func quotation(_ verse: ReadingVerse) -> String {
        plain(verse.text) + " — " + verse.reference + " (" + verse.translation.code + ")"
    }
}

func studyMessage(_ error: Error) -> String {
    if error is DecodingError { return "Logos sent an unexpected reply. Please try again." }
    return error.localizedDescription
}

struct StudyUnavailable: View {
    let title: String
    let message: String
    let retry: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "wifi.exclamationmark")
        } description: { Text(message) } actions: {
            Button("Retry", action: retry).buttonStyle(.bordered)
        }
    }
}

/// Shown to guests in place of personal study tools.
struct StudySignInPrompt: View {
    let title: String
    let message: String
    @State private var signingIn = false
    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "person.crop.circle")
        } description: { Text(message) } actions: {
            Button("Sign in") { signingIn = true }.buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $signingIn) { NavigationStack { ReaderSignIn { signingIn = false } } }
    }
}

// MARK: - Library and search

struct BibleLibrary: View {
    @EnvironmentObject private var account: ReaderAccount
    @EnvironmentObject private var bible: BibleStore
    @State private var query = ""
    @State private var results: ScriptureSearch?
    @State private var resultsFor = ""
    @State private var searchError: String?
    @State private var catalogError: String?
    @State private var attempt = 0
    @State private var jump: Jump?
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private struct Jump: Hashable { let ref: ChapterRef; let verse: Int? }

    var body: some View {
        List {
            if trimmed.isEmpty { library } else { searchResults }
        }
        .scrollContentBackground(.hidden).background(PilotTheme.canvas)
        .screenTitle("Bible")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Reference or words")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { Task { await search(trimmed, jump: true) } }
        .task(id: trimmed) {
            guard trimmed.count >= 2 else { results = nil; searchError = nil; return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            await search(trimmed, jump: false)
        }
        .task(id: attempt) {
            catalogError = nil
            do { try await bible.loadCatalog(account) }
            catch { if !Task.isCancelled { catalogError = studyMessage(error) } }
        }
        .navigationDestination(item: $jump) { BibleChapterReader(start: $0.ref, verse: $0.verse) }
    }

    @ViewBuilder private var library: some View {
        if let last = bible.lastChapter {
            Section {
                NavigationLink(value: StudyRoute.chapter(last, verse: nil)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Continue reading").font(.headline)
                        Text(bible.name(last)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }.listRowBackground(PilotTheme.card)
            }
        }
        Section {
            NavigationLink(value: StudyRoute.annotations) { Label("Highlights & Notes", systemImage: "highlighter") }
            NavigationLink(value: StudyRoute.plans) { Label("Reading plans", systemImage: "calendar") }
        }.listRowBackground(PilotTheme.card)
        if bible.books.isEmpty {
            Section {
                if let catalogError {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(catalogError)
                        Button("Retry") { attempt += 1 }
                    }
                } else {
                    HStack { Spacer(); ProgressView("Loading books…"); Spacer() }
                }
            }.listRowBackground(PilotTheme.card)
        } else {
            testament("Old Testament", bible.books.filter(\.isOldTestament))
            testament("New Testament", bible.books.filter { !$0.isOldTestament })
        }
    }

    private func testament(_ title: String, _ books: [BibleBook]) -> some View {
        Section(title) {
            ForEach(books) { book in
                NavigationLink(value: StudyRoute.book(book)) {
                    HStack {
                        Text(book.name)
                        Spacer()
                        Text("\(book.chapters)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel(book.name)
                .accessibilityValue(book.chapters == 1 ? "1 chapter" : "\(book.chapters) chapters")
            }
        }.listRowBackground(PilotTheme.card)
    }

    @ViewBuilder private var searchResults: some View {
        if trimmed.count < 2 {
            Text("Type a reference like John 3:16 or Ps 23, or words to find.").foregroundStyle(.secondary)
                .listRowBackground(PilotTheme.card)
        } else if let searchError, resultsFor != trimmed {
            Section {
                Text(searchError)
                Button("Try again") { Task { await search(trimmed, jump: false) } }
            }.listRowBackground(PilotTheme.card)
        } else if let results, resultsFor == trimmed {
            if let reference = results.reference {
                let ref = ChapterRef(order: reference.order, chapter: reference.chapter)
                Section {
                    NavigationLink(value: StudyRoute.chapter(ref, verse: reference.verse)) {
                        Label("Open \(reference.book) \(reference.chapter)", systemImage: "book")
                    }
                }.listRowBackground(PilotTheme.card)
            }
            if results.verses.isEmpty {
                ContentUnavailableView.search(text: trimmed).listRowBackground(Color.clear)
            } else {
                Section(results.kind == "reference" ? "Passage" : results.verses.count == 50 ? "Top 50 matches" : results.verses.count == 1 ? "1 verse" : "\(results.verses.count) verses") {
                    ForEach(results.verses) { verse in
                        NavigationLink(value: StudyRoute.chapter(chapterRef(verse), verse: verse.verse)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verse.reference).font(.headline)
                                Text(ScriptureText.styled(verse.text)).font(.system(.subheadline, design: .serif)).lineLimit(3)
                            }
                        }
                    }
                }.listRowBackground(PilotTheme.card)
            }
        } else {
            HStack { Spacer(); ProgressView("Searching…"); Spacer() }.listRowBackground(PilotTheme.card)
        }
    }

    private func chapterRef(_ verse: ReadingVerse) -> ChapterRef {
        ChapterRef(order: verse.bookOrder ?? bible.books.first { $0.name == verse.book }?.order ?? 1, chapter: verse.chapter)
    }

    private func search(_ text: String, jump shouldJump: Bool) async {
        guard text.count >= 2 else { return }
        let found: ScriptureSearch
        if let results, resultsFor == text { found = results }
        else {
            do {
                found = try await bible.api(account).search(text)
            } catch {
                guard !Task.isCancelled, text == trimmed else { return }
                searchError = studyMessage(error)
                return
            }
            guard text == trimmed else { return }
            results = found
            resultsFor = text
            searchError = nil
        }
        if shouldJump, let reference = found.reference, !found.verses.isEmpty {
            jump = Jump(ref: ChapterRef(order: reference.order, chapter: reference.chapter), verse: reference.verse)
        }
    }
}

struct ChapterGrid: View {
    let book: BibleBook
    @EnvironmentObject private var bible: BibleStore
    @ScaledMetric(relativeTo: .headline) private var cell: CGFloat = 58

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: cell), spacing: 10)], spacing: 10) {
                ForEach(1...max(1, book.chapters), id: \.self) { number in
                    let last = bible.lastChapter == ChapterRef(order: book.order, chapter: number)
                    NavigationLink(value: StudyRoute.chapter(ChapterRef(order: book.order, chapter: number), verse: nil)) {
                        Text("\(number)").font(.headline.monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: cell * 0.9)
                            .foregroundStyle(last ? PilotTheme.canvas : .primary)
                            .background(last ? PilotTheme.lilac : PilotTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PilotTheme.lilac.opacity(0.14)) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chapter \(number)")
                    .accessibilityHint(last ? "Last read" : "")
                }
            }.padding(20).frame(maxWidth: 560)
        }
        .frame(maxWidth: .infinity).background(PilotTheme.canvas)
        .screenTitle(book.name)
    }
}

// MARK: - Chapter reader

struct BibleChapterReader: View {
    @EnvironmentObject private var account: ReaderAccount
    @EnvironmentObject private var bible: BibleStore
    @Environment(\.colorScheme) private var scheme
    @State private var ref: ChapterRef
    @State private var target: Int?
    @State private var chapter: BibleChapter?
    @State private var annotations: [UUID: VerseAnnotation] = [:]
    @State private var annotationIssue: String?
    @State private var error: String?
    @State private var attempt = 0
    @State private var selected: ReadingVerse?
    @ScaledMetric(relativeTo: .body) private var baseSize: CGFloat = 20

    init(start: ChapterRef, verse: Int?) {
        _ref = State(initialValue: start)
        _target = State(initialValue: verse)
    }

    private var loaded: BibleChapter? {
        chapter.flatMap { $0.book.order == ref.order && $0.chapter == ref.chapter ? $0 : nil }
    }
    private var size: CGFloat { baseSize * bible.textScale }
    private var title: String { (bible.book(ref.order)?.name ?? chapter?.book.name ?? "Bible") + " \(ref.chapter)" }

    var body: some View {
        Group {
            if let loaded { reader(loaded) }
            else if let error {
                StudyUnavailable(title: "Chapter unavailable", message: error) { attempt += 1 }
            } else { ProgressView("Loading chapter…") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PilotTheme.canvas)
        .screenTitle(title)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { options } }
        .safeAreaInset(edge: .bottom) { if let loaded { pager(loaded) } }
        .task(id: "\(ref.order).\(ref.chapter).\(bible.translation).\(account.owner).\(attempt)") { await load() }
        .sheet(item: $selected) { verse in
            VerseStudySheet(verse: verse, annotation: annotations[verse.id]) { verseId, updated in
                annotations[verseId] = updated
            }
        }
    }

    private func reader(_ chapter: BibleChapter) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    Text(chapter.verses.first?.translation.name ?? "").font(.subheadline).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.bottom, 8)
                    if let annotationIssue {
                        Label(annotationIssue, systemImage: "exclamationmark.circle").font(.footnote)
                            .padding(.horizontal, 10).padding(.bottom, 8)
                    }
                    ForEach(chapter.verses) { verse in row(verse).id(verse.verse) }
                }
                .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: 640)
            }
            .frame(maxWidth: .infinity)
            .onAppear {
                guard let target else { return }
                Task { @MainActor in proxy.scrollTo(target, anchor: .center) }
            }
        }
        .id("\(ref.order).\(ref.chapter)")
    }

    private func row(_ verse: ReadingVerse) -> some View {
        let annotation = annotations[verse.id]
        let note = annotation?.note.flatMap { $0.isEmpty ? nil : $0 }
        let fill: Color = annotation?.color.map { $0.color.opacity(scheme == .dark ? 0.34 : 0.42) }
            ?? (verse.verse == target ? PilotTheme.lilac.opacity(0.1) : .clear)
        var spoken = "Verse \(verse.verse). " + ScriptureText.plain(verse.text)
        if let color = annotation?.color { spoken += ". Highlighted " + color.label.lowercased() }
        if note != nil { spoken += ". Has a note" }
        return Button { selected = verse } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(verse.verse)")
                    .font(.system(size: size * 0.62, weight: .semibold).monospacedDigit())
                    .foregroundStyle(PilotTheme.lilac)
                    .frame(minWidth: size * 1.1, alignment: .trailing)
                Text(ScriptureText.styled(verse.text))
                    .font(.system(size: size, design: .serif))
                    .lineSpacing(size * 0.3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if note != nil {
                    Image(systemName: "note.text").font(.system(size: size * 0.7)).foregroundStyle(PilotTheme.lilac)
                }
            }
            .padding(.vertical, 7).padding(.horizontal, 10)
            .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityHint("Highlight, add a note, copy or share")
        .accessibilityAddTraits(.isButton)
    }

    private var options: some View {
        Menu {
            if bible.translations.count > 1 {
                Picker("Translation", selection: $bible.translation) {
                    ForEach(bible.translations) { Text($0.name).tag($0.code) }
                }
            }
            Section("Text size") {
                Button("Larger text", systemImage: "textformat.size.larger") {
                    bible.textScale = min(BibleStore.textScales.upperBound, bible.textScale + 0.1)
                }.disabled(bible.textScale >= BibleStore.textScales.upperBound - 0.01)
                Button("Smaller text", systemImage: "textformat.size.smaller") {
                    bible.textScale = max(BibleStore.textScales.lowerBound, bible.textScale - 0.1)
                }.disabled(bible.textScale <= BibleStore.textScales.lowerBound + 0.01)
                if abs(bible.textScale - 1) > 0.01 { Button("Default size") { bible.textScale = 1 } }
            }
        } label: { Label("Reading options", systemImage: "textformat.size") }
    }

    private func pager(_ chapter: BibleChapter) -> some View {
        HStack {
            if let previous = chapter.previous {
                Button { go(previous) } label: {
                    Label(bible.name(previous), systemImage: "chevron.left").lineLimit(1)
                }.accessibilityLabel("Previous chapter, " + bible.name(previous))
            }
            Spacer(minLength: 12)
            if let next = chapter.next {
                Button { go(next) } label: {
                    HStack(spacing: 6) { Text(bible.name(next)).lineLimit(1); Image(systemName: "chevron.right") }
                }.accessibilityLabel("Next chapter, " + bible.name(next))
            }
        }
        .buttonStyle(.bordered).font(.subheadline)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: .infinity).background(.bar)
    }

    private func go(_ next: ChapterRef) {
        target = nil
        ref = next
    }

    private func load() async {
        error = nil
        try? await bible.loadCatalog(account)
        let api = bible.api(account)
        do {
            let result = try await api.chapter(ref)
            guard !Task.isCancelled else { return }
            chapter = result
            bible.remember(ref)
        } catch {
            if !Task.isCancelled { self.error = studyMessage(error) }
            return
        }
        guard account.email != nil else { annotations = [:]; annotationIssue = nil; return }
        do {
            let list = try await api.annotations(in: ref)
            guard !Task.isCancelled else { return }
            annotations = Dictionary(list.map { ($0.verseId, $0) }, uniquingKeysWith: { first, _ in first })
            annotationIssue = nil
        } catch {
            if !Task.isCancelled { annotationIssue = "Highlights couldn’t load. " + studyMessage(error) }
        }
    }
}

// MARK: - Verse actions

private struct VerseStudySheet: View {
    let verse: ReadingVerse
    let changed: (UUID, VerseAnnotation?) -> Void
    @EnvironmentObject private var account: ReaderAccount
    @EnvironmentObject private var bible: BibleStore
    @Environment(\.dismiss) private var dismiss
    @State private var color: HighlightColor?
    @State private var savedNote: String
    @State private var note: String
    @State private var busy = false
    @State private var message = ""
    @State private var copied = false
    @State private var signingIn = false
    @FocusState private var editing: Bool

    init(verse: ReadingVerse, annotation: VerseAnnotation?, changed: @escaping (UUID, VerseAnnotation?) -> Void) {
        self.verse = verse
        self.changed = changed
        _color = State(initialValue: annotation?.color)
        _savedNote = State(initialValue: annotation?.note ?? "")
        _note = State(initialValue: annotation?.note ?? "")
    }

    private var draft: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(verse.reference + " · " + verse.translation.code, systemImage: "book")
                            .font(.headline).foregroundStyle(PilotTheme.lilac)
                        Text(ScriptureText.styled(verse.text))
                            .font(.system(.title3, design: .serif).weight(.medium)).lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if account.email == nil { signInPrompt } else { highlights; noteEditor }
                    if !message.isEmpty { Text(message).font(.subheadline) }
                    HStack(spacing: 12) {
                        Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = ScriptureText.quotation(verse)
                            copied = true
                            Task { try? await Task.sleep(for: .seconds(2)); copied = false }
                        }
                        ShareLink(item: ScriptureText.quotation(verse)) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                }
                .padding(24).frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PilotTheme.canvas)
            .navigationTitle(verse.reference).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $signingIn) { NavigationStack { ReaderSignIn { signingIn = false } } }
    }

    private var signInPrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Highlight and take notes", systemImage: "highlighter").font(.headline)
            Text("Sign in to save highlights and notes to your Logos account.").foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Sign in") { signingIn = true }.buttonStyle(.borderedProminent)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(PilotTheme.lilac.opacity(0.09), in: RoundedRectangle(cornerRadius: 20))
    }

    private var highlights: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Highlight").font(.subheadline.weight(.semibold))
            HStack(spacing: 12) {
                ForEach(HighlightColor.allCases) { option in
                    Button { save(color: option) } label: {
                        Circle().fill(option.color).frame(width: 36, height: 36)
                            .overlay {
                                if color == option { Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(.black.opacity(0.75)) }
                            }
                            .overlay { Circle().strokeBorder(.primary.opacity(color == option ? 0.6 : 0.12), lineWidth: color == option ? 2 : 1) }
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.label + " highlight")
                    .accessibilityAddTraits(color == option ? .isSelected : [])
                }
                if color != nil {
                    Button { save(color: nil) } label: {
                        Image(systemName: "xmark").font(.subheadline.bold()).foregroundStyle(.secondary)
                            .frame(width: 36, height: 36)
                            .overlay { Circle().strokeBorder(.secondary.opacity(0.4)) }
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Remove highlight")
                }
                if busy { ProgressView() }
            }.disabled(busy)
        }
    }

    private var noteEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Note").font(.subheadline.weight(.semibold)).accessibilityHidden(true)
            TextEditor(text: $note)
                .focused($editing)
                .accessibilityLabel("Note")
                .scrollContentBackground(.hidden)
                .frame(minHeight: 110)
                .padding(10)
                .background(PilotTheme.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14).stroke(editing ? PilotTheme.lilac : .secondary.opacity(0.28), lineWidth: editing ? 2 : 1)
                }
                .overlay(alignment: .topLeading) {
                    if note.isEmpty {
                        Text("What stands out to you?").foregroundStyle(.secondary).padding(.horizontal, 15).padding(.vertical, 18)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            HStack {
                if !savedNote.isEmpty {
                    Button("Delete note", role: .destructive) { note = ""; save(color: color) }
                }
                Spacer()
                Button("Save note") { save(color: color) }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || draft == savedNote)
            }.font(.subheadline).disabled(busy)
        }
    }

    private func save(color next: HighlightColor?) {
        guard !busy else { return }
        let text = draft
        busy = true
        message = ""
        Task {
            defer { busy = false }
            do {
                let result = try await bible.api(account).annotate(verse.id, color: next, note: text.isEmpty ? nil : text)
                color = result.color
                savedNote = result.note ?? ""
                note = savedNote
                editing = false
                changed(verse.id, result.color == nil && result.note == nil ? nil : result)
            } catch { message = studyMessage(error) }
        }
    }
}

// MARK: - Highlights and notes

struct AnnotationList: View {
    @EnvironmentObject private var account: ReaderAccount
    @EnvironmentObject private var bible: BibleStore
    @State private var items: [VerseAnnotation]?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if account.email == nil {
                StudySignInPrompt(title: "Highlights & Notes",
                                  message: "Sign in to highlight verses and keep notes. They’re saved to your Logos account.")
            } else if let items {
                if items.isEmpty {
                    ContentUnavailableView("No highlights yet", systemImage: "highlighter",
                                           description: Text("Tap any verse while reading the Bible to highlight it or add a note."))
                } else { list(items) }
            } else if let error {
                StudyUnavailable(title: "Highlights unavailable", message: error) { attempt += 1 }
            } else { ProgressView("Loading highlights…") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PilotTheme.canvas)
        .screenTitle("Highlights & Notes")
        .task(id: "\(account.owner).\(attempt)") { await load() }
    }

    private func list(_ items: [VerseAnnotation]) -> some View {
        List {
            if let error { Text(error).font(.footnote).listRowBackground(PilotTheme.card) }
            ForEach(items) { item in
                if let verse = item.verse {
                    NavigationLink(value: StudyRoute.chapter(ChapterRef(order: verse.bookOrder ?? bible.books.first { $0.name == verse.book }?.order ?? 1,
                                                                        chapter: verse.chapter), verse: verse.verse)) {
                        row(item, verse)
                    }
                    .swipeActions {
                        Button("Remove", systemImage: "trash", role: .destructive) { remove(item) }
                    }
                }
            }.listRowBackground(PilotTheme.card)
        }
        .scrollContentBackground(.hidden)
        .refreshable { await load() }
    }

    private func row(_ item: VerseAnnotation, _ verse: ReadingVerse) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let color = item.color {
                    Circle().fill(color.color).frame(width: 12, height: 12).accessibilityHidden(true)
                }
                Text(verse.reference + " · " + verse.translation.code).font(.headline)
                Spacer()
                if item.note != nil { Image(systemName: "note.text").foregroundStyle(PilotTheme.lilac).accessibilityHidden(true) }
            }
            Text(ScriptureText.styled(verse.text)).font(.system(.subheadline, design: .serif)).lineLimit(3)
            if let note = item.note {
                Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityValue([item.color.map { "Highlighted " + $0.label.lowercased() }, item.note.map { "Note: " + $0 }]
            .compactMap { $0 }.joined(separator: ". "))
    }

    private func load() async {
        guard account.email != nil else { items = nil; return }
        do {
            try? await bible.loadCatalog(account)
            let list = try await bible.api(account).annotations()
            guard !Task.isCancelled else { return }
            items = list
            error = nil
        } catch {
            if !Task.isCancelled { self.error = studyMessage(error) }
        }
    }

    private func remove(_ item: VerseAnnotation) {
        Task {
            do {
                _ = try await bible.api(account).annotate(item.verseId, color: nil, note: nil)
                items?.removeAll { $0.verseId == item.verseId }
            } catch { self.error = studyMessage(error) }
        }
    }
}

// MARK: - Verse of the day

struct VerseOfTheDayCard: View {
    let date: Date
    let open: (StudyRoute) -> Void
    @EnvironmentObject private var account: ReaderAccount
    @EnvironmentObject private var bible: BibleStore
    @State private var daily: DailyVerse?
    @State private var failed = false
    @State private var attempt = 0
    @ScaledMetric(relativeTo: .title2) private var textSize: CGFloat = 22

    var body: some View {
        Group {
            if let daily, let order = daily.verse.bookOrder {
                Button { open(.chapter(ChapterRef(order: order, chapter: daily.verse.chapter), verse: daily.verse.verse)) } label: {
                    card(text: daily.verse.text, reference: daily.verse.reference + " · " + daily.verse.translation.code)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Verse of the day, " + daily.verse.reference + ". " + ScriptureText.plain(daily.verse.text))
                .accessibilityHint("Opens the chapter")
                .accessibilityAddTraits(.isButton)
            } else if failed {
                HStack {
                    Label("Today’s verse couldn’t load.", systemImage: "sun.max").font(.subheadline)
                    Spacer()
                    Button("Retry") { attempt += 1 }.font(.subheadline)
                }.padding().background(PilotTheme.card, in: RoundedRectangle(cornerRadius: 14))
            } else {
                card(text: "Draw nigh to God, and he will draw nigh to you.", reference: "James 4:8 · KJV")
                    .redacted(reason: .placeholder).accessibilityLabel("Loading verse of the day")
            }
        }
        .task(id: "\(CheckInDays.key(date)).\(bible.translation).\(attempt)") {
            failed = false
            do {
                let result = try await bible.api(account).verseOfTheDay(date)
                if !Task.isCancelled { daily = result }
            } catch { if !Task.isCancelled && daily == nil { failed = true } }
        }
    }

    private func card(text: String, reference: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Verse of the day", systemImage: "sun.max").font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            Text(ScriptureText.styled(text))
                .font(.system(size: textSize, weight: .medium, design: .serif)).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Text(reference).font(.subheadline.weight(.semibold)).foregroundStyle(PilotTheme.lilac)
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(PilotTheme.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(PilotTheme.lilac.opacity(0.12)) }
    }
}
