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
    static let statsOverlay = "statsOverlay"       // 2.83: playback stats (speed, buffer, stalls, dropped frames) in full screen; default off
    static let feedStats = "feedStats"             // 3.119: Stats for nerds columns on game-screen feed rows; default ON (like Android)
    static let backdropBrowse = "backdropBrowse"   // 3.71: TiviMate-style full-screen background while browsing (TV); default off
    static let hdrPlayerFor4K = "hdrPlayerFor4K"   // Apple TV: 4K channels play with the HDR player (KSPlayer, real HDR); default on
    static let hdrPlayerForAll = "hdrPlayerForAll" // Apple TV: every channel plays with the HDR player (2.13 test); default on
    static let hideAdult = "hideAdult"             // old "Adult categories" switch: only read once, to start hideAdultContent from it
    static let adultHandled = "adultHandled"       // before 3.26: adult category ids put in Hidden automatically; 3.26 takes them out once
    static let hideAdultContent = "hideAdultContent" // 3.26: Settings › Hidden › Hide adult content (all apps); default off since 3.156 (opening it asks for the PIN)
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
    static let hideScores = "hideScores"         // 3.118: Settings › Hidden › Live scores switched off (3.155: the switch is the opposite of this): no scores fetched-and-kept anywhere; default off
    static let redGreenScores = "redGreenScores" // 3.124: live scores green/red (default) or white/grey
    static let parentalPin = "parentalPin"       // 3.64: asked for when Adult content is turned on; "0000" until changed

    /// 3.64: the parental PIN (0000 until changed).
    static var pin: String {
        let saved = UserDefaults.standard.string(forKey: parentalPin) ?? ""
        return saved.isEmpty ? "0000" : saved
    }

    static func register() {
        UserDefaults.standard.register(defaults: [
            player: "builtin",
            bufferMs: 2000,
            showFinished: true,
            hideSD: true,
            guideHours: 6,
            guideCategory: "",
            sportOrder: "",
            guidePreview: true,
            refreshHours: 6,
            autoSwitch: false,
            matchFrameRate: true,
            hideAdult: true,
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
        // 3.26: the Adult content switch starts from the old one (on unless someone had turned adult categories on).
        if d.object(forKey: hideAdultContent) == nil {
            d.set(d.bool(forKey: hideAdult), forKey: hideAdultContent)
        }
        // 3.156 (Sunny): adult content is shown by default, and opening it asks for the PIN. Every install had "hidden"
        // saved whether or not anyone chose it, so it's switched on once for everyone; after that it's your choice.
        if !d.bool(forKey: "adultShown3156") {
            d.set(false, forKey: hideAdultContent)
            d.set(true, forKey: "adultShown3156")
        }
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
