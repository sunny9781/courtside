import Foundation
#if !os(macOS)
import Security
#endif

/// Mac: saves the Xtream login in a private file in the app's Application Support folder,
/// readable only by your macOS user account (permissions 600).
/// Used instead of the Keychain because development builds are re-signed on every build,
/// which made macOS ask for your password each launch.
/// Apple TV: apps can't keep files there, so the login goes in the Apple TV's Keychain, which keeps it through
/// app updates and reinstalls (and never prompts on tvOS).
///
/// 2.91: besides the login that's switched on (`load`/`save`), every saved login is kept as a list
/// (`loadAccounts`/`saveAccounts`). Installs from before 2.91 start with just their current login.
enum CredentialStore {
    private static let loginKey = "xtream-login"
    private static let accountsKey = "xtream-accounts"

    @discardableResult
    static func save(_ credentials: XtreamCredentials) -> Bool {
        guard let data = try? JSONEncoder().encode(credentials) else { return false }
        return write(data, key: loginKey)
    }

    static func load() -> XtreamCredentials? {
        guard let data = read(key: loginKey) else { return nil }
        return try? JSONDecoder().decode(XtreamCredentials.self, from: data)
    }

    static func delete() {
        remove(key: loginKey)
    }

    static func loadAccounts() -> [XtreamCredentials] {
        if let data = read(key: accountsKey), let list = try? JSONDecoder().decode([XtreamCredentials].self, from: data) {
            return list
        }
        return load().map { [$0] } ?? []
    }

    static func saveAccounts(_ accounts: [XtreamCredentials]) {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        write(data, key: accountsKey)
    }

    #if !os(macOS)
    private static let service = "ca.sunny9781.courtside"

    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    @discardableResult
    private static func write(_ data: Data, key: String) -> Bool {
        SecItemDelete(query(key) as CFDictionary)
        var item = query(key)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func read(key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func remove(key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
    #else
    private static func file(_ key: String) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let name = key == loginKey ? "login.json" : "accounts.json"
        return support.appendingPathComponent("Courtside", isDirectory: true).appendingPathComponent(name)
    }

    @discardableResult
    private static func write(_ data: Data, key: String) -> Bool {
        let url = file(key)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try data.write(to: url, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    private static func read(key: String) -> Data? {
        try? Data(contentsOf: file(key))
    }

    private static func remove(key: String) {
        try? FileManager.default.removeItem(at: file(key))
    }
    #endif
}
