import UserNotifications
import AppKit
import SwiftUI

@main
struct LogosMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel.shared

    var body: some Scene {
        WindowGroup("Logos", for: StudyWindowValue.self) { $value in
            // ⌘N opens a window with a nil value. A `defaultValue` closure would mint a new token on every
            // scene update and loop, so the window treats nil as "start on Today".
            StudyWindow(value: $value)
                .environment(app)
        }
        .defaultSize(width: 1180, height: 780)
        .commands { LogosCommands(app: app) }

        Settings {
            SettingsView().environment(app)
        }

        // Bound to the model rather than @AppStorage: an App-level @AppStorage re-evaluates the scene graph
        // whenever the status item writes its own defaults, which loops.
        MenuBarExtra("Logos", systemImage: "book.closed", isInserted: $app.showMenuBarExtra) {
            MenuBarContent().environment(app)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              response.notification.request.identifier.hasPrefix(VulnerableReminders.prefix) else { return }
        await MainActor.run {
            let app = AppModel.shared
            NSApp.activate(ignoringOtherApps: true)
            if let active = app.activeWindow, let window = active.window {
                active.select(.partners)
                window.makeKeyAndOrderFront(nil)
            } else {
                app.pendingPartners = true
                app.openWindow?(value: StudyWindowValue())
            }
        }
    }

    private var defaultsObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preference.register()
        Theme.registerFonts()
        GlobalHotKey.shared.action = { Task { @MainActor in QuickLookupPanel.shared.toggle() } }
        applyPreferences()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.applyPreferences()
        }
        Task { @MainActor in
            let app = AppModel.shared
            if app.account.isSignedIn { await app.loadPersonal() }
        }
    }

    private var appliedHotKey: Bool?
    private var appliedAppearance: String?

    /// Runs on every defaults change, so only touch AppKit when a value really changed:
    /// setting `NSApp.appearance` re-renders views, which can post another defaults change.
    private func applyPreferences() {
        let defaults = UserDefaults.standard
        let hotKey = defaults.bool(forKey: Preference.hotKeyEnabled)
        if hotKey != appliedHotKey {
            appliedHotKey = hotKey
            GlobalHotKey.shared.setEnabled(hotKey)
        }
        let appearance = defaults.string(forKey: Preference.appearance) ?? "system"
        if appearance != appliedAppearance {
            appliedAppearance = appearance
            Theme.applyAppearance(appearance)
        }
    }

    /// Keep running for the menu bar extra and hotkey when the last window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct LogosCommands: Commands {
    let app: AppModel
    @FocusedValue(\.studyWindow) private var window
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        SidebarCommands()
        TextEditingCommands()

        CommandGroup(after: .newItem) {
            Button("Open Chapter in New Window") {
                if let ref = window?.currentChapter { openWindow(value: StudyWindowValue(chapter: ref)) }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(window?.currentChapter == nil)
        }

        CommandGroup(after: .appSettings) {
            if app.account.isSignedIn {
                Button("Sign Out \(app.account.email ?? "")") { Task { await app.account.signOut() } }
            } else {
                Button("Sign In…") { window?.signInPresented = true }.disabled(window == nil)
            }
        }

        CommandMenu("Go") {
            Button("Go to Passage…") { window?.lookupPresented = true }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(window == nil)
            Button("Quick Lookup (\(GlobalHotKey.displayName))…") { QuickLookupPanel.shared.show() }
                .keyboardShortcut("k", modifiers: .command)
            Button("Search…") { window?.search(window?.searchText ?? "") }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(window == nil)
            Divider()
            Button("Previous Chapter") { window?.goPrevious() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(window?.currentChapter == nil || window?.previous == nil)
            Button("Next Chapter") { window?.goNext() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(window?.currentChapter == nil || window?.next == nil)
            Divider()
            ForEach(Array([SidebarItem.today, .search, .annotations, .plans, .saved].enumerated()), id: \.offset) { index, item in
                Button(item.title) { window?.select(item) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                    .disabled(window == nil)
            }
        }

        CommandGroup(after: .toolbar) {
            Button("Increase Text Size") { Preference.adjustTextSize(by: 1) }
                .keyboardShortcut("+", modifiers: .command)
            Button("Decrease Text Size") { Preference.adjustTextSize(by: -1) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Actual Text Size") { UserDefaults.standard.set(Preference.defaultTextSize, forKey: Preference.textSize) }
                .keyboardShortcut("0", modifiers: .command)
            Divider()
            Button(window?.inspectorPresented == true ? "Hide Verse Inspector" : "Show Verse Inspector") {
                window?.inspectorPresented.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(window?.currentChapter == nil)
            Divider()
        }
    }
}
