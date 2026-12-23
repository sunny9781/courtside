import SwiftUI

/// 3.157 (Sunny 2026-12-22): the parental PIN locks channels. Settings › Hide & Lock › Parental PIN switches it on; the menu on a
/// channel or a category (Live TV, Movies, TV Shows) then offers "Lock with PIN" / "Unlock". A locked one stays listed and
/// asks for the PIN to open, until the app is left; up/down passes over it and multiview won't take it.
///
/// Keys: "ch:12" a channel, "cat:5" a live category, "MOVIE:7" / "SERIES:7" a film or show category (`VodCategory.key`).
/// What you chose for a channel wins over its category; with no choice made, 18+ names start out locked
/// (`AppModel.isAdult`). Same rules on Android: ChannelLock.kt.
@MainActor @Observable
final class ChannelLock {
    /// Off until switched on; on for anyone who had already chosen a PIN of their own.
    private(set) var on = UserDefaults.standard.object(forKey: Prefs.pinLock) as? Bool ?? (Prefs.pin != "0000")
    /// Locked by hand: key → name.
    private(set) var chosen = UserDefaults.standard.dictionary(forKey: Prefs.pinLocked) as? [String: String] ?? [:]
    private var unlocked = Set(UserDefaults.standard.stringArray(forKey: Prefs.pinUnlocked) ?? [])

    /// The PIN was entered since the app came to the front.
    @ObservationIgnored private var opened = false
    /// What to do once the PIN is right (`pinQuestion()` shows while this is set).
    private(set) var asking: (() -> Void)?

    private func choice(_ key: String) -> Bool? {
        if chosen[key] != nil { return true }
        return unlocked.contains(key) ? false : nil
    }

    func locked(_ ch: Channel) -> Bool {
        on && (choice(Self.key(ch)) ?? choice("cat:" + ch.categoryID) ?? (AppModel.isAdult(ch.name) || AppModel.isAdult(ch.categoryName)))
    }
    func locked(_ cat: ChannelCategory) -> Bool { on && (choice(Self.key(cat)) ?? AppModel.isAdult(cat.name)) }
    func locked(_ cat: VodCategory) -> Bool { on && (choice(cat.key) ?? AppModel.isAdult(cat.name)) }
    /// `category`: its category, when the list has loaded.
    func locked(_ item: VodItem, category: VodCategory?) -> Bool {
        on && (choice(item.kind.rawValue + ":" + item.categoryID) ?? (AppModel.isAdult(item.name) || AppModel.isAdult(category?.name ?? "")))
    }
    /// Locked, and the PIN hasn't been entered yet.
    func blocks(_ ch: Channel) -> Bool { !opened && locked(ch) }

    static func key(_ ch: Channel) -> String { "ch:\(ch.id)" }
    static func key(_ cat: ChannelCategory) -> String { "cat:" + cat.id }

    /// Settings › Hide & Lock › Parental PIN (turning it off asks for the PIN first).
    func turn(_ on: Bool) {
        self.on = on
        opened = false
        UserDefaults.standard.set(on, forKey: Prefs.pinLock)
    }

    /// `also`: keys whose own choice is forgotten (a locked category takes its unlocked channels with it).
    func lock(_ items: [String: String], also: Set<String> = []) {
        chosen.merge(items) { _, new in new }
        unlocked.subtract(items.keys)
        unlocked.subtract(also)
        save()
        opened = false   // locked from this moment, even when the PIN was entered just before
    }
    func unlock(_ keys: Set<String>) {
        for k in keys { chosen[k] = nil }
        unlocked.formUnion(keys)
        save()
    }
    private func save() {
        UserDefaults.standard.set(chosen, forKey: Prefs.pinLocked)
        UserDefaults.standard.set(Array(unlocked), forKey: Prefs.pinUnlocked)
    }

    /// Runs `then` now, or once the PIN is right.
    func withPin(_ then: @escaping () -> Void) { if opened || !on { then() } else { asking = then } }
    /// Before opening something: true = the PIN is being asked for, and `then` opens it once it's right.
    func asks(_ locked: Bool, then: @escaping () -> Void) -> Bool {
        guard locked, !opened else { return false }
        asking = then
        return true
    }
    func right() {
        let then = asking
        opened = true
        asking = nil
        // Once the PIN sheet is gone: iPhone and Apple TV won't open the player over a sheet that's still closing.
        Task { try? await Task.sleep(for: .milliseconds(600)); then?() }
    }
    func cancel() { asking = nil }
    /// The app was left: ask again next time.
    func close() { opened = false }
}

/// "Lock with PIN" / "Unlock" in a channel's or category's menu, while the parental PIN is switched on.
struct LockButton: View {
    @Environment(AppModel.self) private var model
    let locked: Bool
    /// Gets true to lock.
    let set: (Bool) -> Void

    var body: some View {
        if model.lock.on {
            Button(locked ? "Unlock" : "Lock with PIN", systemImage: locked ? "lock.open" : "lock") { set(!locked) }
        }
    }
}
