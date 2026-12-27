import SwiftUI

struct SettingsView: View {
    private enum Tab: Hashable { case account, reading, general }
    @State private var tab = Tab.account

    var body: some View {
        TabView(selection: $tab) {
            AccountSettings().tabItem { Label("Account", systemImage: "person.crop.circle") }.tag(Tab.account)
            ReadingSettings().tabItem { Label("Reading", systemImage: "textformat.size") }.tag(Tab.reading)
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag(Tab.general)
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct AccountSettings: View {
    @Environment(AppModel.self) private var app
    @State private var signingIn = false

    var body: some View {
        Form {
            if app.account.isSignedIn, let email = app.account.email {
                LabeledContent("Signed in as") { Text(email).textSelection(.enabled) }
                if let expiry = app.account.session?.expires_at {
                    LabeledContent("Session") {
                        Text("Until \(Date(timeIntervalSince1970: expiry).formatted(date: .abbreviated, time: .shortened))")
                    }
                }
                LabeledContent("Synced") {
                    Text("\(app.marks.count) highlights and notes · \(app.saved.count) saved · \(app.progress.count) \(app.progress.count == 1 ? "plan" : "plans")")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Sign Out") { Task { await app.account.signOut() } }
                }
            } else {
                LabeledContent("Account") { Text("Not signed in").foregroundStyle(.secondary) }
                Text("Sign in with your email to sync highlights, notes, saved verses and reading plans with the Logos iPhone app.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Sign In…") { signingIn = true }.keyboardShortcut(.defaultAction)
                }
            }
            LabeledContent("Server") {
                Text(APIConfiguration.origin?.host ?? "Not configured").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $signingIn) { SignInView() }
    }
}

private struct ReadingSettings: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Preference.textSize) private var textSize = Preference.defaultTextSize
    @AppStorage(Preference.translation) private var translation = "KJV"
    @AppStorage(Preference.appearance) private var appearance = "system"

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                Text("Match System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.segmented)
            LabeledContent("Text size") {
                HStack {
                    Image(systemName: "textformat.size.smaller").accessibilityHidden(true)
                    Slider(value: $textSize, in: Preference.textSizes, step: 1)
                        .accessibilityValue("\(Int(textSize)) points")
                    Image(systemName: "textformat.size.larger").accessibilityHidden(true)
                }
            }
            Text("In the beginning was the Word, and the Word was with God, and the Word was God.")
                .font(Theme.scripture(textSize))
                .lineSpacing(textSize * 0.3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Preview text")
            if app.translations.count > 1 {
                Picker("Translation", selection: $translation) {
                    ForEach(app.translations) { Text($0.name).tag($0.code) }
                }
            } else {
                LabeledContent("Translation") { Text(app.translations.first?.name ?? "King James Version").foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .task { await app.loadBooks() }
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Preference.hotKeyEnabled) private var hotKeyEnabled = true
    @State private var hotKeyRegistered = true

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                Toggle("Show Logos in the menu bar", isOn: $app.showMenuBarExtra)
                Text("Verse of the day, today’s reading and quick passage lookup, one click away.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Quick lookup shortcut", isOn: $hotKeyEnabled)
                LabeledContent("Shortcut") { Text(GlobalHotKey.displayName).font(.body.monospaced()) }
                if hotKeyEnabled && !hotKeyRegistered {
                    Label("Another app is already using \(GlobalHotKey.displayName).", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                }
                Text("Press \(GlobalHotKey.displayName) in any app to look up a passage. No extra permissions needed.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task(id: hotKeyEnabled) {
            try? await Task.sleep(for: .milliseconds(100))
            hotKeyRegistered = GlobalHotKey.shared.isRegistered
        }
    }
}
