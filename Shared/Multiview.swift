import SwiftUI

/// Multiview (2.30 Apple TV, 2.44 Mac, 2.97 iPhone stacked, 3.9 up to four tiles). Tile 1 is the stream already
/// playing, on the app's own player (no reopen); every other tile has a player of its own, VLC only. Each player is a
/// "slot" (0 = the app's player, 1–3 multiview's own), and a tile keeps its slot while others come and go. Only
/// offered while a stream plays and the provider has a free connection; never more streams open than tiles, and a
/// tile's old stream is closed (and given a second to be gone) before its new one opens. Each player keeps its own
/// freeze watch and reconnects.
@MainActor
final class Multiview: ObservableObject {
    static let shared = Multiview()

    /// Most tiles at once (3.9, Sunny). The provider's connection limit can make it fewer.
    static let maxTiles = 4

    struct Tile: Equatable {
        var channel: Channel
        var gameID: String?
        var gameTitle: String?
        var lineup: [Channel]
        /// Picked by the app: if it shows no picture within 7 s (or fails first), the first of these plays instead,
        /// once. Empty for streams picked by hand and once a picture has shown.
        var backups: [Channel] = []
        var openedAt = Date()
        /// The player it plays on: 0 = the app's own, 1–3 multiview's.
        var slot = 0
    }

    /// The left panel (Apple TV). `browse(nil)`: pick a stream to add as a new tile; `browse(i)`: to replace tile i.
    enum Panel: Hashable { case tile(Int), browse(Int?) }

    @Published private(set) var active = false
    @Published private(set) var tiles: [Tile] = []
    /// The tile whose sound plays (the others are muted).
    @Published private(set) var sound = 0
    /// The big tile (layout "big"), nil = all the same size.
    @Published private(set) var big: Int?
    /// The left panel (hold select on a tile, or Add stream).
    @Published var panel: Panel?
    /// Leaving: the kept tile's stream moving to the app's player.
    @Published private(set) var leaving = false
    /// Leaving with a tile not on the app's player (2.98): the screens show only that tile's video, over the app's
    /// player (which opens the same stream underneath), until the app's player takes over.
    @Published private(set) var handingOver = false
    /// Checking with the provider before a tile is added.
    @Published private(set) var adding = false
    private var handoverItem: NowPlaying?
    private var starting = false

    /// Multiview's own players, made the first time a slot is used.
    private var extras: [Int: PlaybackController] = [:]
    /// Bumped whenever a slot's stream is closed or opened, so a delayed open for an older pick does nothing.
    private var generation: [Int: Int] = [:]
    /// A stream picked by hand for a game comes first for that game for the rest of the session.
    private var preferred: [String: Int] = [:]

    /// Multiview's own player for slot 1–3 (slot 0 is the app's, PlaybackController.shared on the TV and Mac).
    func extra(_ slot: Int) -> PlaybackController {
        if let p = extras[slot] { return p }
        let p = PlaybackController(measuresStats: false)
        extras[slot] = p
        return p
    }

    /// The PlaybackController a slot plays on (the iPhone's slot 0 is IOSPlayback: its views check `slot == 0`).
    func controller(slot: Int) -> PlaybackController { slot == 0 ? PlaybackController.shared : extra(slot) }
    /// The PlaybackController tile `index` plays on.
    func controller(_ index: Int) -> PlaybackController {
        controller(slot: tiles.indices.contains(index) ? tiles[index].slot : 0)
    }

    /// Tile 1's player: the app's own. The iPhone sets its own (Apple's player first, VLC when a channel needs it).
    var mainPlayer: (any MultiviewPlayer)?
    private var main: any MultiviewPlayer { mainPlayer ?? PlaybackController.shared }
    private func slotPlayer(_ slot: Int) -> any MultiviewPlayer { slot == 0 ? main : extra(slot) }
    private func tilePlayer(_ index: Int) -> any MultiviewPlayer { slotPlayer(tiles[index].slot) }

    private var bufferMs: Int { max(UserDefaults.standard.integer(forKey: Prefs.bufferMs), 500) }

    /// How many tiles this account can show: four, or fewer when the provider allows fewer connections.
    func capacity(model: AppModel) -> Int {
        guard !(model.credentials?.noConnectionCount ?? false), let max = model.account?.maxConnections, max > 0 else { return Self.maxTiles }
        return min(Self.maxTiles, max)
    }

