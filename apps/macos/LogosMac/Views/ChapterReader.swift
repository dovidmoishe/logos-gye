import AppKit
import SwiftUI

struct ChapterReader: View {
    let ref: ChapterRef
    let focusVerse: Int?

    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preference.textSize) private var textSize = Preference.defaultTextSize
    @AppStorage(Preference.translation) private var translation = "KJV"
    @State private var chapter: BibleChapter?
    @State private var phase = Phase.idle
    @State private var selection: [UUID] = []
    @State private var notice: String?
    @FocusState private var focused: Bool

    private var verses: [ReadingVerse] { chapter?.verses ?? [] }
    private var selectedVerses: [ReadingVerse] { verses.filter { selection.contains($0.id) } }
    private var loadKey: String { "\(ref.order).\(ref.chapter).\(translation)" }

    var body: some View {
        @Bindable var model = model
        content
            .background(Theme.paper)
            .toolbarBackground(Theme.paper, for: .windowToolbar)
            .toolbarBackground(.visible, for: .windowToolbar)
            .navigationTitle(app.chapterTitle(ref))
            .navigationSubtitle(chapter?.verses.first?.translation.name ?? "")
            .toolbar { toolbar }
            .inspector(isPresented: $model.inspectorPresented) {
                VerseInspector(verses: selectedVerses)
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
            }
            .overlay(alignment: .bottom) { noticeView }
            .task(id: loadKey) { await load() }
            .onAppear { reportNeighbours() }
            .onChange(of: model.currentChapter) { _, _ in reportNeighbours() }
            .onCopyCommand { selectedVerses.isEmpty ? [] : [NSItemProvider(object: ScriptureText.citation(for: selectedVerses) as NSString)] }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if let chapter, chapter.book.order == ref.order, chapter.chapter == ref.chapter {
            ScrollViewReader { proxy in
                ScrollView {
                    page(chapter, proxy: proxy)
                }
                .focusable()
                .focused($focused)
                .focusEffectDisabled()
                .onKeyPress(phases: .down) { press in handleKey(press, proxy: proxy) }
                .onAppear { scrollToFocus(proxy) }
                .onChange(of: loadKey) { _, _ in proxy.scrollTo("top", anchor: .top) }
            }
        } else if let error = phase.error {
            ContentUnavailableView {
                Label("Couldn’t Load \(app.chapterTitle(ref))", systemImage: "exclamationmark.triangle")
            } description: { Text(error) } actions: {
                Button("Try Again") { Task { await load() } }.keyboardShortcut(.defaultAction)
            }
        } else {
            ProgressView("Loading \(app.chapterTitle(ref))…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func page(_ chapter: BibleChapter, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(chapter.book.name.uppercased())
                    .font(.system(size: 12, weight: .semibold)).tracking(1.6)
                    .foregroundStyle(Theme.lilac)
                    .accessibilityHidden(true)
                Text(chapter.book.order == 19 ? "Psalm \(chapter.chapter)" : "Chapter \(chapter.chapter)")
                    .font(Theme.display(max(30, textSize * 1.7)))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(app.chapterTitle(ref))
            }
            .padding(.bottom, textSize * 1.3)
            .id("top")

            LazyVStack(alignment: .leading, spacing: textSize * 0.32) {
                ForEach(chapter.verses) { verse in
                    VerseRow(verse: verse, mark: app.mark(for: verse.id), selected: selection.contains(verse.id), textSize: textSize)
                        .id(verse.id)
                        .onTapGesture { click(verse) }
                        .contextMenu { contextMenu(for: verse) }
                        .accessibilityAction { click(verse) }
                        .accessibilityActions { accessibilityActions(for: verse) }
                }
            }

            neighbourFooter(chapter)
                .padding(.top, textSize * 2)
        }
        .frame(maxWidth: 640 + textSize * 4, alignment: .leading)
        .padding(.horizontal, 44)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }

    private func neighbourFooter(_ chapter: BibleChapter) -> some View {
        HStack {
            if let previous = chapter.previous {
                Button { model.open(previous) } label: {
                    Label(app.chapterTitle(previous), systemImage: "chevron.left")
                }
                .help("Previous chapter (⌘[)")
            }
            Spacer()
            if let next = chapter.next {
                Button { model.open(next) } label: {
                    HStack(spacing: 6) { Text(app.chapterTitle(next)); Image(systemName: "chevron.right") }
                }
                .accessibilityLabel("Next chapter, \(app.chapterTitle(next))")
                .help("Next chapter (⌘])")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    @ViewBuilder private var noticeView: some View {
        if let notice {
            Text(notice)
                .font(.callout)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation { self.notice = nil }
                }
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            ControlGroup {
                Button("Previous Chapter", systemImage: "chevron.left") { model.goPrevious() }
                    .disabled(chapter?.previous == nil)
                    .help("Previous chapter (⌘[)")
                Button("Next Chapter", systemImage: "chevron.right") { model.goNext() }
                    .disabled(chapter?.next == nil)
                    .help("Next chapter (⌘])")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if app.translations.count > 1 {
                Picker("Translation", selection: $translation) {
                    ForEach(app.translations) { Text($0.code).tag($0.code).help($0.name) }
                }
                .help("Translation")
            }
            Menu {
                highlightItems(for: selectedVerses)
            } label: {
                Label("Highlight", systemImage: "highlighter")
            }
            .disabled(selection.isEmpty)
            .help(selection.isEmpty ? "Select a verse to highlight it" : "Highlight the selected verses")
            ControlGroup {
                Button("Smaller Text", systemImage: "textformat.size.smaller") { Preference.adjustTextSize(by: -1) }
                    .disabled(textSize <= Preference.textSizes.lowerBound)
                    .help("Smaller text (⌘−)")
                Button("Larger Text", systemImage: "textformat.size.larger") { Preference.adjustTextSize(by: 1) }
                    .disabled(textSize >= Preference.textSizes.upperBound)
                    .help("Larger text (⌘+)")
            }
            ShareLink(item: shareText, subject: Text(shareSubject)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .disabled(chapter == nil)
            .help(selection.isEmpty ? "Share this chapter" : "Share the selected verses")
            Button {
                model.inspectorPresented.toggle()
            } label: {
                Label("Notes", systemImage: "sidebar.trailing")
            }
            .help("Show or hide the verse inspector (⌥⌘I)")
        }
    }

    private var shareText: String {
        if !selectedVerses.isEmpty { return ScriptureText.citation(for: selectedVerses) }
        guard let chapter else { return app.chapterTitle(ref) }
        return chapter.verses.map { "\($0.verse) " + ScriptureText.plain($0.text) }.joined(separator: "\n")
            + "\n\n\(app.chapterTitle(ref)) (\(chapter.verses.first?.translation.code ?? translation))"
    }
    private var shareSubject: String { selectedVerses.isEmpty ? app.chapterTitle(ref) : ScriptureText.reference(for: selectedVerses) }

    // MARK: Menus

    @ViewBuilder private func highlightItems(for targets: [ReadingVerse]) -> some View {
        if app.account.isSignedIn {
            ForEach(HighlightColor.allCases) { color in
                Button { apply(color, to: targets) } label: {
                    Label { Text(color.label) } icon: { Image(nsImage: swatch(color)) }
                }
            }
            Divider()
            Button("Remove Highlight") { apply(nil, to: targets) }
                .disabled(!targets.contains { app.mark(for: $0.id)?.color != nil })
        } else {
            Button("Sign In to Highlight…") { model.signInPresented = true }
        }
    }

    @ViewBuilder private func contextMenu(for verse: ReadingVerse) -> some View {
        let targets = selection.contains(verse.id) ? selectedVerses : [verse]
        Menu("Highlight") { highlightItems(for: targets) }
        Button(app.mark(for: verse.id)?.note == nil ? "Add Note…" : "Edit Note…") {
            selection = [verse.id]
            model.inspectorPresented = true
        }
        Divider()
        Button("Copy") { copy(targets) }
        Button("Copy Reference") { copy(ScriptureText.reference(for: targets)) }
        ShareLink("Share…", item: ScriptureText.citation(for: targets))
        Divider()
        if app.account.isSignedIn {
            let saved = app.isSaved(verse.id)
            Button(saved ? "Remove from Saved" : "Save Verse") { toggleSaved(verse) }
        }
        Button("Open in New Window") {
            openWindow(value: StudyWindowValue(chapter: ref, verse: verse.verse))
        }
    }

    @ViewBuilder private func accessibilityActions(for verse: ReadingVerse) -> some View {
        Button("Copy") { copy([verse]) }
        if app.account.isSignedIn {
            ForEach(HighlightColor.allCases) { color in
                Button("Highlight \(color.label)") { apply(color, to: [verse]) }
            }
            Button("Edit Note") { selection = [verse.id]; model.inspectorPresented = true }
        }
    }

    private func swatch(_ color: HighlightColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            NSColor(Theme.color(color)).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: Actions

    private func load() async {
        if chapter == nil || chapter?.book.order != ref.order || chapter?.chapter != ref.chapter { phase = .loading }
        do {
            let loaded = try await app.study.chapter(ref)
            guard !Task.isCancelled else { return }
            chapter = loaded
            phase = .loaded
            selection = focusVerse.flatMap { number in loaded.verses.first { $0.verse == number }?.id }.map { [$0] } ?? []
            reportNeighbours()
            focused = true
            await app.loadAnnotations(in: ref)
        } catch is CancellationError {
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func reportNeighbours() {
        guard model.currentChapter == ref else { return }
        model.previous = chapter?.previous
        model.next = chapter?.next
    }

    private func scrollToFocus(_ proxy: ScrollViewProxy) {
        guard let focusVerse, let verse = verses.first(where: { $0.verse == focusVerse }) else { return }
        DispatchQueue.main.async { proxy.scrollTo(verse.id, anchor: .center) }
    }

    private func click(_ verse: ReadingVerse) {
        focused = true
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if let index = selection.firstIndex(of: verse.id) { selection.remove(at: index) } else { selection.append(verse.id) }
        } else if flags.contains(.shift), let anchor = selection.first,
                  let start = verses.firstIndex(where: { $0.id == anchor }), let end = verses.firstIndex(where: { $0.id == verse.id }) {
            let range = start <= end ? start...end : end...start
            selection = [anchor] + verses[range].map(\.id).filter { $0 != anchor }
        } else {
            selection = selection == [verse.id] ? [] : [verse.id]
        }
    }

    private func handleKey(_ press: KeyPress, proxy: ScrollViewProxy) -> KeyPress.Result {
        // ⌘= arrives here when the View menu's ⌘+ item doesn't match the keyboard layout.
        if press.modifiers.contains(.command) {
            switch press.characters {
            case "=", "+": Preference.adjustTextSize(by: 1); return .handled
            case "-": Preference.adjustTextSize(by: -1); return .handled
            default: return .ignored
            }
        }
        switch press.key {
        case .downArrow, .upArrow:
            guard !verses.isEmpty else { return .ignored }
            let current = selection.last.flatMap { id in verses.firstIndex { $0.id == id } }
            let target: Int
            if let current { target = press.key == .downArrow ? min(current + 1, verses.count - 1) : max(current - 1, 0) }
            else { target = press.key == .downArrow ? 0 : verses.count - 1 }
            let id = verses[target].id
            if press.modifiers.contains(.shift), !selection.isEmpty {
                if !selection.contains(id) { selection.append(id) }
            } else { selection = [id] }
            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
            return .handled
        case .escape:
            guard !selection.isEmpty else { return .ignored }
            selection = []
            return .handled
        case .return:
            guard !selection.isEmpty else { return .ignored }
            model.inspectorPresented.toggle()
            return .handled
        case .delete, .deleteForward:
            guard !selection.isEmpty, app.account.isSignedIn else { return .ignored }
            apply(nil, to: selectedVerses)
            return .handled
        default:
            if let digit = Int(press.characters), (1...HighlightColor.allCases.count).contains(digit), !selection.isEmpty {
                apply(HighlightColor.allCases[digit - 1], to: selectedVerses)
                return .handled
            }
            return .ignored
        }
    }

    private func apply(_ color: HighlightColor?, to targets: [ReadingVerse]) {
        guard app.account.isSignedIn else { model.signInPresented = true; return }
        Task {
            do { try await app.highlight(targets, color: color) }
            catch { withAnimation { notice = error.localizedDescription } }
        }
    }

    private func toggleSaved(_ verse: ReadingVerse) {
        let saving = !app.isSaved(verse.id)
        Task {
            do {
                try await app.setSaved(verse, saving)
                withAnimation { notice = saving ? "Saved \(verse.reference)" : "Removed \(verse.reference) from Saved" }
            } catch { withAnimation { notice = error.localizedDescription } }
        }
    }

    private func copy(_ targets: [ReadingVerse]) {
        copy(ScriptureText.citation(for: targets))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation { notice = "Copied" }
    }
}

struct VerseRow: View {
    let verse: ReadingVerse
    let mark: VerseMark?
    let selected: Bool
    let textSize: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: textSize * 0.55) {
            Text("\(verse.verse)")
                .font(.system(size: max(10, textSize * 0.62), weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.lilac)
                .frame(minWidth: textSize * 1.25, alignment: .trailing)
            Text(ScriptureText.attributed(verse.text))
                .font(Theme.scripture(textSize))
                .lineSpacing(textSize * 0.38)
                .textSelection(.disabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note = mark?.note, !note.isEmpty {
                Image(systemName: "note.text")
                    .font(.system(size: textSize * 0.7))
                    .foregroundStyle(Theme.lilac)
                    .help(note)
            }
        }
        .padding(.vertical, textSize * 0.22)
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(mark?.color.map { Theme.fill($0, dark: scheme == .dark) } ?? .clear)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Theme.lilac.opacity(selected ? 0.85 : 0), lineWidth: 1.5)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Selects the verse. Use the actions to highlight, copy or add a note.")
    }

    private var accessibilityText: String {
        var parts = ["Verse \(verse.verse)", ScriptureText.plain(verse.text)]
        if let color = mark?.color { parts.append("Highlighted \(color.label)") }
        if let note = mark?.note, !note.isEmpty { parts.append("Note: \(note)") }
        return parts.joined(separator: ". ")
    }
}
