import UserNotifications
import CoreText
import SwiftUI
import NetworkExtension
import FamilyControls

@main
struct PilotApp: App {
    init() {
        #if DEBUG
        do { try ReaderAccount.applyRequestedLocalRefresh() }
        catch { print("Local refresh pending: " + error.localizedDescription) }
        #endif
        UNUserNotificationCenter.current().delegate = CheckInNotifications.shared
        ProtectionCheckIn.register()
        for (name, ext) in [("Urbanist-SemiBold","ttf"), ("Satoshi-Regular","otf")] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        if let font = UIFont(name: "Urbanist-SemiBold", size: 34) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: font)]
        }
    }
    var body: some Scene { WindowGroup { PilotHome() } }
}

struct ProtectionView: View {
    @EnvironmentObject private var account: ReaderAccount
    @State private var syncStatus = ""
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var authorization = AuthorizationCenter.shared
    @State private var readError: String?
    @State private var showFilterSettings = false
    @State private var profileName = "Logos"
    @State private var installed = false
    @State private var enabled = false
    @State private var activeURL: URL?
    @State private var known = false
    @State private var busy = false
    @AppStorage("lastDNSCheck") private var result = ""
    @State private var checkedThisSession = false
    @State private var confirmRemoval = false
    @AppStorage("backup.webConfirmed") private var webConfirmed = false
    @AppStorage("backup.codeConfirmed") private var codeConfirmed = false
    @AppStorage(ScreenTimePolicy.selectionKey) private var selections = Data()
    private let manager = NEDNSSettingsManager.shared()

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Website filter", systemImage: "globe").font(.subheadline).foregroundStyle(PilotTheme.lilac)
                    Text(filterTitle).font(PilotTheme.prompt).accessibilityAddTraits(.isHeader)
                    Text(filterDetail).font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityIdentifier(isFamilies ? "familiesFilterNotice" : "filterDetail")
                }
                .padding(.vertical, 8)
                primaryAction
                if let issue = account.protectionIssue { Text(issue).font(.footnote) }
                if checkedThisSession && !result.isEmpty { checkResult }
                if checkedThisSession && !result.isEmpty && !syncStatus.isEmpty { Text(syncStatus).font(.footnote) }
            }.listRowBackground(PilotTheme.card)
            Section {
                NavigationLink {
                    List { ScreenTimeProtection() }
                        .navigationTitle("App and website shield")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("App and website shield")
                        Text(authorization.authorizationStatus.permitsProtection ? "Screen Time enabled" : "Set up Screen Time")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.accessibilityIdentifier("shieldSettings")
                NavigationLink {
                    BackupFilterGuide()
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Set up a backup filter")
                        Text("Keep filtering when DNS is off with a Screen Time passcode held by someone you trust.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.accessibilityIdentifier("backupFilter")
                NavigationLink {
                    PartnerInformation()
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Accountability partner")
                        Text("Manage protection alerts and weekly reports").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.accessibilityLabel("Accountability partner")
                if canCheck || !known {
                    Button("Website filter settings") { showFilterSettings = true }
                }
            }.listRowBackground(PilotTheme.card)
            Section("Protection health") {
                LabeledContent("DNS filter", value: dnsHealth)
                LabeledContent("Screen Time access", value: authorization.authorizationStatus.permitsProtection ? "Allowed" : "Off")
                LabeledContent("App and site shields", value: authorization.authorizationStatus.permitsProtection && !selections.isEmpty ? "Configured" : "Off")
                LabeledContent("Backup web filter", value: webConfirmed ? "You confirmed" : "Unconfirmed")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Backup web filter")
                    .accessibilityValue(webConfirmed ? "You confirmed" : "Unconfirmed")
                    .accessibilityIdentifier("backupStatus")
                LabeledContent("Partner passcode", value: codeConfirmed ? "You confirmed" : "Unconfirmed")
                Text("Logos can check DNS settings and Screen Time access. Only you and your partner can confirm Apple’s web restriction and passcode.").font(.footnote)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PilotTheme.canvas)
        .disabled(busy)
        .overlay { if busy { ProgressView("Checking…").padding().background(.regularMaterial, in: Capsule()) } }
        .screenTitle("Protection")
        .navigationDestination(isPresented: $showFilterSettings) { filterSettings }
        .task(id: phase) { if phase == .active { await refresh() } }
    }

    private var dnsHealth: String {
        #if targetEnvironment(simulator)
        return "Unavailable"
        #else
        guard known else { return readError == nil ? "Checking…" : "Unknown" }
        guard installed && enabled else { return "Off" }
        return isFamilies ? "Families on" : "On"
        #endif
    }

    private var isFamilies: Bool { enabled && activeURL?.host?.lowercased() == "family.cloudflare-dns.com" }
    private var canCheck: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        known && installed && enabled
        #endif
    }
    private var filterTitle: String {
        #if targetEnvironment(simulator)
        return "Connection check"
        #else
        guard known else { return readError == nil ? "Checking status…" : "Status unavailable" }
        if !installed { return "Filter is off" }
        return enabled ? "Filter is enabled" : "Logos DNS is off"
        #endif
    }
    private var filterDetail: String {
        #if targetEnvironment(simulator)
        return "Test this connection here. Turn on website filtering on an iPhone."
        #else
        guard known else { return readError == nil ? "Reading your iPhone’s DNS settings." : "Logos couldn’t read your iPhone’s DNS settings." }
        guard installed else { return "Set up the filter to block adult websites on this iPhone." }
        guard enabled else { return "Select Logos in your iPhone’s DNS settings to finish setup." }
        if isFamilies { return "Cloudflare for Families is selected. Blocks stay out of partner reports." }
        if let resolver = account.resolverURL, activeURL == resolver {
            return "Logos DNS is selected. Eligible blocks can count in agreed partner reports."
        }
        return "This iPhone has selected the Logos DNS profile. Run a check to test this connection."
        #endif
    }

    @ViewBuilder private var primaryAction: some View {
        if canCheck { checkButton }
        else if !known {
            Button("Check status again") { Task { await refresh() } }
        } else {
            Button(installed ? "Finish setup" : "Set up website filter") { showFilterSettings = true }
        }
    }

    private var checkResult: some View {
        Text(result).font(.footnote)
            .accessibilityIdentifier(checkedThisSession ? "currentDNSCheck" : "savedDNSCheck")
    }

    private var filterSettings: some View {
        List {
            #if !targetEnvironment(simulator)
            Section("DNS configuration") {
                if let readError { Text(readError).font(.footnote) }
                if !known {
                    Button("Check configuration again") { Task { await refresh() } }
                } else {
                    if installed && !enabled {
                        Text("Open Settings → General → VPN & Device Management → DNS. Select " + profileName + ", then return here.")
                        Button("Check selection") { Task { await refresh() } }
                    }
                    if let url = account.resolverURL, activeURL != url {
                        Text("Logos DNS filters adult websites and can share grouped blocks under your partner agreement.")
                        Button("Use Logos DNS on this iPhone") { changeConfiguration(remove: false, resolver: url) }
                    }
                    if !installed || activeURL?.host?.lowercased() != "family.cloudflare-dns.com" {
                        Text("Cloudflare for Families receives DNS requests and filters adult and malware domains. Its blocks stay out of partner reports.")
                        Button(installed ? "Switch to family filter" : "Install family filter") { changeConfiguration(remove: false) }
                    }
                    if installed {
                        if enabled {
                            Button("Refresh status") { Task { await refresh() } }
                        }
                        Button("Remove configuration", role: .destructive) { confirmRemoval = true }
                    }
                }
            }
            #endif
            Section("Connection check") {
                checkButton
                if !result.isEmpty { checkResult }
            }
            Section("Account") {
                if account.email == nil {
                    NavigationLink("Dashboard connection") { DashboardConnection() }
                } else {
                    Button("Reconnect this iPhone") {
                        Task {
                            do {
                                busy = true
                                defer { busy = false }
                                _ = try await account.connectPhone(reconnect: true)
                                #if !targetEnvironment(simulator)
                                if UserDefaults.standard.bool(forKey: "logos.accountDNSInstalled") {
                                    guard let resolver = account.resolverURL else { throw URLError(.badURL) }
                                    try await installAccountDNS(resolver)
                                }
                                #endif
                                await refresh()
                                syncStatus = "Connected to your account."
                            }
                            catch { syncStatus = error.localizedDescription }
                        }
                    }
                }
            }
            if !syncStatus.isEmpty { Text(syncStatus).font(.footnote) }
            Section {
                DisclosureGroup("Coverage and troubleshooting") {
                    Text("Run the check again after switching between Wi-Fi and cellular. Cached DNS answers can linger. A VPN, Private Relay or an app’s own resolver may affect coverage.")
                    Text("Safari may show a connection error for a blocked HTTPS site. To restore your previous resolver, select Automatic in DNS settings.")
                }
            }
        }
        .navigationTitle("Website filter settings")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy)
        .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .task(id: phase) { if phase == .active { await refresh() } }
        .confirmationDialog("Remove Logos DNS settings?", isPresented: $confirmRemoval) {
            Button("Remove configuration", role: .destructive) { changeConfiguration(remove: true) }
        }
    }

    private var checkButton: some View {
        Button(account.email == nil ? "Test website filter" : "Test and save result") {
            busy = true
            syncStatus = ""
            Task {
                let identity = account.owner
                checkedThisSession = false
                let outcome = await Task.detached { ResolverProbe.run() }.value
                result = Date.now.formatted(date: .abbreviated, time: .shortened) + " · " + outcome.rawValue
                checkedThisSession = true
                if account.email != nil, account.owner == identity {
                    do { try await account.saveDeviceCheck(outcome); syncStatus = "Check saved to your account." }
                    catch {
                        syncStatus = error.localizedDescription
                    }
                }
                busy = false
            }
        }
    }

    @MainActor private func refresh() async {
        #if targetEnvironment(simulator)
        known = true
        #else
        do {
            try await manager.loadFromPreferences()
            profileName = manager.localizedDescription ?? "Logos"
            activeURL = (manager.dnsSettings as? NEDNSOverHTTPSSettings)?.serverURL
            installed = manager.dnsSettings != nil
            known = true
            enabled = manager.isEnabled
            readError = nil
        } catch {
            known = false
            readError = error.localizedDescription
        }
        #endif
    }

    static func familiesDNS() -> NEDNSOverHTTPSSettings {
        let dns = NEDNSOverHTTPSSettings(servers: ["1.1.1.3", "1.0.0.3", "2606:4700:4700::1113", "2606:4700:4700::1003"])
        dns.serverURL = URL(string: "https://family.cloudflare-dns.com/dns-query")
        return dns
    }

    @MainActor private func installAccountDNS(_ resolver: URL) async throws {
        try await manager.loadFromPreferences()
        guard resolver.scheme == "https", let host = resolver.host, account.resolverURL == resolver else { throw URLError(.badURL) }
        let servers = await Task.detached { Array(ResolverProbe.addresses(for: host)) }.value
        guard !servers.isEmpty else { throw URLError(.cannotFindHost) }
        // The system resolver needs a trusted certificate independently of the app's Debug API pin.
        try await ResolverProbe.verifyEndpoint(resolver)
        guard account.resolverURL == resolver else { throw CancellationError() }
        let dns = NEDNSOverHTTPSSettings(servers: servers)
        dns.serverURL = resolver
        manager.dnsSettings = dns
        manager.localizedDescription = "Logos"
        manager.onDemandRules = nil
        try await manager.saveToPreferences()
    }

    @MainActor private func changeConfiguration(remove: Bool, resolver: URL? = nil) {
        busy = true
        syncStatus = ""
        Task {
            defer { busy = false }
            do {
                try await manager.loadFromPreferences()
                if remove {
                    try await manager.removeFromPreferences()
                } else {
                    if let resolver {
                        try await installAccountDNS(resolver)
                    } else {
                        manager.dnsSettings = Self.familiesDNS()
                        manager.localizedDescription = "Logos"
                        manager.onDemandRules = nil
                        try await manager.saveToPreferences()
                    }
                }
                UserDefaults.standard.set(!remove && resolver != nil, forKey: "logos.accountDNSInstalled")
                result = ""
                await refresh()
                await ProtectionCheckIn.report()
            } catch {
                await refresh()
                syncStatus = "Couldn’t update DNS. " + error.localizedDescription
            }
        }
    }
}
