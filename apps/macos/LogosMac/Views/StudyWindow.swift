import AppKit
import SwiftUI

enum SidebarItem: Hashable {
    case today, search, annotations, plans, saved, partners, protection
    case book(Int)

    var title: String {
        switch self {
        case .today: "Today"
        case .search: "Search"
        case .annotations: "Highlights & Notes"
        case .plans: "Reading Plans"
        case .saved: "Saved"
        case .partners: "Partners"
        case .protection: "Protection"
        case .book: "Book"
        }
    }
    var symbol: String {
        switch self {
        case .today: "sun.horizon"
        case .search: "magnifyingglass"
        case .annotations: "highlighter"
        case .plans: "calendar"
        case .saved: "bookmark"
        case .partners: "person.2"
        case .protection: "checkmark.shield"
        case .book: "book.closed"
        }
    }
}

enum Route: Hashable {
    case chapter(ChapterRef, verse: Int?)
    case plan(String)
}

enum LookupDestination: Hashable {
    case chapter(ChapterRef, verse: Int?)
    case search(String)
}

/// Per-window navigation state, also exposed to menu commands through `focusedSceneValue`.
@MainActor @Observable final class StudyWindowModel {
    var selection: SidebarItem? = .today
    var path: [Route] = []
    var searchText = ""
    var searchSubmission = 0
    var lookupPresented = false
    var signInPresented = false
    var inspectorPresented = false
    /// Neighbours of the chapter on screen, reported by the reader.
    var previous: ChapterRef?
    var next: ChapterRef?
    @ObservationIgnored weak var window: NSWindow?

    var currentChapter: ChapterRef? {
        if case .chapter(let ref, _) = path.last { ref } else { nil }
    }

    func select(_ item: SidebarItem?) {
        selection = item
        path = []
    }

    /// Opens a chapter, replacing the chapter on screen rather than stacking history for every page turn.
    func open(_ ref: ChapterRef, verse: Int? = nil) {
        if case .chapter = path.last { path[path.count - 1] = .chapter(ref, verse: verse) }
        else { path.append(.chapter(ref, verse: verse)) }
    }

    func go(to destination: LookupDestination) {
        switch destination {
        case .chapter(let ref, let verse):
            // Opens on top of the current section, so Back returns to the search results or list it came from.
            open(ref, verse: verse)
        case .search(let text):
            search(text)
        }
    }

    func search(_ text: String) {
        select(.search)
        searchText = text
        searchSubmission += 1
    }

    func goPrevious() { if let previous { open(previous) } }
    func goNext() { if let next { open(next) } }
}

