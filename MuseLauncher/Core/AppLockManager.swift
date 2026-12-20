import Foundation
import CryptoKit
import Security

/// App passcode lock storing only salted SHA-256 hashes (Keychain primary + hash mirror fallback
/// so unsigned/TrollStore/Simulator builds remain reliable without storing plaintext passwords).
public final class AppLockManager {
    private static let service = "com.aabacada.muselauncher.applock"
    private static let accountKey = "passcode_hash"

    private static let keyEnabled = "security.app_lock_enabled"
    private static let keyHashFallback = "security.app_lock_hash"
    private static let keyHint = "security.app_lock_hint"

    private let kv: KeyValueStore
    private let useKeychain: Bool

    public init(store: KeyValueStore = UserDefaultsStore(), useKeychain: Bool = true) {
        self.kv = store
        self.useKeychain = useKeychain
    }

    public var isEnabled: Bool {
        (kv.bool(forKey: Self.keyEnabled) ?? false) && (loadStoredHash() != nil)
    }

    public var passwordHint: String {
        kv.string(forKey: Self.keyHint) ?? ""
    }

    @discardableResult
    public func setPassword(_ password: String, hint: String) -> Bool {
        guard !password.isEmpty else { return false }
        let salt = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let digest = Self.sha256Hex("\(salt):\(password)")
        let payload = "\(salt):\(digest)"

        if useKeychain {
            saveToKeychain(payload)
        }
        kv.set(payload, forKey: Self.keyHashFallback)
        kv.set(true, forKey: Self.keyEnabled)
        kv.set(hint.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.keyHint)
        return true
    }

    public func verify(_ candidate: String) -> Bool {
        guard !candidate.isEmpty,
              let stored = loadStoredHash(),
              let sep = stored.firstIndex(of: ":") else {
            return false
        }
        let salt = String(stored[..<sep])
        let expectedHex = String(stored[stored.index(after: sep)...])
        guard !salt.isEmpty, !expectedHex.isEmpty else { return false }
        let actualHex = Self.sha256Hex("\(salt):\(candidate)")
        return Self.constantTimeEquals(actualHex, expectedHex)
    }

    @discardableResult
    public func changePassword(oldPassword: String, newPassword: String, hint: String) -> Bool {
        guard verify(oldPassword), !newPassword.isEmpty else { return false }
        return setPassword(newPassword, hint: hint)
    }

    public func updateHint(_ hint: String) {
        kv.set(hint.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.keyHint)
    }

    @discardableResult
    public func disable(oldPassword: String) -> Bool {
        guard verify(oldPassword) else { return false }
        if useKeychain {
            deleteFromKeychain()
        }
        kv.remove(forKey: Self.keyHashFallback)
        kv.set(false, forKey: Self.keyEnabled)
        kv.remove(forKey: Self.keyHint)
        return true
    }

    private func loadStoredHash() -> String? {
        if useKeychain, let kc = loadFromKeychain(), !kc.isEmpty {
            return kc
        }
        if let fb = kv.string(forKey: Self.keyHashFallback), !fb.isEmpty {
            return fb
        }
        return nil
    }

    private func saveToKeychain(_ value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.accountKey
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    private func loadFromKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.accountKey,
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

    private func deleteFromKeychain() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.accountKey
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let lhs = Array(a.utf8)
        let rhs = Array(b.utf8)
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<lhs.count {
            diff |= lhs[i] ^ rhs[i]
        }
        return diff == 0
    }
}
