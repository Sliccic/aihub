import Foundation
import Security

/// Keychain-backed storage for the session tokens captured from the web login.
/// The tokens are the same `auth_token` / `refresh_token` the website itself
/// keeps in localStorage — nothing new is invented here.
final class TokenStore {
    static let shared = TokenStore()

    private let service = "dog.aihub.app.session"

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private func readString(_ account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    private func writeString(_ value: String, account: String) {
        let query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    private func delete(_ account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }

    // MARK: Accounts

    private let accessTokenAccount = "auth_token"
    private let refreshTokenAccount = "refresh_token"
    private let expiryAccount = "token_expires_at"

    var accessToken: String? {
        get { readString(accessTokenAccount) }
        set {
            if let value = newValue, !value.isEmpty {
                writeString(value, account: accessTokenAccount)
            } else {
                delete(accessTokenAccount)
            }
        }
    }

    var refreshToken: String? {
        get { readString(refreshTokenAccount) }
        set {
            if let value = newValue, !value.isEmpty {
                writeString(value, account: refreshTokenAccount)
            } else {
                delete(refreshTokenAccount)
            }
        }
    }

    /// Epoch milliseconds, mirroring the site's `token_expires_at` localStorage key.
    var expiresAt: Double? {
        get {
            guard let raw = readString(expiryAccount), let value = Double(raw) else { return nil }
            return value
        }
        set {
            if let value = newValue {
                writeString(String(format: "%.0f", value), account: expiryAccount)
            } else {
                delete(expiryAccount)
            }
        }
    }

    var isExpired: Bool {
        guard let expiresAt = expiresAt else { return false }
        return Date().timeIntervalSince1970 * 1000 >= expiresAt
    }

    func clearAll() {
        delete(accessTokenAccount)
        delete(refreshTokenAccount)
        delete(expiryAccount)
    }
}