struct StudyWindow: View {
    @Binding var value: StudyWindowValue?
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.openSettings) private var openSettings
    @State private var model = StudyWindowModel()
    @SceneStorage("sidebar.oldTestament") private var oldTestamentExpanded = false
    @SceneStorage("sidebar.newTestament") private var newTestamentExpanded = true

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            NavigationStack(path: $model.path) {
                root
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .chapter(let ref, let verse): ChapterReader(ref: ref, focusVerse: verse)
                        case .plan(let id): PlanDetailView(planID: id)
                        }
                    }
            }
        }
        .environment(model)
        .focusedSceneValue(\.studyWindow, model)
        .background(WindowAccessor { model.window = $0 })
        .sheet(isPresented: $model.lookupPresented) {
            LookupView(style: .sheet) { destination in
                model.lookupPresented = false
                model.go(to: destination)
            }
            .frame(width: 540, height: 420)
        }
        .sheet(isPresented: $model.signInPresented) { SignInView() }
        .frame(minWidth: 760, minHeight: 480)
        .task {
            app.openWindow = openWindow
            app.activeWindow = model
            if app.pendingPartners {
                app.pendingPartners = false
                model.select(.partners)
            } else if let chapter = value?.chapter {
                model.selection = .book(chapter.order)
                model.path = [.chapter(chapter, verse: value?.verse)]
                if chapter.order <= 39 { oldTestamentExpanded = true } else { newTestamentExpanded = true }
            } else if let pending = app.pendingSearch {
                app.pendingSearch = nil
                model.search(pending)
            }
            await app.loadBooks()
            #if DEBUG
            applyDebugLaunchArguments()
            #endif
        }
        .onChange(of: activeState) { _, state in if state == .key { app.activeWindow = model } }
        .onChange(of: model.currentChapter) { _, ref in
            if let ref {
                app.rememberChapter(ref)
                if value == nil { value = StudyWindowValue(chapter: ref) } else { value?.chapter = ref }
            }
        }
    }

    #if DEBUG
    /// Debug builds only, for screenshots and manual checks without UI scripting:
    /// `-LogosDebugSection plans|search|…`, `-LogosDebugChapter 43.3.16`, `-LogosDebugInspector YES`, `-LogosDebugLookup YES`.
    private func applyDebugLaunchArguments() {
        let defaults = UserDefaults.standard
        guard !Self.debugArgumentsApplied else { return }
        Self.debugArgumentsApplied = true
        let sections: [String: SidebarItem] = ["today": .today, "search": .search, "annotations": .annotations, "plans": .plans, "saved": .saved, "partners": .partners, "protection": .protection]
        if let section = defaults.string(forKey: "LogosDebugSection").flatMap({ sections[$0] }) { model.select(section) }
        if let query = defaults.string(forKey: "LogosDebugSearch") { model.search(query) }
        if let parts = defaults.string(forKey: "LogosDebugChapter")?.split(separator: ".").compactMap({ Int($0) }), parts.count >= 2 {
            let ref = ChapterRef(order: parts[0], chapter: parts[1])
            if defaults.string(forKey: "LogosDebugSection") == nil { model.selection = .book(ref.order) }
            model.path.append(.chapter(ref, verse: parts.count > 2 ? parts[2] : nil))
            if ref.order > 39 { newTestamentExpanded = true }
        }
        model.inspectorPresented = defaults.bool(forKey: "LogosDebugInspector")
        if defaults.bool(forKey: "LogosDebugLookup") { model.lookupPresented = true }
        if defaults.bool(forKey: "LogosDebugQuickLookup") { QuickLookupPanel.shared.show() }
        if defaults.bool(forKey: "LogosDebugSettings") { openSettings() }
        // The status item can't be clicked by scripts on recent macOS, so render its content in a window to inspect it.
        if defaults.bool(forKey: "LogosDebugMenuBarPreview") {
            let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Menu Bar Preview"
            window.contentView = NSHostingView(rootView: MenuBarContent().environment(app))
            window.isReleasedWhenClosed = false
            window.center()
            window.makeKeyAndOrderFront(nil)
        }
    }
    private static var debugArgumentsApplied = false
    #endif

    private var sidebar: some View {
        List(selection: Binding(get: { model.selection }, set: { model.select($0) })) {
            Section {
                ForEach([SidebarItem.today, .search, .annotations, .plans, .saved, .partners, .protection], id: \.self) { item in
                    Label(item.title, systemImage: item.symbol).tag(item)
                }
            }
            Section("Bible") {
                if let error = app.booksPhase.error {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                        Button("Try Again") { Task { await app.reloadBooks() } }.controlSize(.small)
                    }
                } else if app.books.isEmpty {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                } else {
                    DisclosureGroup("Old Testament", isExpanded: $oldTestamentExpanded) {
                        ForEach(app.books.filter(\.isOldTestament)) { book in bookRow(book) }
                    }
                    DisclosureGroup("New Testament", isExpanded: $newTestamentExpanded) {
                        ForEach(app.books.filter { !$0.isOldTestament }) { book in bookRow(book) }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { AccountFooter() }
    }

    private func bookRow(_ book: BibleBook) -> some View {
        Text(book.name)
            .tag(SidebarItem.book(book.order))
            .contextMenu {
                Button("Open in New Window") { openWindow(value: StudyWindowValue(chapter: ChapterRef(order: book.order, chapter: 1))) }
            }
            .accessibilityLabel("\(book.name), \(book.chapters) chapters")
    }

    @ViewBuilder private var root: some View {
        switch model.selection ?? .today {
        case .today: TodayView()
        case .search: SearchView()
        case .annotations: AnnotationsView()
        case .plans: PlansView()
        case .saved: SavedView()
        case .partners: PartnerDashboard().id(app.account.session?.user.id)
        case .protection: ProtectionView()
        case .book(let order): BookView(order: order)
        }
    }
}

private struct AccountFooter: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: app.account.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
                .font(.title3).foregroundStyle(Theme.lilac)
                .accessibilityHidden(true)
            if let email = app.account.email, app.account.isSignedIn {
                Text(email).font(.callout).lineLimit(1).truncationMode(.middle)
                    .help(email)
                Spacer(minLength: 0)
            } else {
                Text("Guest").font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Sign In") { model.signInPresented = true }.controlSize(.small)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

/// Hands the hosting NSWindow to the model so lookups can bring this window forward.
struct WindowAccessor: NSViewRepresentable {
    let found: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { found(view.window) }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { found(view.window) }
    }
}

struct StudyWindowKey: FocusedValueKey { typealias Value = StudyWindowModel }

extension FocusedValues {
    var studyWindow: StudyWindowModel? {
        get { self[StudyWindowKey.self] }
        set { self[StudyWindowKey.self] = newValue }
    }
}
