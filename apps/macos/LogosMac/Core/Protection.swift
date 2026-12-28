import AppKit
import Foundation
import NetworkExtension
import Observation
import Security

/// Whole-Mac website filtering through encrypted DNS, matching the iPhone app.
///
/// Logos DNS (a per-device resolver from the account) can count eligible blocks in agreed partner reports.
/// Cloudflare for Families is the private fallback for guests and after sign-out.
/// Needs the DNS Settings network extension entitlement, which only a team-signed build carries.
@MainActor @Observable final class Protection {
    enum Status: Equatable {
        case unknown, off, awaitingApproval, families, logos, other
    }

    private(set) var status = Status.unknown
    private(set) var readError: String?
    private(set) var busy = false
    private(set) var resolverURL: URL?
    private(set) var deviceIssue: String?
    private(set) var lastCheck: String? = UserDefaults.standard.string(forKey: Keys.lastCheck)
    var message: String?

    private let account: Account
    private var manager: NEDNSSettingsManager { .shared() }
    private static let familiesHost = "family.cloudflare-dns.com"
    private enum Keys {
        static let lastCheck = "protection.lastCheck"
        static let accountDNS = "protection.accountDNSInstalled"
    }

    init(account: Account) { self.account = account }

    var isFiltering: Bool { status == .families || status == .logos || status == .other }
    /// False when this build isn't signed with the DNS Settings entitlement, so the screen can explain
    /// instead of offering buttons that would fail.
    let supported: Bool = {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.networking.networkextension" as CFString, nil)
        else { return false }
        return (value as? [String])?.contains("dns-settings") == true
    }()

    // MARK: Reading the system configuration

    func refresh() async {
        guard supported else { status = .unknown; return }
        do {
            try await manager.loadFromPreferences()
            readError = nil
            guard let settings = manager.dnsSettings else { status = .off; return }
            guard manager.isEnabled else { status = .awaitingApproval; return }
            let url = (settings as? NEDNSOverHTTPSSettings)?.serverURL
            if url?.host?.lowercased() == Self.familiesHost { status = .families }
            else if let url, url == resolverURL { status = .logos }
            else { status = .other }
        } catch {
            status = .unknown
            readError = "Logos couldn’t read this Mac’s DNS settings. " + error.localizedDescription
        }
    }

    // MARK: Changing it

    func useFamilies() async {
        await change { try await self.save(Self.familiesDNS(), accountDNS: false) }
    }

    func useLogosDNS() async {
        await change {
            if self.resolverURL == nil { try await self.connect() }
            try await self.installAccountDNS()
        }
    }

    private func installAccountDNS() async throws {
        guard let resolver = resolverURL else {
            throw APIError(message: "Your account didn’t return a Logos DNS address for this Mac.")
        }
        let settings = try await logosDNS(resolver)
        try await save(settings, accountDNS: true)
    }

    func remove() async {
        await change {
            try await self.manager.loadFromPreferences()
            try await self.manager.removeFromPreferences()
            UserDefaults.standard.set(false, forKey: Keys.accountDNS)
        }
    }

    /// After sign-out or an account switch, a per-account resolver must not keep running under another identity.
    func accountChanged() async {
        resolverURL = nil
        deviceIssue = nil
        guard supported, UserDefaults.standard.bool(forKey: Keys.accountDNS) else { await refresh(); return }
        do {
            try await manager.loadFromPreferences()
            if manager.dnsSettings != nil { try await save(Self.familiesDNS(), accountDNS: false) }
            UserDefaults.standard.set(false, forKey: Keys.accountDNS)
        } catch {
            message = "Couldn’t switch this Mac to the family filter. Open Protection to try again."
        }
        await refresh()
    }

    func openNetworkSettings() {
        let urls = ["x-apple.systempreferences:com.apple.Network-Settings.extension",
                    "x-apple.systempreferences:com.apple.preference.network"]
        for raw in urls { if let url = URL(string: raw), NSWorkspace.shared.open(url) { return } }
    }

    private func change(_ work: @escaping () async throws -> Void) async {
        busy = true
        message = nil
        defer { busy = false }
        do { try await work() }
        catch is CancellationError {}
        catch { message = "Couldn’t update DNS. " + error.localizedDescription }
        await refresh()
    }

