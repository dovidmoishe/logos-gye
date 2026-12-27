import SwiftUI

struct AnnotationsView: View {
    enum Filter: Hashable { case all, notes, color(HighlightColor) }

    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var error: String?

    private var items: [(verse: ReadingVerse, mark: VerseMark)] {
        app.annotatedVerses.filter { item in
            switch filter {
            case .all: true
            case .notes: !(item.mark.note ?? "").isEmpty
            case .color(let color): item.mark.color == color
            }
        }.filter { item in
            query.isEmpty || item.verse.reference.localizedCaseInsensitiveContains(query)
                || item.verse.text.localizedCaseInsensitiveContains(query)
                || (item.mark.note ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        Group {
            if !app.account.isSignedIn {
                guestState
            } else if app.annotationsPhase.isLoading && app.marks.isEmpty {
                ProgressView("Loading highlights…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = app.annotationsPhase.error, app.marks.isEmpty {
                ContentUnavailableView {
                    Label("Couldn’t Load Highlights", systemImage: "exclamationmark.triangle")
                } description: { Text(error) } actions: {
                    Button("Try Again") { Task { await app.loadAllAnnotations() } }
                }
            } else if app.annotatedVerses.isEmpty {
                ContentUnavailableView("No Highlights Yet", systemImage: "highlighter",
                                       description: Text("Click a verse while reading to highlight it or add a note. They’ll collect here."))
            } else {
                list
            }
        }
        .background(Theme.paper)
        .navigationTitle("Highlights & Notes")
        .searchable(text: $query, placement: .toolbar, prompt: "Filter highlights")
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $filter) {
                    Text("All").tag(Filter.all)
                    Text("Notes").tag(Filter.notes)
                    Divider()
                    ForEach(HighlightColor.allCases) { Text($0.label).tag(Filter.color($0)) }
                }
                .help("Filter by colour or notes")
                .disabled(!app.account.isSignedIn)
            }
        }
        .task(id: app.account.isSignedIn) { await app.loadAllAnnotations() }
    }

    private var list: some View {
        List {
            Section {
                ForEach(items, id: \.verse.id) { item in
                    Button { open(item.verse) } label: { VerseListRow(verse: item.verse, mark: item.mark) }
                        .buttonStyle(.plain)
                        .verseContextMenu(item.verse, open: { open(item.verse) }, newWindow: {
                            openWindow(value: StudyWindowValue(chapter: app.chapterRef(for: item.verse), verse: item.verse.verse))
                        }) {
                            Button("Delete Highlight and Note", role: .destructive) { remove(item.verse) }
                        }
                }
            } header: {
                HStack {
                    Text("\(items.count) of \(app.annotatedVerses.count)")
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if items.isEmpty { ContentUnavailableView.search(text: query) }
        }
    }

    private var guestState: some View {
        ContentUnavailableView {
            Label("Highlights & Notes", systemImage: "highlighter")
        } description: {
            Text("Sign in to highlight verses in five colours and keep private notes.")
        } actions: {
            Button("Sign In…") { model.signInPresented = true }.keyboardShortcut(.defaultAction)
        }
    }

    private func open(_ verse: ReadingVerse) {
        if let ref = app.chapterRef(for: verse) { model.open(ref, verse: verse.verse) }
    }

    private func remove(_ verse: ReadingVerse) {
        Task {
            do { try await app.annotate(verse, color: nil, note: nil) }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct SavedView: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var error: String?

    var body: some View {
        Group {
            if !app.account.isSignedIn {
                ContentUnavailableView {
                    Label("Saved Verses", systemImage: "bookmark")
                } description: {
                    Text("Sign in to see the verses you’ve saved on your iPhone or here.")
                } actions: {
                    Button("Sign In…") { model.signInPresented = true }.keyboardShortcut(.defaultAction)
                }
            } else if app.savedPhase.isLoading && app.saved.isEmpty {
                ProgressView("Loading saved verses…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = app.savedPhase.error, app.saved.isEmpty {
                ContentUnavailableView {
                    Label("Couldn’t Load Saved Verses", systemImage: "exclamationmark.triangle")
                } description: { Text(error) } actions: {
                    Button("Try Again") { Task { await app.loadSaved() } }
                }
            } else if app.saved.isEmpty {
                ContentUnavailableView("Nothing Saved Yet", systemImage: "bookmark",
                                       description: Text("Right-click a verse and choose Save Verse. Verses you save in the iPhone feed appear here too."))
            } else {
                List {
                    Section {
                        ForEach(app.saved) { verse in
                            Button { open(verse) } label: { VerseListRow(verse: verse, mark: app.mark(for: verse.id)) }
                                .buttonStyle(.plain)
                                .verseContextMenu(verse, open: { open(verse) }, newWindow: {
                                    openWindow(value: StudyWindowValue(chapter: app.chapterRef(for: verse), verse: verse.verse))
                                }) {
                                    Button("Remove from Saved", role: .destructive) { unsave(verse) }
                                }
                        }
                    } header: {
                        HStack {
                            Text("\(app.saved.count) saved")
                            if let error { Text(error).foregroundStyle(.red) }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.paper)
        .navigationTitle("Saved")
        .toolbar {
            ToolbarItem {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await app.loadSaved() } }
                    .disabled(!app.account.isSignedIn || app.savedPhase.isLoading)
                    .help("Refresh saved verses")
            }
        }
        .task(id: app.account.isSignedIn) { await app.loadSaved() }
    }

    private func open(_ verse: ReadingVerse) {
        if let ref = app.chapterRef(for: verse) { model.open(ref, verse: verse.verse) }
    }

    private func unsave(_ verse: ReadingVerse) {
        Task {
            do { try await app.setSaved(verse, false) }
            catch { self.error = error.localizedDescription }
        }
    }
}
