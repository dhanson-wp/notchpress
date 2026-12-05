import Foundation
import NPCore
import Security

/// Where site credentials and AI API keys live. Keys for sites come from `Site.credentialKey`.
public protocol CredentialStore: Sendable {
    func save(_ credential: SiteCredential, for key: String) throws
    func load(for key: String) throws -> SiteCredential?
    func delete(for key: String) throws

    /// Plain string secrets, such as an AI provider's API key.
    func saveSecret(_ secret: String, for key: String) throws
    func loadSecret(for key: String) throws -> String?
    func deleteSecret(for key: String) throws
}

/// How a `SiteCredential` is stored as bytes. Internal so the format can change.
struct StoredCredential: Codable {
    var type: String
    var token: String?
    var username: String?
    var password: String?

    init(_ credential: SiteCredential) {
        switch credential {
        case .bearer(let token):
            type = "bearer"; self.token = token
        case .applicationPassword(let username, let password):
            type = "applicationPassword"; self.username = username; self.password = password
        }
    }

    var credential: SiteCredential? {
        switch type {
        case "bearer": token.map { .bearer(token: $0) }
        case "applicationPassword":
            if let username, let password { .applicationPassword(username: username, password: password) } else { nil }
        default: nil
        }
    }

    static func encode(_ credential: SiteCredential) throws -> Data {
        try JSONEncoder().encode(StoredCredential(credential))
    }

    static func decode(_ data: Data) -> SiteCredential? {
        (try? JSONDecoder().decode(StoredCredential.self, from: data))?.credential
    }
}

/// Account names for string secrets live in their own namespace so they never collide with site keys.
enum SecretKey {
    static func account(_ key: String) -> String { "secret:\(key)" }
}

// MARK: - In memory

/// Keeps everything in memory. For tests and SwiftUI previews.
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: [String: SiteCredential] = [:]
    private var secrets: [String: String] = [:]

    public init(credentials: [String: SiteCredential] = [:], secrets: [String: String] = [:]) {
        self.credentials = credentials
        self.secrets = secrets
    }

    public func save(_ credential: SiteCredential, for key: String) throws {
        lock.withLock { credentials[key] = credential }
    }
    public func load(for key: String) throws -> SiteCredential? {
        lock.withLock { credentials[key] }
    }
    public func delete(for key: String) throws {
        lock.withLock { _ = credentials.removeValue(forKey: key) }
    }
    public func saveSecret(_ secret: String, for key: String) throws {
        lock.withLock { secrets[key] = secret }
    }
    public func loadSecret(for key: String) throws -> String? {
        lock.withLock { secrets[key] }
    }
    public func deleteSecret(for key: String) throws {
        lock.withLock { _ = secrets.removeValue(forKey: key) }
    }
}

// MARK: - Keychain

/// Stores secrets as generic password items in the login Keychain.
///
/// Items are readable after first unlock and never sync through iCloud Keychain.
public struct KeychainCredentialStore: CredentialStore {
    public static let defaultService = "com.derekhanson.notchpress"

    public let service: String

    /// - Parameter service: The Keychain service name. Tests pass a throwaway one.
    public init(service: String = KeychainCredentialStore.defaultService) {
        self.service = service
    }

    public func save(_ credential: SiteCredential, for key: String) throws {
        try write(StoredCredential.encode(credential), account: key)
    }

    public func load(for key: String) throws -> SiteCredential? {
        guard let data = try read(account: key) else { return nil }
        guard let credential = StoredCredential.decode(data) else { throw AuthError.unexpectedResponse }
        return credential
    }

    public func delete(for key: String) throws {
        try remove(account: key)
    }

    public func saveSecret(_ secret: String, for key: String) throws {
        try write(Data(secret.utf8), account: SecretKey.account(key))
    }

    public func loadSecret(for key: String) throws -> String? {
        guard let data = try read(account: SecretKey.account(key)) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func deleteSecret(for key: String) throws {
        try remove(account: SecretKey.account(key))
    }

    /// Removes every item this store's service owns. Used by "Sign out of everything" and test cleanup.
    public func deleteAll() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AuthError.keychain(status: status) }
    }

    // MARK: Private

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }

    private func write(_ data: Data, account: String) throws {
        let query = baseQuery(account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(attributes) { _, new in new }
            add[kSecAttrLabel as String] = "NotchPress"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AuthError.keychain(status: status) }
    }

    private func read(account: String) throws -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw AuthError.keychain(status: status) }
        return result as? Data
    }

    private func remove(account: String) throws {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AuthError.keychain(status: status) }
    }
}
