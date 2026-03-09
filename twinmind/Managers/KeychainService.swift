import Foundation
import Security

/// Thread-safe Keychain wrapper. All methods are synchronous and non-actor-isolated
/// since SecItem* calls are thread-safe.
final class KeychainService: Sendable {
    static let shared = KeychainService()

    private let serviceName = "in.maverick.twinmind"

    private init() {}

    // MARK: - Store

    @discardableResult
    func store(_ value: String, forKey key: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        delete(forKey: key) // remove existing before inserting
        let query: [String: Any] = [
            kSecClass as String:           kSecClassGenericPassword,
            kSecAttrService as String:     serviceName,
            kSecAttrAccount as String:     key,
            kSecValueData as String:       data,
            // Accessible after first unlock so background tasks can read the key
            kSecAttrAccessible as String:  kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    // MARK: - Retrieve

    func retrieve(forKey key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8)
        else { return nil }
        return value
    }

    // MARK: - Delete

    @discardableResult
    func delete(forKey key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key
        ]
        return SecItemDelete(query as CFDictionary) == errSecSuccess
    }

    // MARK: - Convenience keys

    var deepgramAPIKey: String? {
        get { retrieve(forKey: "deepgram_api_key") }
        set {
            if let value = newValue { store(value, forKey: "deepgram_api_key") }
            else { delete(forKey: "deepgram_api_key") }
        }
    }
}
