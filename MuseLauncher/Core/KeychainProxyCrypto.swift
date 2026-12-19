import Foundation
import Security

/// Stores proxy URLs containing credentials inside the iOS Keychain so plaintext
/// passwords never sit in UserDefaults / plist files.
public enum KeychainProxyCrypto {
    private static let service = "com.aabacada.muselauncher.proxy"
    private static let prefix = "kc://account/"
    private static let subPrefix = "kc://sub/"

    public static func hasCredentials(_ proxy: String) -> Bool {
        proxy.contains("@") || ProxyNodeParser.isTunnelProxy(proxy)
    }

    public static func seal(accountId: Int64, proxy: String) -> String {
        let trimmed = proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, hasCredentials(trimmed) else {
            delete(accountId: accountId)
            return trimmed
        }
        save(accountId: accountId, value: trimmed)
        return "\(prefix)\(accountId)"
    }

    public static func unseal(accountId: Int64, storedValue: String) -> String {
        guard storedValue.hasPrefix(prefix) else { return storedValue }
        return load(accountId: accountId) ?? ""
    }

    public static func delete(accountId: Int64) {
        deleteItem(accountKey: "acct_\(accountId)")
    }

    public static func sealSubscriptionURL(id: String, url: String) -> String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            deleteSubscriptionURL(id: id)
            return ""
        }
        saveItem(accountKey: "sub_\(id)", value: trimmed)
        return "\(subPrefix)\(id)"
    }

    public static func unsealSubscriptionURL(id: String, stored: String) -> String {
        guard stored.hasPrefix(subPrefix) else { return stored }
        return loadItem(accountKey: "sub_\(id)") ?? ""
    }

    public static func deleteSubscriptionURL(id: String) {
        deleteItem(accountKey: "sub_\(id)")
    }

    private static func deleteItem(accountKey: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func save(accountId: Int64, value: String) {
        saveItem(accountKey: "acct_\(accountId)", value: value)
    }

    private static func saveItem(accountKey: String, value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    private static func load(accountId: Int64) -> String? {
        loadItem(accountKey: "acct_\(accountId)")
    }

    private static func loadItem(accountKey: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
