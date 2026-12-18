import Foundation
import Security
import TVServices

/// 3.19: hands the Top Shelf add-on what it needs to pick games like Home does: favourite sports, the sport order,
/// and hidden sports and leagues. The add-on can't read the app's settings, and a free Apple account has no shared
/// folder (App Groups), so they go in a Keychain item in an access group both share
/// (`<team>.ca.sunny9781.courtside.shared`, CourtsideTV.entitlements / CourtsideTopShelf.entitlements).
/// No login or stream details go in it.
enum ShelfShare {
    private static var last: Data?

    /// Saves the settings if they changed, and asks the Home screen to redraw the Top Shelf when they did.
    static func update() {
        let d = UserDefaults.standard
        let prefs: [String: String] = [
            "favoriteSports": d.string(forKey: Prefs.favoriteSports) ?? "",
            "sportOrder": d.string(forKey: Prefs.sportOrder) ?? "",
            "hiddenSports": d.string(forKey: Prefs.hiddenSports) ?? "",
            "hiddenLeagues": d.string(forKey: Prefs.hiddenLeagues) ?? "",
            // 3.118 Hide scores: the Top Shelf drops scores as soon as it reads ESPN's list, like the app.
            "hideScores": d.bool(forKey: Prefs.hideScores) ? "1" : "",
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: prefs, options: .sortedKeys), data != last,
              let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
              !prefix.isEmpty, !prefix.hasPrefix("$") else { return }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "ca.sunny9781.courtside.shelf",
                                    kSecAttrAccount as String: "prefs",
                                    kSecAttrAccessGroup as String: prefix + "ca.sunny9781.courtside.shared"]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { return }
        if last != nil { TVTopShelfContentProvider.topShelfContentDidChange() }
        last = data
    }
}