    /// Another tile can be added now (none being added, no hand-over, room left).
    func canAdd(model: AppModel) -> Bool {
        active && !leaving && !adding && tiles.count < capacity(model: model)
    }

    /// Why Add stream is greyed out, or nil when it isn't.
    func addBlockedReason(model: AppModel) -> String? {
        guard active, !leaving else { return nil }
        if tiles.count >= Self.maxTiles { return "Multiview shows up to \(Self.maxTiles) streams" }
        if tiles.count >= capacity(model: model) { return "Your plan allows \(capacity(model: model)) connections" }
        return nil
    }

    /// Asks the provider (again every 5 s for up to 45 s, 3.3) until `needed` more connections are free beside the
    /// ones we use. M3U playlists (2.96) report no count: true, and the provider decides. `stillWanted` is checked
    /// after each wait.
    private func freeConnection(model: AppModel, ours: Int, stillWanted: () -> Bool) async -> Bool {
        await model.refreshAccount()
        guard let max = model.account?.maxConnections, !(model.credentials?.noConnectionCount ?? false) else { return true }
        guard max > ours else {
            model.notice = ours <= 1
                ? "Multiview needs an account with 2 connections (this one has \(max))"
                : "Your plan allows \(max) connections, and multiview is using them all"
            return false
        }
        #if os(iOS)
        // iPhone/iPad (3.19, 3.23, Sunny): the provider's "in use" count isn't trusted here. Apple's player (HLS) can
        // make it count one stream as two, so it said 2 of 2 with one playing. Only the maximum decides; the stream
        // opens and the provider has the last word.
        ConnLog.add("Multiview: provider says \(model.account?.activeConnections.map(String.init) ?? "?") of \(max) in use; opening another stream")
        model.notice = nil
        return true
        #else
        // Providers take a while to notice a stream that closed (one you flipped past, or the iPhone's Apple-player
        // try before VLC took over), so "2 of 2" while only one plays is usually ours.
        var used = model.account?.activeConnections ?? max
        var asked = Date()
        let started = Date()
        while max - used < 1, Date().timeIntervalSince(started) < 45 {
            model.notice = "Waiting for the provider to free a connection (\(used) of \(max) in use)…"
            try? await Task.sleep(for: .seconds(Swift.max(0, 5 - Date().timeIntervalSince(asked))))
            guard stillWanted() else { return false }
            await model.refreshAccount()
            asked = Date()
            used = model.account?.activeConnections ?? max
        }
        guard max - used >= 1 else {
            model.notice = "No free connection for multiview (\(used) of \(max) in use). Another device may be watching."
            return false
        }
        model.notice = nil
        return true
        #endif
    }

    // MARK: Starting and leaving

    /// Starts multiview with `channel` (picked by hand) or the best stream for `game` in tile 2, after checking with
    /// the provider that a connection is free (ours is already counted as in use).
    func watchAlongside(_ channel: Channel?, game: Game?, model: AppModel) {
        guard !active, !starting, let current = model.pinned, model.nowPlaying == nil, !model.lockedTile(channel) else { return }
        if model.poppedOut {
            model.notice = "Bring the player back into the window first, then watch alongside"
            return
        }
        starting = true
        Task { @MainActor in
            defer { self.starting = false }
            let ok = await self.freeConnection(model: model, ours: 1) {
                model.pinned == current && model.nowPlaying == nil && !self.active
            }
            guard ok, model.pinned == current, model.nowPlaying == nil, !self.active else { return }
            guard let chosen = self.choose(channel, game: game, besides: [current.channel.id], model: model) else { return }
            let (pick, backups) = chosen
            let lineup = game.map { g in self.streams(g, model: model).map(\.channel) } ?? []
            self.tiles = [
                Tile(channel: current.channel, gameID: model.pinnedGame?.id, gameTitle: current.gameTitle,
                     lineup: current.lineup, slot: 0),
                Tile(channel: pick, gameID: game?.id, gameTitle: game?.title,
                     lineup: lineup.isEmpty ? [pick] : lineup, backups: backups, slot: 1)
            ]
            self.sound = 0
            self.big = nil
            self.panel = nil
            self.leaving = false
            self.main.setMuted(false)
            self.active = true
            ConnLog.add("Multiview: started")
            self.open(slot: 1, model: model, wait: false)
        }
    }

