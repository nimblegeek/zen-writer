import Foundation
#if canImport(Security)
import Security
#endif

public protocol CredentialStoring: Sendable {
    func set(_ value: String, for key: String) throws
    func get(_ key: String) throws -> String?
    func delete(_ key: String) throws
}

public enum CredentialKey: String, CaseIterable, Sendable {
    case githubToken = "github.token"
    case xAPIKey = "x.apiKey"
    case xAPISecret = "x.apiSecret"
    case xAccessToken = "x.accessToken"
    case xAccessTokenSecret = "x.accessTokenSecret"
    case xOAuth2AccessToken = "x.oauth2AccessToken"
}

public final class MemoryCredentialStore: CredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    public init(_ values: [String: String] = [:]) { self.values = values }

    public func set(_ value: String, for key: String) throws {
        lock.lock(); defer { lock.unlock() }
        values[key] = value
    }

    public func get(_ key: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    public func delete(_ key: String) throws {
        lock.lock(); defer { lock.unlock() }
        values[key] = nil
    }
}

public struct KeychainStore: CredentialStoring, Sendable {
    public let service: String

    public init(service: String = "app.zenwriter.credentials") {
        self.service = service
    }

    public func set(_ value: String, for key: String) throws {
        #if canImport(Security)
        let data = Data(value.utf8)
        let query = baseQuery(for: key)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        if status != errSecItemNotFound { throw keychainError(status) }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw keychainError(addStatus) }
        #else
        throw CloudError.invalid("macOS Keychain is required to store credentials.")
        #endif
    }

    public func get(_ key: String) throws -> String? {
        #if canImport(Security)
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw keychainError(status) }
        guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
            throw CloudError.invalid("The saved credential could not be read.")
        }
        return value
        #else
        throw CloudError.invalid("macOS Keychain is required to store credentials.")
        #endif
    }

    public func delete(_ key: String) throws {
        #if canImport(Security)
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw keychainError(status) }
        #else
        throw CloudError.invalid("macOS Keychain is required to store credentials.")
        #endif
    }

    #if canImport(Security)
    private func baseQuery(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }

    private func keychainError(_ status: OSStatus) -> CloudError {
        .invalid("Keychain error \(status).")
    }
    #endif
}

public enum CredentialVault {
    public static func save(_ value: String, key: CredentialKey, store: CredentialStoring) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { try store.delete(key.rawValue) }
        else { try store.set(trimmed, for: key.rawValue) }
    }

    public static func load(_ key: CredentialKey, store: CredentialStoring) throws -> String? {
        try store.get(key.rawValue)
    }

    public static func hasGitHubToken(store: CredentialStoring) -> Bool {
        ((try? load(.githubToken, store: store)) ?? "").isEmpty == false
    }

    public static func hasXCredentials(store: CredentialStoring) -> Bool {
        if let token = try? load(.xOAuth2AccessToken, store: store), !token.isEmpty { return true }
        let parts: [CredentialKey] = [.xAPIKey, .xAPISecret, .xAccessToken, .xAccessTokenSecret]
        return parts.allSatisfy { ((try? load($0, store: store)) ?? "").isEmpty == false }
    }
}