    private func save(_ settings: NEDNSSettings, accountDNS: Bool) async throws {
        try await manager.loadFromPreferences()
        if accountDNS {
            guard let resolverURL, (settings as? NEDNSOverHTTPSSettings)?.serverURL == resolverURL else {
                throw CancellationError()
            }
        }
        manager.dnsSettings = settings
        manager.localizedDescription = "Logos"
        manager.onDemandRules = nil
        try await manager.saveToPreferences()
        UserDefaults.standard.set(accountDNS, forKey: Keys.accountDNS)
    }

    static func familiesDNS() -> NEDNSOverHTTPSSettings {
        let dns = NEDNSOverHTTPSSettings(servers: ["1.1.1.3", "1.0.0.3", "2606:4700:4700::1113", "2606:4700:4700::1003"])
        dns.serverURL = URL(string: "https://\(familiesHost)/dns-query")
        return dns
    }

    private func logosDNS(_ resolver: URL) async throws -> NEDNSOverHTTPSSettings {
        guard resolver.scheme == "https", let host = resolver.host else { throw URLError(.badURL) }
        let servers = await Task.detached { Array(ResolverProbe.addresses(for: host)) }.value
        guard !servers.isEmpty else { throw URLError(.cannotFindHost) }
        // Confirm the resolver answers before replacing a working configuration.
        try await ResolverProbe.verifyEndpoint(resolver)
        guard resolver == resolverURL else { throw CancellationError() }
        let dns = NEDNSOverHTTPSSettings(servers: servers)
        dns.serverURL = resolver
        return dns
    }

    // MARK: Account device

    private var installationKey: String {
        "protection.installation." + (APIConfiguration.origin?.absoluteString ?? "") + "." + (account.session?.user.id ?? "guest")
    }

    private func installationID() -> String {
        if let value = UserDefaults.standard.string(forKey: installationKey) { return value }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: installationKey)
        return id
    }

    /// Registers this Mac under the account (it appears as "Mac" in Devices) and fetches its Logos DNS address.
    func connect(reconnect: Bool = false) async throws {
        guard account.isSignedIn else { throw APIError.signInRequired }
        let connectedKey = installationKey + ".connected"
        let identity = account.session?.user.id
        struct Connected: Decodable { let id: String; let resolverURL: URL? }
        let body: [String: Any] = ["installation": installationID(), "platform": "mac",
                                   "create": reconnect || !UserDefaults.standard.bool(forKey: connectedKey)]
        let data: Data
        do { data = try await account.perform("account/devices/connect", method: "POST", body: body, personal: true) }
        catch let error as APIError where error.status == 404 {
            resolverURL = nil
            deviceIssue = "This Mac was disconnected from your account. Filtering continues privately. Reconnect it to count toward partner reports."
            throw error
        }
        guard identity == account.session?.user.id else { throw CancellationError() }
        let device = try JSONDecoder().decode(Connected.self, from: data)
        if let url = device.resolverURL, url.scheme == "https", url.host != nil { resolverURL = url } else { resolverURL = nil }
        deviceIssue = nil
        UserDefaults.standard.set(true, forKey: connectedKey)
    }

    func reconnect() async {
        await change {
            try await self.connect(reconnect: true)
            guard self.supported, UserDefaults.standard.bool(forKey: Keys.accountDNS) else { return }
            try await self.manager.loadFromPreferences()
            guard let installed = self.manager.dnsSettings as? NEDNSOverHTTPSSettings,
                  let url = installed.serverURL, url.host?.lowercased() != Self.familiesHost,
                  url != self.resolverURL else { return }
            try await self.installAccountDNS()
        }
    }

    // MARK: Connection check

    func runCheck() async {
        busy = true
        message = nil
        defer { busy = false }
        let outcome = await Task.detached { ResolverProbe.run() }.value
        let line = Date.now.formatted(date: .abbreviated, time: .shortened) + " · " + outcome.rawValue
        lastCheck = line
        UserDefaults.standard.set(line, forKey: Keys.lastCheck)
        guard account.isSignedIn else { return }
        do {
            try await connect()
            let value: String
            switch outcome { case .blocked: value = "blocked"; case .open: value = "open"; case .unknown: value = "unknown" }
            _ = try await account.perform("account/devices/check", method: "POST",
                                          body: ["installation": installationID(), "outcome": value], personal: true)
            message = "Check saved to your account."
        } catch is CancellationError {
        } catch { message = error.localizedDescription }
    }
}