    /// 3.16 (as on Android): hold a recently watched stream to watch it alongside the one playing (full screen
    /// closes to the mini player first), or, in multiview, to add it as a tile.
    func alongsideFromHistory(_ recent: NowPlaying, model: AppModel) {
        guard UserDefaults.standard.object(forKey: Prefs.multiview) as? Bool ?? true else {
            model.notice = "Multiview is off in Settings › Playback"
            return
        }
        if active {
            add(recent.channel, game: nil, model: model)
            return
        }
        guard let current = model.nowPlaying ?? model.pinned, current.channel.id != recent.channel.id else { return }
        if model.nowPlaying != nil { model.closePlayer() }
        watchAlongside(recent.channel, game: nil, model: model)
    }

    /// Recently watched streams not already in a tile (3.16), for the top of Add stream and Replace with.
    func recentForMultiview(model: AppModel, limit: Int = 8) -> [NowPlaying] {
        let playing = Set(tiles.map(\.channel.id))
        var seen = Set<Int>()
        return Array(model.watched.filter { !playing.contains($0.channel.id) && seen.insert($0.channel.id).inserted }
            .prefix(limit))
    }

    /// The stream to play: `channel` (picked by hand) or the best for `game` with one backup. Nil (with a notice)
    /// when there's none or it already plays.
    private func choose(_ channel: Channel?, game: Game?, besides: Set<Int>, model: AppModel) -> (Channel, [Channel])? {
        if let channel {
            guard !besides.contains(channel.id) else {
                model.notice = "\(channel.name) is already playing"
                return nil
            }
            return (channel, [])
        }
        guard let game else { return nil }
        let list = candidates(game, besides: besides, model: model)
        guard let first = list.first else {
            model.notice = "No other stream for \(game.title)"
            return nil
        }
        return (first, Array(list.dropFirst().prefix(1)))
    }

    /// Add stream (3.9): `channel` (picked by hand) or the best stream for `game` as a new tile, on a free player,
    /// after checking with the provider that one more connection is free. Nothing else closes.
    func add(_ channel: Channel?, game: Game?, model: AppModel) {
        guard active, !leaving, !adding, !model.lockedTile(channel) else { return }
        if let reason = addBlockedReason(model: model) { model.notice = reason; return }
        let ids = Set(tiles.map(\.channel.id))
        if let channel, ids.contains(channel.id) {
            model.notice = "\(channel.name) is already playing in multiview"
            return
        }
        adding = true
        let count = tiles.count
        Task { @MainActor in
            defer { self.adding = false }
            let ok = await self.freeConnection(model: model, ours: count) {
                self.active && !self.leaving && self.tiles.count == count
            }
            guard ok, self.active, !self.leaving, self.tiles.count == count, count < self.capacity(model: model) else { return }
            guard let chosen = self.choose(channel, game: game, besides: Set(self.tiles.map(\.channel.id)),
                                           model: model) else { return }
            let (pick, backups) = chosen
            let used = Set(self.tiles.map(\.slot))
            guard let slot = (0..<Self.maxTiles).first(where: { !used.contains($0) }) else { return }
            let lineup = game.map { g in self.streams(g, model: model).map(\.channel) } ?? []
            self.tiles.append(Tile(channel: pick, gameID: game?.id, gameTitle: game?.title,
                                   lineup: lineup.isEmpty ? [pick] : lineup, backups: backups, slot: slot))
            if backups.isEmpty, let id = game?.id { self.preferred[id] = pick.id }
            ConnLog.add("Multiview: added tile \(self.tiles.count)")
            self.syncPinned(self.tiles.count - 1, model: model)
            // The player of a tile removed a moment ago may still be closing: a second for the provider.
            self.open(slot: slot, model: model, wait: self.generation[slot] != nil)
        }
    }

    /// From a browse panel: a new tile (`target` nil) or tile `target`'s stream replaced.
    func place(_ channel: Channel?, game: Game?, into target: Int?, model: AppModel) {
        if let target {
            if let channel { swap(target, to: channel, game: game, model: model) }
            else if let game { pick(game, for: target, model: model) }
        } else {
            add(channel, game: game, model: model)
        }
    }

