import AppKit
import SwiftUI

/// A Spotlight-style floating panel for looking up a passage from anywhere (⌥⌘L).
@MainActor final class QuickLookupPanel: NSObject, NSWindowDelegate {
    static let shared = QuickLookupPanel()
    private var panel: NSPanel?

    private final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { close() }
    }

    func toggle() {
        if let panel, panel.isVisible { panel.close() } else { show() }
    }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // A fresh view each time starts with an empty, focused field.
        panel.contentView = NSHostingView(rootView: QuickLookupContent(close: { [weak panel] in panel?.close() })
            .environment(AppModel.shared))
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let frame = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - frame.height * 0.18))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                             styleMask: [.titled, .fullSizeContentView, .closable, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.title = "Quick Lookup"
        panel.setAccessibilityLabel("Logos Quick Lookup")
        panel.delegate = self
        return panel
    }

    func windowDidResignKey(_ notification: Notification) { panel?.close() }
}

private struct QuickLookupContent: View {
    let close: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        LookupView(style: .panel) { destination in
            close()
            WindowRouter.open(destination)
        }
        .frame(width: 560, height: 420)
        .background(.regularMaterial)
    }
}

/// Opens study windows from AppKit surfaces that don't have SwiftUI's `openWindow` in their environment.
@MainActor enum WindowRouter {
    static func open(_ destination: LookupDestination, newWindow: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        if !newWindow, let model = AppModel.shared.activeWindow, let window = model.window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            model.go(to: destination)
            return
        }
        switch destination {
        case .chapter(let ref, let verse):
            AppModel.shared.openWindow?(value: StudyWindowValue(chapter: ref, verse: verse))
        case .search(let text):
            AppModel.shared.pendingSearch = text
            AppModel.shared.openWindow?(value: StudyWindowValue())
        }
    }
}
