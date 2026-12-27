import Foundation
import Observation
import Security

struct APIError: LocalizedError, Equatable {
    let message: String
    var status = 0
    var errorDescription: String? { message }

    static let signInRequired = APIError(message: "Sign in to your Logos account to use this.", status: 401)
    static let unconfigured = APIError(message: "This build has no Logos API address. Set LOGOS_READER_API.")
}

enum APIConfiguration {
    /// Release builds accept only HTTPS. Debug builds also accept the local API over HTTP on the loopback address.
    static let origin: URL? = {
        guard let raw = (Bundle.main.object(forInfoDictionaryKey: "ReaderAPIOrigin") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw), let host = url.host?.lowercased() else { return nil }
        if url.scheme == "https" { return url }
        #if DEBUG
        if url.scheme == "http", ["127.0.0.1", "localhost", "::1"].contains(host) { return url }
        #endif
        return nil
    }()
}

struct StoredSession: Codable, Equatable {
    struct User: Codable, Equatable { let id: String; let email: String }
    let access_token: String
    let expires_at: TimeInterval
    let user: User
    var isValid: Bool { expires_at > Date.now.timeIntervalSince1970 }
}

/// Keeps the bearer session in the Keychain. Signed builds use the data protection keychain;
/// unsigned local builds lack the entitlement for it and fall back to the login keychain.
enum SessionKeychain {
    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "org.logosgye.mac.session." + (APIConfiguration.origin?.absoluteString ?? "unconfigured"),
         kSecAttrAccount as String: "session"]
    }
    private static func query(protected: Bool) -> [String: Any] {
        var query = base
        if protected { query[kSecUseDataProtectionKeychain as String] = true }
        return query
    }

    static func load() -> StoredSession? {
        for protected in [true, false] {
            var query = query(protected: protected)
            query[kSecReturnData as String] = true
            var item: CFTypeRef?
            if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
                return try? JSONDecoder().decode(StoredSession.self, from: data)
            }
        }
        return nil
    }

    static func save(_ session: StoredSession) throws {
        let data = try JSONEncoder().encode(session)
        var lastStatus = errSecSuccess
        for protected in [true, false] {
            let query = query(protected: protected)
            var attributes: [String: Any] = [kSecValueData as String: data]
            if protected { attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly }
            var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound { status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil) }
            if status == errSecSuccess { return }
            lastStatus = status
            // Only fall back when the data protection keychain is unavailable to this (unsigned) build.
            guard protected, status == errSecMissingEntitlement else { break }
        }
        throw APIError(message: "Logos couldn’t store your session in the Keychain (\(lastStatus)).")
    }

    static func clear() {
        for protected in [true, false] { SecItemDelete(query(protected: protected) as CFDictionary) }
    }
}

@MainActor @Observable final class Account {
    private(set) var session: StoredSession?
    private var challenge: String?
    /// Called after sign-in, sign-out or an expired session so stores can reload or forget personal data.
    @ObservationIgnored var onChange: (() -> Void)?

    var isSignedIn: Bool { session?.isValid == true }
    var email: String? { session?.user.email }

    private let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        return URLSession(configuration: configuration)
    }()

    init() {
        #if DEBUG
        // Debug builds only: `-LogosDebugAccessToken logos_…` uses a minted local session for this launch
        // without touching the Keychain (unsigned rebuilds get a new code hash, so Keychain reads prompt).
        if let token = UserDefaults.standard.string(forKey: "LogosDebugAccessToken"), !token.isEmpty {
            session = StoredSession(access_token: token, expires_at: Date.now.timeIntervalSince1970 + 3600,
                                    user: .init(id: "debug", email: UserDefaults.standard.string(forKey: "LogosDebugEmail") ?? "debug@localhost"))
            return
        }
        #endif
        if let cached = SessionKeychain.load(), cached.isValid { session = cached }
    }

    // MARK: Transport

    /// Backs `StudyAPI.Transport`: performs `/api/<path>` and returns the body of a 2xx response.
    func perform(_ path: String, method: String, body: [String: Any]?, personal: Bool) async throws -> Data {
        guard let base = APIConfiguration.origin, let url = URL(string: "/api/" + path, relativeTo: base)?.absoluteURL else {
            throw APIError.unconfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        var token: String?
        if personal {
            guard let current = session, current.isValid else {
                if session != nil { expire() }
                throw APIError.signInRequired
            }
            token = current.access_token
            request.setValue("Bearer " + current.access_token, forHTTPHeaderField: "Authorization")
        }
        if let body {
            // The API rejects POST, PUT and PATCH bodies without this header.
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await urlSession.data(for: request) }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as URLError {
            throw APIError(message: error.code == .notConnectedToInternet
                ? "You’re offline. Check your connection and try again."
                : "Logos couldn’t reach the server. Try again in a moment.")
        }
        // A personal reply that arrives after sign-out or an account switch belongs to the old account.
        if let token, token != session?.access_token { throw CancellationError() }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401, token != nil { expire() }
            let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            var message = info?["message"] as? String
            if message == nil, let list = info?["message"] as? [String] { message = list.joined(separator: " ") }
            throw APIError(message: status == 401 && personal ? "Your session ended. Sign in again." : message ?? "Something went wrong (\(status)). Try again.",
                           status: status)
        }
        return data
    }

    var study: StudyAPI {
        StudyAPI { [weak self] path, method, body, personal in
            guard let self else { throw CancellationError() }
            return try await self.perform(path, method: method, body: body, personal: personal)
        }
    }

    // MARK: Email sign-in

    func sendCode(to email: String) async throws {
        struct Challenge: Decodable { let challenge: String }
        let data = try await perform("auth/otp", method: "POST", body: ["email": email], personal: false)
        challenge = try JSONDecoder().decode(Challenge.self, from: data).challenge
    }

    func verify(email: String, code: String) async throws {
        guard let challenge else { throw APIError(message: "Request a new code first.") }
        let data = try await perform("auth/verify", method: "POST",
                                     body: ["email": email, "token": code, "challenge": challenge], personal: false)
        let result = try JSONDecoder().decode(StoredSession.self, from: data)
        try SessionKeychain.save(result)
        self.challenge = nil
        session = result
        onChange?()
    }

    func signOut() async {
        let token = session?.access_token
        SessionKeychain.clear()
        session = nil
        challenge = nil
        onChange?()
        if let token, let base = APIConfiguration.origin, let url = URL(string: "/api/auth/logout", relativeTo: base) {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            request.httpBody = Data("{}".utf8)
            _ = try? await urlSession.data(for: request)
        }
    }

    private func expire() {
        SessionKeychain.clear()
        session = nil
        onChange?()
    }
}