    /// Back: the tile with the sound (or `index`) carries on as the normal single stream, full screen; the others
    /// are closed.
    func leave(keeping index: Int? = nil, model: AppModel) {
        guard active, !leaving else { return }
        let keep = index ?? sound
        guard tiles.indices.contains(keep) else { end(model: model); return }
        let kept = tiles[keep]
        panel = nil
        let item = NowPlaying(channel: kept.channel, gameTitle: kept.gameTitle,
                              lineup: kept.lineup.isEmpty ? [kept.channel] : kept.lineup)
        if kept.slot == 0 {
            // Already on the app's player: it carries on with it, no reconnect.
            for i in tiles.indices where i != keep { close(slot: tiles[i].slot) }
            unmuteAll()
            resume(item, model: model)
            finish()
        } else {
            handOver(keep, item: item, model: model)
        }
    }

    private func unmuteAll() {
        main.setMuted(false)
        for p in extras.values { p.setMuted(false) }
    }

    /// Leaving with a tile on multiview's own player (2.98, Sunny): it keeps playing, with its sound, over the whole
    /// multiview screen, while the app's player (its tile closed first, so the provider never counts more than
    /// multiview already had) opens the same stream underneath, muted. Once that shows a picture, the tile closes and
    /// the app's player carries on: no gap in the sound or the picture.
    private func handOver(_ keep: Int, item: NowPlaying, model: AppModel) {
        leaving = true
        handingOver = true
        handoverItem = item
        let keptSlot = tiles[keep].slot
        for i in tiles.indices where i != keep { close(slot: tiles[i].slot) }
        main.setMuted(true)
        slotPlayer(keptSlot).setMuted(false)
        sound = keep
        let channel = item.channel
        Task { @MainActor in
            // A second for the provider to see the other streams gone.
            try? await Task.sleep(for: .seconds(1))
            guard self.active, self.handingOver else { return }
            if self.main.openTile(channel, model: model, bufferMs: self.bufferMs) {
                ConnLog.add("Multiview: opening \(channel.name) on the main player before closing tile \(keep + 1)")
                let started = Date()
                var pictureAt: Date?
                // Up to 12 s for a picture, then half a second more so it's really moving before the tile goes.
                while self.active, self.handingOver, Date().timeIntervalSince(started) < 12 {
                    if self.main.hasFailed { break }
                    if self.main.hasPicture {
                        if pictureAt == nil { pictureAt = Date() }
                        if let at = pictureAt, Date().timeIntervalSince(at) >= 0.5 { break }
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                guard self.active, self.handingOver else { return }
                if pictureAt == nil { ConnLog.add("Multiview: no picture on the main player yet; handing over anyway") }
            }
            self.close(slot: keptSlot)
            self.unmuteAll()
            self.resume(item, model: model)
            self.finish()
        }
    }

    /// The kept stream carries on: full screen on Apple TV; in the Mac's (and iPhone's) mini player at the top (it reopens the stream
    /// there once multiview has gone, or carries on with no reconnect when it's already on the app's player).
    private func resume(_ item: NowPlaying, model: AppModel) {
        model.pinned = item
        #if os(tvOS)
        model.play(item.channel, gameTitle: item.gameTitle, lineup: item.lineup)
        #endif
    }

    /// "Remove tile": with three or four, only that tile closes and the rest play on (3.9); with two, the other one
    /// carries on as the normal single stream.
    func remove(_ index: Int, model: AppModel) {
        guard active, !leaving, tiles.count > 1, tiles.indices.contains(index) else { return }
        guard tiles.count > 2 else {
            leave(keeping: index == 0 ? 1 : 0, model: model)
            return
        }
        panel = nil
        let removed = tiles[index]
        close(slot: removed.slot)
        tiles.remove(at: index)
        ConnLog.add("Multiview: removed tile \(index + 1)")
        if let b = big { big = b == index ? nil : (b > index ? b - 1 : b) }
        if sound == index {
            sound = 0
        } else if sound > index {
            sound -= 1
        }
        for i in tiles.indices { tilePlayer(i).setMuted(i != sound) }
        // The app's own player is free now; its tile's stream isn't the app's any more.
        if removed.slot == 0 { model.checkConnectionsSoon() }
    }

    /// Leaving the app: every tile but the one on the app's player is closed, and that one stays in the corner, as
    /// normal playback does.
    func end(model: AppModel) {
        guard active else { return }
        for t in tiles where t.slot != 0 { close(slot: t.slot) }
        main.setMuted(false)
        // Mid hand-over the app's player already has the kept stream: the player and the bar follow it.
        if handingOver, let item = handoverItem {
            model.pinned = item
        } else if let t = tiles.first(where: { $0.slot == 0 }) {
            model.pinned = NowPlaying(channel: t.channel, gameTitle: t.gameTitle, lineup: t.lineup.isEmpty ? [t.channel] : t.lineup)
        } else {
            // Its tile was removed: nothing plays on the app's player.
            model.pinned = nil
        }
        finish()
    }

    private func finish() {
        active = false
        leaving = false
        handingOver = false
        handoverItem = nil
        tiles = []
        panel = nil
        big = nil
        sound = 0
        ConnLog.add("Multiview: ended")
    }

    // MARK: Tiles

    /// Select on a tile: the sound moves there; with "Make big" it also becomes the big one (again on the big tile
    /// with the sound: back to the same size).
    func select(_ index: Int) {
        guard active, !leaving, panel == nil, tiles.indices.contains(index) else { return }
        if UserDefaults.standard.string(forKey: Prefs.multiviewSelect) == "sound" {
            big = nil
        } else if sound == index && big == index {
            big = nil
        } else {
            big = index
        }
        sound = index
        for i in tiles.indices { tilePlayer(i).setMuted(i != index) }
    }

    /// Puts another stream in a tile: the old one is fully closed first. `backups` only for streams the app picked.
    func swap(_ index: Int, to channel: Channel, game: Game?, backups: [Channel] = [], model: AppModel) {
        guard active, !leaving, tiles.indices.contains(index), tiles[index].channel.id != channel.id, !model.lockedTile(channel) else { return }
        if tiles.indices.contains(where: { $0 != index && tiles[$0].channel.id == channel.id }) {
            model.notice = "\(channel.name) is already playing in another tile"
            return
        }
        let slot = tiles[index].slot
        close(slot: slot)
        let list = game.map { streams($0, model: model).map(\.channel) } ?? []
        tiles[index] = Tile(channel: channel, gameID: game?.id, gameTitle: game?.title,
                            lineup: list.isEmpty ? [channel] : list, backups: backups, slot: slot)
        if backups.isEmpty, let id = game?.id { preferred[id] = channel.id }
        syncPinned(index, model: model)
        open(slot: slot, model: model, wait: true)
    }

    /// "Pick another game…": the best stream for that game (not one another tile plays).
    func pick(_ game: Game, for index: Int, model: AppModel) {
        let others = Set(tiles.indices.filter { $0 != index }.map { tiles[$0].channel.id })
        let list = candidates(game, besides: others, model: model)
        guard let first = list.first else {
            model.notice = "No other stream for \(game.title)"
            return
        }
        swap(index, to: first, game: game, backups: Array(list.dropFirst().prefix(1)), model: model)
    }

    /// Every second: a stream the app picked that shows no picture within 7 s (or fails first) is closed and the
    /// next candidate tried, once. One that has shown a picture is never skipped.
    func tick(model: AppModel) {
        guard active, !leaving else { return }
        for index in tiles.indices {
            guard let next = tiles[index].backups.first else { continue }
            let player = tilePlayer(index)
            guard player.isOpen else { continue }   // still waiting to open
            if player.hasPicture {
                tiles[index].backups = []
                continue
            }
            guard player.hasFailed || Date().timeIntervalSince(tiles[index].openedAt) > 7 else { continue }
            ConnLog.add("Multiview: tile \(index + 1) showed no picture; trying \(next.name)")
            let slot = tiles[index].slot
            close(slot: slot)
            tiles[index].channel = next
            tiles[index].backups = []
            syncPinned(index, model: model)
            open(slot: slot, model: model, wait: true)
        }
    }

    /// The tile on the app's own player: the corner player and the now-playing bar follow it.
    private func syncPinned(_ index: Int, model: AppModel) {
        guard tiles.indices.contains(index), tiles[index].slot == 0 else { return }
        let t = tiles[index]
        model.pinned = NowPlaying(channel: t.channel, gameTitle: t.gameTitle, lineup: t.lineup)
    }

    /// Opens the stream of the tile on `slot` (VLC only on multiview's own players), muted unless it's the sound
    /// tile. `wait`: a second first, for the provider to see the old stream gone.
    private func open(slot: Int, model: AppModel, wait: Bool) {
        guard tiles.contains(where: { $0.slot == slot }) else { return }
        let player = slotPlayer(slot)
        if slot != 0 { extra(slot).onChange = { [weak model] in model?.checkConnectionsSoon() } }
        generation[slot, default: 0] += 1
        let gen = generation[slot] ?? 0
        Task { @MainActor in
            if wait { try? await Task.sleep(for: .seconds(1)) }
            guard self.active, !self.leaving, self.generation[slot] == gen,
                  let index = self.tiles.firstIndex(where: { $0.slot == slot }) else { return }
            let channel = self.tiles[index].channel
            self.tiles[index].openedAt = Date()
            player.setMuted(index != self.sound)
            guard player.openTile(channel, model: model, bufferMs: self.bufferMs) else { return }
            ConnLog.add("Multiview: opened tile \(index + 1) (\(channel.name))")
            let t = self.tiles[index]
            model.noteInHistory(NowPlaying(channel: t.channel, gameTitle: t.gameTitle, lineup: t.lineup))
        }
    }

    private func close(slot: Int) {
        generation[slot, default: 0] += 1
        let player = slotPlayer(slot)
        guard player.isOpen else { return }
        player.stop()
        ConnLog.add("Multiview: closed player \(slot + 1)")
    }

    // MARK: Layout

    /// Where each tile's video goes in an area of `size` (its caption, `caption` high, sits under it). Same size:
    /// two side by side, three or four in a 2×2 grid (with three, a fourth rectangle is returned for the empty cell).
    /// Big: the big tile on its own, the others in a column beside it. `stacked` (upright iPhone): one under the other.
    static func frames(count n: Int, big: Int?, size: CGSize, gap: CGFloat, caption: CGFloat,
                       stacked: Bool = false) -> [CGRect] {
        guard n > 0, size.width > 10, size.height > 10 else { return [] }
        let W = size.width, H = size.height
        /// The width of a 16:9 tile with its caption that fits in w × h.
        func fit(_ w: CGFloat, _ h: CGFloat) -> CGFloat { Swift.max(40, Swift.min(w, (h - caption) * 16 / 9)) }
        func tall(_ w: CGFloat) -> CGFloat { w * 9 / 16 + caption }
        if stacked {
            let k = CGFloat(n)
            let w = fit(W, (H - gap * (k - 1)) / k)
            let total = tall(w) * k + gap * (k - 1)
            var y = (H - total) / 2
            return (0..<n).map { _ in
                defer { y += tall(w) + gap }
                return CGRect(x: (W - w) / 2, y: y, width: w, height: w * 9 / 16)
            }
        }
        if let big, n > 1, big < n {
            if n == 2 {
                let room = W - gap
                var b = room * 0.69, s = room * 0.31
                let f = Swift.min(1, (H - caption) * 16 / 9 / b)
                b *= f; s *= f
                let x0 = (W - b - gap - s) / 2
                var rects = [CGRect](repeating: .zero, count: 2)
                rects[big] = CGRect(x: big == 0 ? x0 : x0 + s + gap, y: (H - tall(b)) / 2, width: b, height: b * 9 / 16)
                rects[1 - big] = CGRect(x: big == 0 ? x0 + b + gap : x0, y: (H - tall(s)) / 2, width: s, height: s * 9 / 16)
                return rects
            }
            let k = CGFloat(n - 1)
            let s = Swift.max(40, Swift.min(W * 0.3, ((H - gap * (k - 1)) / k - caption) * 16 / 9))
            let b = fit(W - gap - s, H)
            let x0 = (W - b - gap - s) / 2
            var rects = [CGRect](repeating: .zero, count: n)
            rects[big] = CGRect(x: x0, y: (H - tall(b)) / 2, width: b, height: b * 9 / 16)
            let column = tall(s) * k + gap * (k - 1)
            var y = (H - column) / 2
            for i in 0..<n where i != big {
                rects[i] = CGRect(x: x0 + b + gap, y: y, width: s, height: s * 9 / 16)
                y += tall(s) + gap
            }
            return rects
        }
        if n <= 2 {
            let w = fit((W - gap * CGFloat(n - 1)) / CGFloat(n), H)
            let x0 = (W - w * CGFloat(n) - gap * CGFloat(n - 1)) / 2
            return (0..<n).map { CGRect(x: x0 + CGFloat($0) * (w + gap), y: (H - tall(w)) / 2, width: w, height: w * 9 / 16) }
        }
        let w = fit((W - gap) / 2, (H - gap) / 2)
        let x0 = (W - w * 2 - gap) / 2
        let y0 = (H - tall(w) * 2 - gap) / 2
        return (0..<4).map { i in
            CGRect(x: x0 + CGFloat(i % 2) * (w + gap), y: y0 + CGFloat(i / 2) * (tall(w) + gap), width: w, height: w * 9 / 16)
        }
    }

    // MARK: Streams

    /// A game's streams as its game screen lists them, without 4K.
    func streams(_ game: Game, model: AppModel) -> [StreamMatch] {
        let hideSD = UserDefaults.standard.bool(forKey: Prefs.hideSD)
        let all = (model.matches[game.id] ?? []).filter { !hideSD || $0.quality != "SD" }
        let listing = StreamSections.build(all, league: game.league)
        let ordered = listing.sections.flatMap(\.streams) + listing.foreign.flatMap(\.streams) + listing.extras
        return ordered.filter { !$0.looksUHD(model.measuredQuality) }
    }

    /// The streams the app would pick for a game, best first: no 4K, no local or "likely" matches, none another tile
    /// plays; then reliability (green, amber, none, red), quality (1080p, 720p, SD), favourites, English before
    /// foreign, and the game screen's order. A stream picked by hand for this game earlier comes first.
    func candidates(_ game: Game, besides: Set<Int>, model: AppModel) -> [Channel] {
        let home = StreamSections.homeCountries(game.league)
        let ratings = StreamStats.shared.ratings
        let measured = model.measuredQuality
        func reliability(_ m: StreamMatch) -> Int {
            switch ratings[m.channel.id] {
            case .good?: return 0
            case .ok?: return 1
            case nil: return 2
            case .poor?: return 3
            }
        }
        let kept = streams(game, model: model).enumerated().filter {
            !$0.element.hidden && !besides.contains($0.element.channel.id) && !model.lock.blocks($0.element.channel)
        }
        var list = kept.sorted { a, b in
            let x = a.element, y = b.element
            let mx = model.measuredAudio[x.channel.id] == StreamSections.noSound, my = model.measuredAudio[y.channel.id] == StreamSections.noSound
            if mx != my { return my }
            let rx = reliability(x), ry = reliability(y)
            if rx != ry { return rx < ry }
            let qx = StreamSections.qualityRank(x, measured: measured), qy = StreamSections.qualityRank(y, measured: measured)
            if qx != qy { return qx > qy }
            let fx = model.isFavorite(channel: x.channel.id), fy = model.isFavorite(channel: y.channel.id)
            if fx != fy { return fx }
            let ex = StreamSections.isForeign(x, home: home), ey = StreamSections.isForeign(y, home: home)
            if ex != ey { return ey }
            return a.offset < b.offset
        }.map(\.element.channel)
        if let id = preferred[game.id], let i = list.firstIndex(where: { $0.id == id }) {
            let chosen = list.remove(at: i)
            list.insert(chosen, at: 0)
        }
        return list
    }

    /// Live games by sport, in Home's sport order (for "Pick another game…" and Add stream).
    func liveGames(model: AppModel) -> [(sport: Sport, games: [Game])] {
        orderedSports(model: model).compactMap { sport in
            let live = sortedGames(model.todayGames(for: sport).filter { $0.state == .live })
            return live.isEmpty ? nil : (sport: sport, games: live)
        }
    }

    /// Channels to browse (3.9): the guide's categories, favourites first, hidden ones and hidden channels left out.
    func channelCategories(model: AppModel) -> [(category: ChannelCategory, channels: [Channel])] {
        let hiddenChannels = Set(model.hiddenChannelIDs)
        let hiddenCategories = Set(model.hiddenCategoryIDs)
        let list = model.categories.compactMap { cat -> (category: ChannelCategory, channels: [Channel])? in
            guard !hiddenCategories.contains(cat.id) else { return nil }
            let channels = (model.channelsByCategory[cat.id] ?? []).filter { !hiddenChannels.contains($0.id) }
            return channels.isEmpty ? nil : (category: cat, channels: channels)
        }
        let favs = list.filter { model.isFavorite(category: $0.category.id) }
        return favs + list.filter { !model.isFavorite(category: $0.category.id) }
    }

    /// Your favourite channels (3.9), for the top of the channel browser.
    func favouriteChannels(model: AppModel) -> [Channel] {
        model.favoriteChannels.compactMap { model.channelByID[$0] }
    }
}

/// A tile's player, as multiview drives it: the Apple TV and Mac use PlaybackController for both tiles; the iPhone's
/// tile 1 is its own player (IOSPlayback: Apple's player first, VLC when a channel needs it).
@MainActor
protocol MultiviewPlayer: AnyObject {
    /// A stream is open (or opening).
    var isOpen: Bool { get }
    var hasPicture: Bool { get }
    var hasFailed: Bool { get }
    func setMuted(_ on: Bool)
    func stop()
    /// Opens the channel; false when it has no address.
    func openTile(_ channel: Channel, model: AppModel, bufferMs: Int) -> Bool
}

extension PlaybackController: MultiviewPlayer {
    var isOpen: Bool { currentURL != nil }
    var hasPicture: Bool { !resolution.isEmpty }
    var hasFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    func openTile(_ channel: Channel, model: AppModel, bufferMs: Int) -> Bool {
        guard let url = model.streamURL(for: channel, hls: !Self.usesVLC) else { return false }
        play(url, bufferMs: bufferMs, hdrPlayer: false)
        return true
    }
}

#if !os(tvOS)
/// Mac and iPhone/iPad menus (3.9): what to put in a new tile (`target` nil, Add stream) or in tile `target`
/// (Replace with): live games by sport, favourite channels, and every guide category's channels.
struct MultiviewBrowseMenu: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var mv = Multiview.shared
    let target: Int?

    var body: some View {
        let recent = mv.recentForMultiview(model: model)
        if !recent.isEmpty {
            Section("Recently watched") {
                ForEach(recent, id: \.channel.id) { r in
                    Button(model.playerTitle(r)) { mv.place(r.channel, game: nil, into: target, model: model) }
                }
            }
        }
        let groups = mv.liveGames(model: model)
        Menu("Live games") {
            if groups.isEmpty { Text("Nothing is live right now") }
            ForEach(groups, id: \.sport) { group in
                Section(group.sport.rawValue) {
                    ForEach(group.games) { g in
                        Button(Self.gameLine(g)) { mv.place(nil, game: g, into: target, model: model) }
                    }
                }
            }
        }
        let favourites = mv.favouriteChannels(model: model)
        if !favourites.isEmpty {
            Menu("Favourite channels") {
                ForEach(favourites) { channel($0) }
            }
        }
        let categories = mv.channelCategories(model: model)
        Menu("Channels") {
            if categories.isEmpty { Text("No channels yet") }
            ForEach(categories, id: \.category.id) { entry in
                Menu(entry.category.name) {
                    ForEach(entry.channels) { channel($0) }
                }
            }
        }
    }

    private func channel(_ c: Channel) -> some View {
        let playing = mv.tiles.contains { $0.channel.id == c.id }
        return Button {
            mv.place(c, game: nil, into: target, model: model)
        } label: {
            if playing { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
        }
        .disabled(playing)
    }

    static func gameLine(_ game: Game) -> String {
        if (game.isEvent && !game.hasSides) || !game.hasScore { return "\(game.title)  ·  \(game.statusText)" }
        return "\(game.title)  ·  \(game.away.score)–\(game.home.score)  ·  \(game.statusText)"
    }
}
#endif
