import SwiftUI

/// Multiview (2.30 Apple TV, 2.44 Mac, 2.97 iPhone stacked): two streams side by side, full screen (the whole window on the Mac). Tile 1 is the stream already playing, on the app's own
/// player (no reopen); tile 2 has a second player of its own, VLC only. Only offered while a stream plays and the
/// provider has a free connection; never more streams open than tiles, and a tile's old stream is closed (and given a
/// second to be gone) before its new one opens. Each player keeps its own freeze watch and reconnects.
@MainActor
final class Multiview: ObservableObject {
    static let shared = Multiview()

    struct Tile: Equatable {
        var channel: Channel
        var gameID: String?
        var gameTitle: String?
        var lineup: [Channel]
        /// Picked by the app: if it shows no picture within 7 s (or fails first), the first of these plays instead,
        /// once. Empty for streams picked by hand and once a picture has shown.
        var backups: [Channel] = []
        var openedAt = Date()
    }

    enum Panel: Hashable { case tile(Int), games(Int) }

    @Published private(set) var active = false
    @Published private(set) var tiles: [Tile] = []
    /// The tile whose sound plays (the others are muted).
    @Published private(set) var sound = 0
    /// The big tile (layout "big"), nil = side by side, the same size.
    @Published private(set) var big: Int?
    /// The left panel (hold select on a tile).
    @Published var panel: Panel?
    /// Leaving: tile 2's stream moving to the app's player.
    @Published private(set) var leaving = false
    /// Leaving with tile 2's stream (2.98): the screens show only that tile's video, over the app's player (which
    /// opens the same stream underneath), until the app's player takes over.
    @Published private(set) var handingOver = false
    private var handoverItem: NowPlaying?
    private var starting = false

    /// Tile 2's player (made the first time multiview opens).
    private(set) lazy var second = PlaybackController(measuresStats: false)
    /// Bumped whenever a tile's stream is closed or opened, so a delayed open for an older pick does nothing.
    private var generation: [Int: Int] = [:]
    /// A stream picked by hand for a game comes first for that game for the rest of the session.
    private var preferred: [String: Int] = [:]

    func controller(_ index: Int) -> PlaybackController { index == 0 ? PlaybackController.shared : second }

    /// Tile 1's player: the app's own. The iPhone sets its own (Apple's player first, VLC when a channel needs it).
    var mainPlayer: (any MultiviewPlayer)?
    private var main: any MultiviewPlayer { mainPlayer ?? PlaybackController.shared }
    private func tilePlayer(_ index: Int) -> any MultiviewPlayer { index == 0 ? main : second }

    private var bufferMs: Int { max(UserDefaults.standard.integer(forKey: Prefs.bufferMs), 500) }

    // MARK: Starting and leaving

