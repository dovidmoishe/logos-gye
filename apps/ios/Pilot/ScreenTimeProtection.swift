import FamilyControls
import ManagedSettings
import SwiftUI

extension AuthorizationStatus {
    var permitsProtection: Bool {
        if #available(iOS 26.4, *), self == .approvedWithDataAccess { return true }
        return self == .approved
    }
}

enum ScreenTimePolicy {
    static let store = ManagedSettingsStore(named: .init("logos.boundaries"))
    static let selectionKey = "logos.shield.selection"
    static let removalKey = "logos.shield.preventRemoval"

    static func restore() {
        let status = AuthorizationCenter.shared.authorizationStatus
        if status == .denied {
            UserDefaults.standard.removeObject(forKey: selectionKey)
            setShields(FamilyActivitySelection())
        }
        guard status.permitsProtection else { return }
        if let data = UserDefaults.standard.data(forKey: selectionKey),
           let saved = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            setShields(saved)
        }
        store.webContent.blockedByFilter = .auto()
        store.application.denyAppRemoval = UserDefaults.standard.bool(forKey: removalKey) ? true : nil
    }

    static func setShields(_ value: FamilyActivitySelection) {
        let apps = value.applicationTokens
        let domains = value.webDomainTokens
        let categories = value.categoryTokens
        store.shield.applications = apps.isEmpty ? nil : apps
        store.shield.webDomains = domains.isEmpty ? nil : domains
        store.shield.applicationCategories = categories.isEmpty ? nil : .specific(categories)
        store.shield.webDomainCategories = categories.isEmpty ? nil : .specific(categories)
    }
}

struct ScreenTimeProtection: View {
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var authorization = AuthorizationCenter.shared
    @AppStorage(ScreenTimePolicy.selectionKey) private var saved = Data()
    @State private var selection = FamilyActivitySelection()
    @State private var choosing = false
    @State private var error = ""
    @AppStorage(ScreenTimePolicy.removalKey) private var preventRemoval = false
    private let store = ScreenTimePolicy.store

    var body: some View {
        Section {
            if authorization.authorizationStatus.permitsProtection {
                Label("Apple’s adult website filter is enabled", systemImage: "checkmark.shield")
                Toggle("Prevent deleting any app", isOn: $preventRemoval)
                    .onChange(of: preventRemoval) { _, enabled in
                        store.application.denyAppRemoval = enabled ? true : nil
                    }
                Text("This affects every app on this iPhone. Turn it off here to allow app deletion again.")
                    .font(.footnote)
                Button("Choose apps and websites") { choosing = true }
                if !saved.isEmpty {
                    Button("Clear shield selections", role: .destructive) {
                        apply(FamilyActivitySelection())
                    }
                }
            } else {
                Button("Enable Screen Time shield") {
                    Task {
                        do {
                            try await authorization.requestAuthorization(for: .individual)
                            ScreenTimePolicy.restore()
                            error = ""
                            choosing = true
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
            DisclosureGroup("Set a Screen Time passcode with a partner") {
                PartnerPasscodeSteps()
            }
            if !error.isEmpty { Text(error).font(.footnote) }
        } header: {
            Text("App and website shield")
        } footer: {
            Text("Enabling Screen Time turns on Apple’s adult website filter. Selected apps and websites open a Logos pause screen. DNS filtering runs separately.")
        }
        .familyActivityPicker(isPresented: $choosing, selection: $selection)
        .onChange(of: selection) { _, value in
            if authorization.authorizationStatus.permitsProtection { apply(value) }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            if authorization.authorizationStatus.permitsProtection,
               let restored = try? JSONDecoder().decode(FamilyActivitySelection.self, from: saved) {
                selection = restored
            } else if authorization.authorizationStatus == .denied {
                apply(FamilyActivitySelection())
            }
        }
    }

    private func apply(_ value: FamilyActivitySelection) {
        selection = value
        let apps = value.applicationTokens
        let domains = value.webDomainTokens
        let categories = value.categoryTokens
        ScreenTimePolicy.setShields(value)
        saved = apps.isEmpty && domains.isEmpty && categories.isEmpty ? Data() : (try? JSONEncoder().encode(value)) ?? Data()
    }
}

struct PartnerPasscodeSteps: View {
    var body: some View {
        Text("Together, open Settings → Screen Time. Turn on App & Website Activity if prompted.")
        Text("For a filter controlled by the passcode, turn on Content & Privacy Restrictions. Under App Store, Media, Web & Games (Content Restrictions on older versions), open Web Content and select Limit Adult Websites.")
        Text("Choose Lock Screen Time Settings (under Passcode & Management on some versions). Ask your partner to enter and confirm a separate four-digit code and keep it for you.")
        Text("Agree on how to recover access. Apple Account recovery can reset this passcode. The code protects Apple’s Screen Time settings. Individual Logos authorization can still be revoked.")
    }
}

struct BackupFilterGuide: View {
    @AppStorage("backup.webConfirmed") private var webConfirmed = false
    @AppStorage("backup.codeConfirmed") private var codeConfirmed = false

    var body: some View {
        List {
            Section {
                Text("Apple’s built-in website filter works separately from Logos DNS. A trusted person can keep the Screen Time passcode so changing the filter takes their help.")
                ShareLink(item: "Could we set up Screen Time together on my iPhone? I’d like you to keep the Screen Time passcode and check in with me tonight.") {
                    Label("Ask someone to help", systemImage: "square.and.arrow.up")
                }
            }
            Section("1 · Your turn") {
                Text("In Settings → Screen Time, turn on App & Website Activity and Content & Privacy Restrictions. Open App Store, Media, Web & Games → Web Content and choose Limit Adult Websites.")
                Toggle("I turned on Limit Adult Websites", isOn: $webConfirmed)
            }
            Section("2 · Pass the phone to your partner") {
                Text("Partner, agree on how to recover access first. In Screen Time, choose Lock Screen Time Settings under Passcode & Management. Enter and confirm a separate code and keep it safe. If a code already exists, change it together.")
                Text("Apple Account recovery can reset the code. Logos never asks for it.")
                Toggle("My partner keeps the code", isOn: $codeConfirmed)
            }
            Section("3 · Check together") {
                Text("Open Web Content again and check that changing the restriction requires the code. Update the switches above if anything changes. These are your own confirmations on this phone.")
                Text("The code doesn’t lock DNS or prevent revoking Logos access. You can both opt in to protection alerts for the reporting phone.")
                NavigationLink("Accountability partner") { PartnerInformation() }
            }
        }.navigationTitle("Backup filter").navigationBarTitleDisplayMode(.inline)
    }
}
