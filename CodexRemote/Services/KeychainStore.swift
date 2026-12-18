import Foundation
import Security

enum KeychainStore {
    static func save(_ value: String, service: String, account: String) throws {
        let data = Data(value.utf8)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let existing = SecItemCopyMatching(query as CFDictionary, nil)
        switch existing {
        case errSecSuccess:
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            guard status == errSecSuccess else {
                throw NSError(
                    domain: "KeychainStore",
                    code: Int(status),
                    userInfo: [NSLocalizedDescriptionKey: "Failed to update keychain item (OSStatus \(status))"]
                )
            }
            return
        case errSecItemNotFound:
            var item = query
            item.merge(attributes) { _, new in new }

            let status = SecItemAdd(item as CFDictionary, nil)
            guard status == errSecSuccess else {
                throw NSError(
                    domain: "KeychainStore",
                    code: Int(status),
                    userInfo: [NSLocalizedDescriptionKey: "Failed to save keychain item (OSStatus \(status))"]
                )
            }
        default:
            throw NSError(
                domain: "KeychainStore",
                code: Int(existing),
                userInfo: [NSLocalizedDescriptionKey: "Failed to query keychain item (OSStatus \(existing))"]
            )
        }
    }

    static func load(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }

        return value
    }

    static func delete(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)
    }
}