    /// Starts multiview with `channel` (picked by hand) or the best stream for `game` in tile 2, after checking with
    /// the provider that a connection is free (ours is already counted as in use).
    func watchAlongside(_ channel: Channel?, game: Game?, model: AppModel) {
        guard !active, !starting, let current = model.pinned, model.nowPlaying == nil else { return }
        if model.poppedOut {
            model.notice = "Bring the player back into the window first, then watch alongside"
            return
        }
        starting = true
        Task { @MainActor in
            defer { self.starting = false }
            await model.refreshAccount()
            // M3U playlists (2.96) report no connection count: try it and let the provider decide.
            if let max = model.account?.maxConnections, !(model.credentials?.isM3U ?? false) {
                guard max >= 2 else {
                    model.notice = "Multiview needs an account with 2 connections (this one has \(max))"
                    return
                }
                // Providers take a while to notice a stream that closed (one you flipped past, or the iPhone's
                // Apple-player try before VLC took over), so "2 of 2" while only one plays is usually ours. Ask again
                // every 5 s for up to 45 s before giving up (3.2).
                var used = model.account?.activeConnections ?? max
                var asked = Date()
                let started = Date()
                while max - used < 1, Date().timeIntervalSince(started) < 45 {
                    model.notice = "Waiting for the provider to free a connection (\(used) of \(max) in use)…"
                    try? await Task.sleep(for: .seconds(Swift.max(0, 5 - Date().timeIntervalSince(asked))))
                    guard model.pinned == current, model.nowPlaying == nil, !self.active else { return }
                    await model.refreshAccount()
                    asked = Date()
                    used = model.account?.activeConnections ?? max
                }
                guard max - used >= 1 else {
                    model.notice = "No free connection for multiview (\(used) of \(max) in use). Another device may be watching."
                    return
                }
                model.notice = nil
            }
            guard model.pinned == current, model.nowPlaying == nil, !self.active else { return }
            let pick: Channel
            var backups: [Channel] = []
            if let channel {
                guard channel.id != current.channel.id else {
                    model.notice = "\(channel.name) is already playing"
                    return
                }
                pick = channel
            } else if let game {
                let list = self.candidates(game, besides: [current.channel.id], model: model)
                guard let first = list.first else {
                    model.notice = "No other stream for \(game.title)"
                    return
                }
                pick = first
                backups = Array(list.dropFirst().prefix(1))
            } else {
                return
            }
            let lineup = game.map { g in self.streams(g, model: model).map(\.channel) } ?? []
            self.tiles = [
                Tile(channel: current.channel, gameID: model.pinnedGame?.id, gameTitle: current.gameTitle,
                     lineup: current.lineup),
                Tile(channel: pick, gameID: game?.id, gameTitle: game?.title,
                     lineup: lineup.isEmpty ? [pick] : lineup, backups: backups)
            ]
            self.sound = 0
            self.big = nil
            self.panel = nil
            self.leaving = false
            self.second.onChange = { [weak model] in model?.checkConnectionsSoon() }
            self.main.setMuted(false)
            self.active = true
            ConnLog.add("Multiview: started")
            self.open(1, model: model, wait: false)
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
        if keep == 0 {
            // Already on the app's player: it carries on with it, no reconnect.
            for i in tiles.indices where i != keep { close(i) }
            main.setMuted(false)
            second.setMuted(false)
            resume(item, model: model)
            finish()
        } else {
            handOver(keep, item: item, model: model)
        }
    }

    /// Leaving with tile 2's stream (2.98, Sunny): it keeps playing, with its sound, over the whole multiview
    /// screen, while the app's player (tile 1's, closed first so the provider never counts more than the two
    /// multiview already had) opens the same stream underneath, muted. Once that shows a picture, tile 2 closes and
    /// the app's player carries on: no gap in the sound or the picture. (Before, tile 2 was closed first and its
    /// stream reopened a second later, so the sound dropped and the picture reconnected.)
    private func handOver(_ keep: Int, item: NowPlaying, model: AppModel) {
        leaving = true
        handingOver = true
        handoverItem = item
        for i in tiles.indices where i != keep { close(i) }
        main.setMuted(true)
        tilePlayer(keep).setMuted(false)
        sound = keep
        let channel = item.channel
        Task { @MainActor in
            // A second for the provider to see tile 1's stream gone.
            try? await Task.sleep(for: .seconds(1))
            guard self.active, self.handingOver else { return }
            if self.main.openTile(channel, model: model, bufferMs: self.bufferMs) {
                ConnLog.add("Multiview: opening \(channel.name) on the main player before closing tile \(keep + 1)")
                let started = Date()
                var pictureAt: Date?
                // Up to 12 s for a picture, then half a second more so it's really moving before tile 2 goes.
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
            self.close(keep)
            self.main.setMuted(false)
            self.second.setMuted(false)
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

    /// "Remove tile": the other tile carries on as the normal single stream.
    func remove(_ index: Int, model: AppModel) {
        guard tiles.count > 1, tiles.indices.contains(index) else { return }
        leave(keeping: index == 0 ? 1 : 0, model: model)
    }

    /// Leaving the app: tile 2 is closed and tile 1 stays in the corner, as normal playback does.
    func end(model: AppModel) {
        guard active else { return }
        for i in tiles.indices where i != 0 { close(i) }
        main.setMuted(false)
        // Mid hand-over the app's player already has the kept stream: the player and the bar follow it.
        if handingOver, let item = handoverItem { model.pinned = item }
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
    /// with the sound: back to side by side).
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
        guard active, !leaving, tiles.indices.contains(index), tiles[index].channel.id != channel.id else { return }
        if tiles.indices.contains(where: { $0 != index && tiles[$0].channel.id == channel.id }) {
            model.notice = "\(channel.name) is already playing in the other tile"
            return
        }
        close(index)
        let list = game.map { streams($0, model: model).map(\.channel) } ?? []
        tiles[index] = Tile(channel: channel, gameID: game?.id, gameTitle: game?.title,
                            lineup: list.isEmpty ? [channel] : list, backups: backups)
        if backups.isEmpty, let id = game?.id { preferred[id] = channel.id }
        syncPinned(index, model: model)
        open(index, model: model, wait: true)
    }

    /// "Pick another game…": the best stream for that game (not one the other tile plays).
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
            close(index)
            tiles[index].channel = next
            tiles[index].backups = []
            syncPinned(index, model: model)
            open(index, model: model, wait: true)
        }
    }

    /// Tile 1 is the app's own stream: the corner player and the now-playing bar follow it.
    private func syncPinned(_ index: Int, model: AppModel) {
        guard index == 0 else { return }
        let t = tiles[0]
        model.pinned = NowPlaying(channel: t.channel, gameTitle: t.gameTitle, lineup: t.lineup)
    }

    /// Opens a tile's stream on its player (VLC only), muted unless it's the sound tile. `wait`: a second first, for
    /// the provider to see the old stream gone.
    private func open(_ index: Int, model: AppModel, wait: Bool) {
        guard tiles.indices.contains(index) else { return }
        let player = tilePlayer(index)
        generation[index, default: 0] += 1
        let gen = generation[index] ?? 0
        let channel = tiles[index].channel
        Task { @MainActor in
            if wait { try? await Task.sleep(for: .seconds(1)) }
            guard self.active, !self.leaving, self.generation[index] == gen, self.tiles.indices.contains(index) else { return }
            self.tiles[index].openedAt = Date()
            player.setMuted(index != self.sound)
            guard player.openTile(channel, model: model, bufferMs: self.bufferMs) else { return }
            ConnLog.add("Multiview: opened tile \(index + 1) (\(channel.name))")
        }
    }

    private func close(_ index: Int) {
        generation[index, default: 0] += 1
        let player = tilePlayer(index)
        guard player.isOpen else { return }
        player.stop()
        ConnLog.add("Multiview: closed tile \(index + 1)")
    }

    // MARK: Streams

    /// A game's streams as its game screen lists them, without 4K.
    func streams(_ game: Game, model: AppModel) -> [StreamMatch] {
        let hideSD = UserDefaults.standard.bool(forKey: Prefs.hideSD)
        let all = (model.matches[game.id] ?? []).filter { !hideSD || $0.quality != "SD" }
        let listing = StreamSections.build(all, league: game.league, measured: model.measuredQuality,
                                           fps: model.measuredFrameRate, hdr: model.measuredHDR, audio: model.measuredAudio)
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
        let kept = streams(game, model: model).enumerated().filter { !$0.element.hidden && !besides.contains($0.element.channel.id) }
        var list = kept.sorted { a, b in
            let x = a.element, y = b.element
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

    /// Live games by sport, in Home's sport order (for "Pick another game…").
    func liveGames(model: AppModel) -> [(sport: Sport, games: [Game])] {
        orderedSports(model: model).compactMap { sport in
            let live = sortedGames(model.games(for: sport).filter { $0.state == .live })
            return live.isEmpty ? nil : (sport: sport, games: live)
        }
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
