import BackgroundTasks
import FamilyControls
import NetworkExtension
import Security

@MainActor
enum ProtectionCheckIn {
    private static let identifier = "org.logosgye.filterpilot.protection-refresh"
    private static let activeKey = "logos.protection.monitoredInstallation"
    private static var active: String? { UserDefaults.standard.string(forKey: activeKey) }
    private static var reporting = false
    private static var reportAgain = false

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            Task { @MainActor in
                schedule()
                let work = Task { await report() }
                task.expirationHandler = { work.cancel() }
                let success = await work.value
                task.setTaskCompleted(success: success && !work.isCancelled)
            }
        }
    }

    static func schedule() {
        guard active != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func activate(_ installation: String) {
        UserDefaults.standard.set(installation, forKey: activeKey)
        schedule()
    }

    static func stop() {
        UserDefaults.standard.removeObject(forKey: activeKey)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }

    // Background refresh can only read this installation's write-only reporting credential.
    static func token(for installation: String, create: Bool) throws -> String? {
        let key: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: identifier, kSecAttrAccount as String: installation]
        var value: CFTypeRef?
        let lookup = key.merging([kSecReturnData as String: true]) { _, new in new }
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecSuccess, let data = value as? Data {
            return String(data: data, encoding: .utf8)
        }
        guard status == errSecItemNotFound else { throw ReaderError(message: "Unlock this iPhone and try again.") }
        guard create else { return nil }
        let credential = UUID().uuidString.lowercased()
        let entry = key.merging([kSecValueData as String: Data(credential.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { _, new in new }
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else {
            throw ReaderError(message: "Could not save protection check-in settings.")
        }
        return credential
    }

    static func forgetToken(for installation: String) throws {
        let key: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: identifier, kSecAttrAccount as String: installation]
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ReaderError(message: "Could not clear protection check-in settings.")
        }
    }

    @discardableResult static func report() async -> Bool {
        guard !reporting else { reportAgain = true; return false }
        reporting = true
        defer { reporting = false }
        var success: Bool
        repeat {
            reportAgain = false
            success = await sendIfAgreed()
        } while reportAgain && !Task.isCancelled
        return success
    }

    private static func sendIfAgreed() async -> Bool {
        guard let installation = active else { return true }
        guard let token = try? token(for: installation, create: false),
              let url = ReaderAccount.apiOrigin?.appendingPathComponent("api/device/protection") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        struct Permission: Decodable { let enrolled: Bool; let active: Bool }
        guard let (data, response) = try? await ReaderTransport.session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let permission = try? JSONDecoder().decode(Permission.self, from: data),
              active == installation else { return false }
        if !permission.enrolled { stop(); return true }
        guard permission.active else { return true }
        #if !targetEnvironment(simulator)
        let manager = NEDNSSettingsManager.shared()
        guard (try? await manager.loadFromPreferences()) != nil, active == installation, !Task.isCancelled else { return false }
        let on = manager.isEnabled && manager.dnsSettings != nil && AuthorizationCenter.shared.authorizationStatus.permitsProtection
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["status": on ? "on" : "off"])
        guard let (_, saved) = try? await ReaderTransport.session.data(for: request),
              let http = saved as? HTTPURLResponse else { return false }
        return (200..<300).contains(http.statusCode)
        #else
        return false
        #endif
    }
}
