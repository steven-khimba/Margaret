import Foundation
import Security

enum SessionKeychain {
    static func read(account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "ie.margaret.session", kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String?, account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "ie.margaret.session", kSecAttrAccount as String: account]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SessionError.storage }
        guard let token else { return }
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw SessionError.storage }
    }
}

enum SessionError: LocalizedError {
    case unavailable, expired, request, storage, cancelled
    var errorDescription: String? {
        switch self {
        case .unavailable: "Sign-in is not configured yet. Please try again later."
        case .expired: "Your session has expired. Sign in again."
        case .request: "The request could not be completed. Please try again."
        case .storage: "Your session could not be saved securely."
        case .cancelled: "Sign-in was cancelled."
        }
    }
}
