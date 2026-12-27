import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preference.translation) private var translation = "KJV"
    @State private var result: ScriptureSearch?
    @State private var searchedText = ""
    @State private var phase = Phase.idle
    @FocusState private var fieldFocused: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Search")
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("A passage like John 3:16, or words like “still waters”", text: $model.searchText)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($fieldFocused)
                        .onSubmit { model.searchSubmission += 1 }
                        .accessibilityLabel("Search Scripture")
                    if !model.searchText.isEmpty {
                        Button { model.searchText = ""; result = nil; phase = .idle } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
            }
            .padding(.horizontal, 36).padding(.top, 36).padding(.bottom, 16)
            .frame(maxWidth: 832)

            results
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.paper)
        .navigationTitle("Search")
        .onAppear { fieldFocused = true }
        .task(id: "\(model.searchSubmission).\(translation)") { await run() }
    }

    @ViewBuilder private var results: some View {
        if phase.isLoading {
            ProgressView("Searching…")
        } else if let error = phase.error {
            ContentUnavailableView {
                Label("Search Unavailable", systemImage: "exclamationmark.triangle")
            } description: { Text(error) } actions: {
                Button("Try Again") { Task { await run() } }
            }
        } else if let result {
            if result.verses.isEmpty {
                ContentUnavailableView.search(text: searchedText)
            } else {
                List {
                    Section {
                        ForEach(result.verses) { verse in
                            Button { open(verse) } label: {
                                VerseListRow(verse: verse,
                                             text: result.kind == "text" ? ScriptureText.emphasizing(searchedText, in: verse.text) : nil,
                                             mark: app.mark(for: verse.id))
                            }
                            .buttonStyle(.plain)
                            .verseContextMenu(verse, open: { open(verse) }, newWindow: {
                                openWindow(value: StudyWindowValue(chapter: app.chapterRef(for: verse), verse: verse.verse))
                            })
                        }
                    } header: {
                        HStack {
                            Text(summary(result))
                            Spacer()
                            if let reference = result.reference {
                                Button("Open \(reference.order == 19 ? "Psalm" : reference.book) \(reference.chapter)") {
                                    model.open(ChapterRef(order: reference.order, chapter: reference.chapter), verse: reference.verse)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 832)
            }
        } else {
            ContentUnavailableView("Search the Bible", systemImage: "text.magnifyingglass",
                                   description: Text("Type a reference to jump straight to it, or a few words to find every verse that mentions them."))
        }
    }

    private func summary(_ result: ScriptureSearch) -> String {
        if result.kind == "reference" { return ScriptureText.reference(for: result.verses) }
        let count = result.verses.count
        return count >= 50 ? "Top 50 verses for “\(searchedText)”" : "\(count) \(count == 1 ? "verse" : "verses") for “\(searchedText)”"
    }

    private func open(_ verse: ReadingVerse) {
        if let ref = app.chapterRef(for: verse) { model.open(ref, verse: verse.verse) }
    }

    private func run() async {
        let text = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard model.searchSubmission > 0, text.count >= 2 else { return }
        phase = .loading
        do {
            let found = try await app.study.search(text)
            guard !Task.isCancelled else { return }
            result = found
            searchedText = text
            phase = .loaded
        } catch is CancellationError {
        } catch { phase = .failed(error.localizedDescription) }
    }
}

/// Type-ahead passage lookup used by ⌘L, the ⌥⌘L panel and the menu bar extra.
struct LookupView: View {
    enum Style { case sheet, panel, menu }
    let style: Style
    let open: (LookupDestination) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var result: ScriptureSearch?
    @State private var error: String?
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    private struct Row: Identifiable {
        let id: String
        let title: String
        let detail: String?
        let symbol: String
        let destination: LookupDestination
    }

    private var rows: [Row] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let result, text.count >= 2 else { return [] }
        let limit = style == .menu ? 3 : 7
        var rows: [Row] = []
        if let reference = result.reference {
            let title = (reference.order == 19 ? "Psalm" : reference.book) + " \(reference.chapter)"
            rows.append(Row(id: "chapter", title: reference.verse.map { "\(title):\($0)" } ?? title, detail: "Open passage",
                            symbol: "book", destination: .chapter(ChapterRef(order: reference.order, chapter: reference.chapter), verse: reference.verse)))
        }
        for verse in result.verses.prefix(limit) where result.kind == "text" || result.verses.count > 1 {
            guard let ref = app.chapterRef(for: verse) else { continue }
            rows.append(Row(id: verse.id.uuidString, title: verse.reference, detail: ScriptureText.plain(verse.text),
                            symbol: "text.quote", destination: .chapter(ref, verse: verse.verse)))
        }
        if result.kind == "text" {
            rows.append(Row(id: "all", title: "Search for “\(text)”", detail: result.verses.count >= 50 ? "Top 50 verses" : "\(result.verses.count) verses",
                            symbol: "magnifyingglass", destination: .search(text)))
        }
        return rows
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "book.pages").font(style == .menu ? .body : .title2).foregroundStyle(Theme.lilac).accessibilityHidden(true)
                TextField(style == .menu ? "Look up a passage" : "Go to John 3:16, Psalm 23, or search words", text: $query)
                    .textFieldStyle(.plain)
                    .font(style == .menu ? .body : .title2)
                    .focused($focused)
                    .onSubmit(submit)
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onKeyPress(.escape) {
                        if style == .sheet { dismiss(); return .handled }
                        return .ignored
                    }
                    .accessibilityLabel("Passage or words")
            }
            .padding(style == .menu ? 8 : 16)
            .background(style == .menu ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))

            if style != .menu || !rows.isEmpty || error != nil { Divider().opacity(style == .menu ? 0 : 1) }

            if let error {
                Text(error).font(.callout).foregroundStyle(.secondary).padding()
                Spacer(minLength: 0)
            } else if rows.isEmpty {
                if style != .menu {
                    VStack(spacing: 8) {
                        Text("Type a reference or a few words.").foregroundStyle(.secondary)
                        Text("Return opens the first match. ↑ ↓ choose. Esc closes.").font(.caption).foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            Button { open(row.destination) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: row.symbol).frame(width: 18).foregroundStyle(index == highlighted ? Color.white : Theme.lilac)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.title).font(.headline)
                                        if let detail = row.detail {
                                            Text(detail).font(.callout).lineLimit(style == .menu ? 1 : 2)
                                                .foregroundStyle(index == highlighted ? Color.white.opacity(0.85) : .secondary)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(index == highlighted ? Color.white : Color.primary)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(index == highlighted ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { if $0 { highlighted = index } }
                            .accessibilityLabel([row.title, row.detail].compactMap { $0 }.joined(separator: ". "))
                        }
                    }
                    .padding(style == .menu ? 0 : 8)
                    .padding(.top, style == .menu ? 6 : 0)
                }
                .frame(maxHeight: style == .menu ? 220 : .infinity)
            }
        }
        .onAppear { focused = true }
        .task(id: query) { await lookup() }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !rows.isEmpty else { return .ignored }
        highlighted = min(max(highlighted + step, 0), rows.count - 1)
        return .handled
    }

    private func submit() {
        if rows.indices.contains(highlighted) { open(rows[highlighted].destination) }
        else {
            // Return pressed before type-ahead results arrived: resolve the reference first.
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 2 else { return }
            Task {
                if let found = try? await app.study.search(text), let reference = found.reference {
                    open(.chapter(ChapterRef(order: reference.order, chapter: reference.chapter), verse: reference.verse))
                } else { open(.search(text)) }
            }
        }
    }

    private func lookup() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { result = nil; error = nil; return }
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled else { return }
        await app.loadBooks()
        do {
            let found = try await app.study.search(text)
            guard !Task.isCancelled else { return }
            result = found
            error = nil
            highlighted = 0
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }
}
