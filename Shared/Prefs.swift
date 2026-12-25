import Foundation

/// Settings keys, shared by the Settings screen (@AppStorage) and the model (UserDefaults).
enum Prefs {
    static let player = "player"                 // "builtin" | "iina" | "vlc"
    static let bufferMs = "bufferMs"
    static let showFinished = "showFinished"
    static let hideSD = "hideSDStreams"          // renamed so it starts switched on
    static let hiddenSports = "hiddenSports"     // comma-separated Sport raw values
    static let hiddenLeagues = "hiddenLeagues"   // comma-separated League ids
    static let collapsedLeagues = "collapsedLeagues"   // 3.143: leagues whose score cards are folded away on Sports
    static let guideHours = "guideHours"
    static let guideCategory = "guideCategory"
    static let recentChannels = "recentChannels"
    static let sportOrder = "sportOrder"         // comma-separated Sport raw values
    static let favoriteSports = "favoriteSports" // comma-separated Sport raw values
    static let guidePreview = "guidePreview"
    static let measuredQuality = "measuredQuality"
    static let measuredFrameRate = "measuredFrameRate"
    static let matchFrameRate = "matchFrameRate"
    static let openLastChannel = "openLastChannel"   // 3.170, Apple TV
    /// The player's stats panel (2.83) and the columns on game-screen feed rows (3.119): one switch since 3.164 (Sunny).
    static let statsForNerds = "statsForNerds"
    static let backdropBrowse = "backdropBrowse"   // 3.71: TiviMate-style full-screen background while browsing (TV); default off
    static let hdrPlayerFor4K = "hdrPlayerFor4K"   // Apple TV: 4K channels play with the HDR player (KSPlayer, real HDR); default on
    static let hdrPlayerForAll = "hdrPlayerForAll" // Apple TV: every channel plays with the HDR player (2.13 test); default on
    static let hideAdult = "hideAdult"             // old "Adult categories" switch: no longer read
    static let adultHandled = "adultHandled"       // before 3.26: adult category ids put in Hidden automatically; 3.26 takes them out once
    static let hideAdultContent = "hideAdultContent" // 3.26–3.156: the Adult content switch (gone in 3.157, see pinLock)
    static let pinnedVideoHeight = "pinnedVideoHeight" // Mac: height of the pinned player's video (dragged)
    static let pinnedVideoScale = "pinnedVideoScale"   // iPhone/iPad: pinned player's width, as a share of the screen
    static let showForeignStreams = "showForeignStreams" // game screens: list foreign-language streams too
    static let pinnedCollapsed = "pinnedCollapsed"     // pinned player showing just its buttons (sound keeps playing)
    static let autoSwitch = "autoSwitch"         // switch to the next stream when one stalls
    static let favoriteChannels = "favoriteChannels"     // EPG: channel ids, comma-separated, in the order added
    static let favoriteCategories = "favoriteCategories" // EPG: category or group ids, newline-separated, in order
    static let hiddenChannels = "hiddenChannels"         // hidden from the EPG and game screens: channel ids, comma-separated
    static let hiddenCategories = "hiddenCategories"     // hidden: category or group ids, newline-separated
    static let refreshHours = "refreshHours"     // how long saved channels and guide are reused
    static let guideGrouped = "guideGroupedOn"   // renamed so grouping starts switched on
    static let multiview = "multiview"           // Apple TV, Mac, iPhone: "Watch alongside" (two streams side by side); default on
    static let multiviewSelect = "multiviewSelect" // Apple TV multiview, Select on a tile: "big" (make big + sound) | "sound"
    static let vodTab = "vodTab"                 // 3.35: Movies and TV Shows tabs (when the account has them); default on
    static let vodGrouped = "vodGrouped"         // 3.35: Movies / TV Shows categories in folders (Group Categories); default on
    static let clutchAlert = "clutchAlert"       // 3.64: Clutch Alert banner while watching; default on
    static let clutchLeagues = "clutchLeagues"   // 3.95: comma-separated League ids watched by Clutch Alert; default nba,nfl
    static let hideScores = "hideScores"         // 3.118: Settings › Sports › Live scores switched off (3.156: the switch is the opposite of this): no scores fetched-and-kept anywhere; default off
    static let redGreenScores = "redGreenScores" // 3.124: live scores green/red (default) or white/grey
    static let futureDays = "futureDays"         // 3.165: Settings › Sports › Future days: the next six days as tabs on Sports; default on
    static let parentalPin = "parentalPin"       // 3.64: what locked channels ask for; "0000" until changed
    static let pinLock = "pinLock"               // 3.157: Settings › Hide & Lock › Parental PIN switched on; default off
    static let pinLocked = "pinLocked"           // 3.157: locked by hand, key → name (ChannelLock)
    static let pinUnlocked = "pinUnlocked"       // 3.157: unlocked by hand (18+ names start out locked)

    /// 3.64: the parental PIN (0000 until changed).
    static var pin: String {
        let saved = UserDefaults.standard.string(forKey: parentalPin) ?? ""
        return saved.isEmpty ? "0000" : saved
    }

    static func register() {
        // 3.164: on unless both of the old two switches were off.
        let old = UserDefaults.standard
        let stats = old.bool(forKey: "statsOverlay") || (old.object(forKey: "feedStats") as? Bool ?? true)
        UserDefaults.standard.register(defaults: [
            statsForNerds: stats,
            player: "builtin",
            bufferMs: 2000,
            showFinished: true,
            hideSD: true,
            futureDays: true,
            guideHours: 6,
            guideCategory: "",
            sportOrder: "",
            guidePreview: true,
            refreshHours: 6,
            autoSwitch: false,
            matchFrameRate: false,       // 3.162 (Sunny): off until switched on
            openLastChannel: true,
            guideGrouped: true,
            multiview: true,
            multiviewSelect: "big",
            vodTab: true,
            vodGrouped: true,
            clutchAlert: true,
            clutchLeagues: "nba,nfl",
            backdropBrowse: true
        ])
        let d = UserDefaults.standard
        // 3.98: the 30s live score delay setting is gone; drop the saved choice.
        d.removeObject(forKey: "scoreDelay")
        // 1.96: switching to the next stream when one stalls is off by default; turned off once for everyone.
        if !d.bool(forKey: "autoSwitchOff196") {
            d.set(false, forKey: autoSwitch)
            d.set(true, forKey: "autoSwitchOff196")
        }
        // "UFC" became "Fighting" (with boxing): carry saved sport choices over, once.
        if !d.bool(forKey: "fightingRenamed") {
            for key in [hiddenSports, favoriteSports, sportOrder] {
                if let v = d.string(forKey: key), v.contains("UFC") {
                    d.set(v.split(separator: ",").map { $0 == "UFC" ? "Fighting" : String($0) }.joined(separator: ","), forKey: key)
                }
            }
            d.set(true, forKey: "fightingRenamed")
        }
        // The refresh default went back to 6 hours: move anyone on the 12-hour default over, once.
        if !d.bool(forKey: "refreshHours6") {
            if d.object(forKey: refreshHours) as? Int == 12 { d.set(6, forKey: refreshHours) }
            d.set(true, forKey: "refreshHours6")
        }
    }
}

/// Long lists in Settings start folded, with a short count beside the heading (3.164, Sunny).
enum SettingsFold {
    /// "12 hidden", or nil for a list short enough to stay open.
    static func label(_ count: Int, _ word: String) -> String? { count > 5 ? "\(count) \(word)" : nil }
}
