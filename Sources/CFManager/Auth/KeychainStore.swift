import Foundation
import Security

// MARK: - 認証方式

enum AuthMethod: String, Codable {
    case token   // API トークン（推奨）
    case global  // Global API Key（アカウント全権）
}

struct Credentials: Codable {
    var method: AuthMethod
    var token: String?   // method == .token の時
    var email: String?   // method == .global の時
    var apiKey: String?  // method == .global の時

    /// マスク表示用。全文は絶対に返さない
    var maskedSummary: String {
        switch method {
        case .token:
            return "APIトークン ••••（保存済み）"
        case .global:
            let mail = email ?? ""
            let parts = mail.split(separator: "@")
            let head = parts.first.map { String($0.prefix(2)) } ?? ""
            let domain = parts.count > 1 ? String(parts[1]) : ""
            return "Global API Key（\(head)***@\(domain) / キー ••••）"
        }
    }
}

// MARK: - Keychain 保存
// 要件: kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly、同期なし（iCloud / バックアップに出ない）

enum KeychainStore {
    private static let service = "com.aqua5624.CFM.credentials"
    private static let account = "cloudflare"

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }

    static func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        // 既存があれば消してから入れ直す（属性を確実に付け直すため）
        SecItemDelete(baseQuery() as CFDictionary)
        var query = baseQuery()
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: "Keychain", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "認証情報の保存に失敗しました"])
        }
    }

    static func load() -> Credentials? {
        var query = baseQuery()
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    static func delete() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    static var hasCredentials: Bool { load() != nil }
}
