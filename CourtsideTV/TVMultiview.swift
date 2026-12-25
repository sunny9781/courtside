import SwiftUI
import UIKit

/// The multiview logic lives in Shared/Multiview.swift (2.44: the Mac has multiview too).
typealias TVMultiview = Multiview

// MARK: Screen

/// Full screen over everything (3.14: nothing but the tiles, thin gaps): two side by side, three or four in a 2×2 grid
/// (3.9), Add stream a pill at the bottom (or the empty fourth cell). Arrows move between tiles (focus doesn't move
/// the sound), Select moves the sound (and makes the tile big), hold Select opens the tile's left panel, Back leaves.
struct TVMultiviewView: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var mv = TVMultiview.shared
    @AppStorage(Prefs.multiviewSelect) private var selectMode = "big"
    @FocusState private var focusedTile: Int?
    @State private var lastTile = 0

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black.ignoresSafeArea()
            if mv.handingOver {
                handover
            } else {
                tilesScreen
            }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.25), value: mv.big)
        .animation(.easeOut(duration: 0.2), value: mv.panel)
        // Hold select on a tile: its left panel. (The release that ends the hold is ignored: the panel is open.)
        .background(TVPlayPauseHold(action: {
            guard mv.panel == nil, !mv.leaving, let i = focusedTile, mv.tiles.indices.contains(i) else { return }
            lastTile = i
            mv.panel = .tile(i)
        }, pressType: .select))
        .onExitCommand {
            if mv.panel != nil { mv.panel = nil } else { mv.leave(model: model) }
        }
        .everySecond { mv.tick(model: model) }
        .onAppear {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                focusedTile = mv.sound
            }
        }
        .onChange(of: mv.panel == nil) {
            guard mv.panel == nil else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                focusedTile = mv.tiles.indices.contains(lastTile) ? lastTile : mv.sound
            }
        }
        .onChange(of: focusedTile) { if let focusedTile { lastTile = focusedTile } }
    }

    /// Leaving with tile 2 (2.98): its video full screen, as the player will show it, over the app's player opening
    /// the same stream underneath. The app's player then takes over in place, with no gap.
    private var handover: some View {
        ZStack {
            Color.black
            if !DemoData.isOn {
                TVVideoSurface(view: PlaybackController.shared.view)
                TVVideoSurface(view: mv.controller(mv.sound).view)
            }
        }
        .ignoresSafeArea()
    }

    /// 3.14 (as on Android, Sunny: use the whole screen): no title or key hints, thin gaps, each tile's channel and
    /// quality on its video, and Add stream a small pill floating at the bottom (with three tiles, the empty fourth
    /// spot instead).
    @ViewBuilder
    private var tilesScreen: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                tileGrid(size: geo.size)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .padding(Self.edge)
            if mv.tiles.count < TVMultiview.maxTiles && mv.tiles.count != 3 {
                addButton
                    .padding(.bottom, 24)
            }
        }
        .overlay(alignment: .topTrailing) {
            if mv.leaving || mv.adding {
                ProgressView()
                    .padding(18)
                    .background(Circle().fill(.black.opacity(0.6)))
                    .padding(30)
            }
        }
        .disabled(mv.panel != nil || mv.leaving)

        if let panel = mv.panel {
            TVMultiviewPanel(panel: panel)
                .id(panel)
                .transition(.move(edge: .leading))
        }
    }

    private static let edge: CGFloat = 10
    private static let gap: CGFloat = 10

    /// Add stream (3.9): a side panel to browse live games and channels; the pick joins as a new tile. Greyed (but
    /// still says why when pressed) once every tile or connection is in use.
    private var addButton: some View {
        let blocked = mv.addBlockedReason(model: model)
        return Button {
            if let blocked { model.notice = blocked } else if !mv.adding { mv.panel = .browse(nil) }
        } label: {
            HStack(spacing: 12) {
                if mv.adding { ProgressView() } else { Image(systemName: "plus.rectangle.on.rectangle") }
                Text(tr(mv.adding ? "Adding…" : "Add stream"))
            }
            .font(.system(size: 25, weight: .semibold))
            .foregroundStyle(focusedTile == Self.addFocus ? Theme.onAccent : (blocked == nil ? Theme.text : Theme.muted))
            .padding(.horizontal, 22)
            .frame(height: 50)
            .background(Capsule().fill(focusedTile == Self.addFocus ? Theme.accent : Color.black.opacity(0.7)))
            .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
            .opacity(blocked == nil ? 1 : 0.7)
        }
        .buttonStyle(TVBareButtonStyle())
        .focused($focusedTile, equals: Self.addFocus)
    }

    private static let addFocus = 100

    private func tileGrid(size: CGSize) -> some View {
        let rects = Multiview.frames(count: mv.tiles.count, big: mv.big, size: size, gap: Self.gap, caption: 0)
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(mv.tiles.indices), id: \.self) { i in
                if rects.indices.contains(i) {
                    let r = rects[i]
                    Button {
                        mv.select(i)
                    } label: {
                        TVMultiviewTile(controller: mv.controller(i), index: i, tile: mv.tiles[i],
                                        sound: mv.sound == i, focused: focusedTile == i)
                            .frame(width: r.width, height: r.height)
                    }
                    .buttonStyle(TVBareButtonStyle())
                    .focused($focusedTile, equals: i)
                    .padding(.leading, r.minX).padding(.top, r.minY)
                }
            }
            // Three tiles: the empty fourth cell is Add stream.
            if mv.tiles.count == 3, rects.count == 4 {
                let r = rects[3]
                let on = focusedTile == Self.addFocus
                let blocked = mv.addBlockedReason(model: model)
                Button {
                    if let blocked { model.notice = blocked } else if !mv.adding { mv.panel = .browse(nil) }
                } label: {
                    VStack(spacing: 12) {
                        if mv.adding { ProgressView() } else {
                            Image(systemName: "plus").font(.system(size: 40, weight: .semibold))
                        }
                        Text(tr(mv.adding ? "Adding…" : "Add stream")).font(.system(size: 29, weight: .semibold))
                    }
                    .foregroundStyle(on ? Theme.accent : Theme.muted)
                    .opacity(blocked == nil ? 1 : 0.6)
                    .frame(width: r.width, height: r.height)
                    .background(RoundedRectangle(cornerRadius: TVLayout.corner)
                        .strokeBorder(on ? Theme.accent : Theme.raised,
                                      style: StrokeStyle(lineWidth: on ? 3 : 2, dash: [10, 8])))
                }
                .buttonStyle(TVBareButtonStyle())
                .focused($focusedTile, equals: Self.addFocus)
                .padding(.leading, r.minX).padding(.top, r.minY)
            }
        }
    }
}

/// One tile's video, with the score (or channel) top left, the sound top right and the orange outline when focused.
struct TVMultiviewTile: View {
    @Environment(AppModel.self) var model
    @ObservedObject var controller: PlaybackController
    let index: Int
    let tile: TVMultiview.Tile
    let sound: Bool
    let focused: Bool

    var body: some View {
        ZStack {
            Color.black
            if !DemoData.isOn { TVVideoSurface(view: controller.view) }
            if controller.resolution.isEmpty {
                if case .failed = controller.status {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.accent)
                } else {
                    ProgressView()
                }
            }
        }
        .overlay(alignment: .topLeading) { chip.padding(16) }
        .overlay(alignment: .bottomLeading) {
            TVMultiviewCaption(controller: controller, channel: tile.channel)
                .fixedSize()
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(.black.opacity(0.65)))
                .padding(16)
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(sound ? Theme.accent : Theme.muted)
                .frame(width: 48, height: 48)
                .background(Circle().fill(.black.opacity(0.6)))
                .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: TVLayout.corner))
        .overlay(RoundedRectangle(cornerRadius: TVLayout.corner)
            .stroke(focused ? Theme.accent : Color.white.opacity(0.08), lineWidth: focused ? 3 : 1))
        // Tile 1's quality is recorded by the corner player, as always; tile 2's here.
        .onChange(of: controller.resolution) {
            if controller !== PlaybackController.shared, !controller.resolution.isEmpty { model.recordQuality(tile.channel.id, controller.resolution) }
        }
    }

    @ViewBuilder
    private var chip: some View {
        Group {
            if let id = tile.gameID, let game = model.game(id) {
                HStack(spacing: 10) {
                    if game.isEvent && !game.hasSides {
                        Text(tr(game.eventTitle)).foregroundStyle(Theme.text).lineLimit(1)
                    } else {
                        Text(tr(abbr(game.away))).foregroundStyle(Theme.text)
                        if game.state != .upcoming && game.hasScore {
                            Text("\(game.away.score) – \(game.home.score)").foregroundStyle(Theme.text).monospacedDigit()
                        }
                        Text(tr(abbr(game.home))).foregroundStyle(Theme.text)
                    }
                    Text(tr(status(game))).foregroundStyle(Theme.accent).lineLimit(1)
                }
            } else {
                Text(tr(tile.channel.name)).foregroundStyle(Theme.text).lineLimit(1)
            }
        }
        .font(.system(size: 23, weight: .bold))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(.black.opacity(0.65)))
    }

    private func abbr(_ team: Team) -> String {
        team.abbr.isEmpty ? String(team.name.prefix(3)).uppercased() : team.abbr
    }

    private func status(_ game: Game) -> String {
        switch game.state {
        case .live: return game.statusText
        case .upcoming: return game.startText
        case .finished: return game.statusText.uppercased()
        }
    }
}

/// On a tile's video, bottom left (3.14): reliability dot, channel name, quality.
struct TVMultiviewCaption: View {
    @Environment(AppModel.self) var model
    @ObservedObject var controller: PlaybackController
    let channel: Channel

    var body: some View {
        HStack(spacing: 12) {
            ReliabilityDot(channelID: channel.id, size: 12, bare: true)
            Text(tr(channel.name))
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            let quality = controller.resolution.isEmpty ? (model.measuredQuality[channel.id] ?? "") : controller.resolution
            if !quality.isEmpty { TVBadge(text: quality) }
            Spacer(minLength: 0)
        }
    }
}

/// Hold select on a tile: its game and score, the game's streams (4K left out; the current one says "playing"),
/// "Replace with…", "Add another stream…" and "Remove tile". Add stream and Replace with… browse live games (by
/// sport), favourite channels and the guide's categories (3.9). Back goes up a level, then closes it.
struct TVMultiviewPanel: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var mv = TVMultiview.shared
    @FocusState private var focused: String?
    /// Browsing one category's channels.
    @State private var category: ChannelCategory?
    let panel: TVMultiview.Panel

    private var index: Int? {
        switch panel {
        case .tile(let i): return i
        case .browse(let i): return i
        }
    }

    private var tile: TVMultiview.Tile? { index.flatMap { mv.tiles.indices.contains($0) ? mv.tiles[$0] : nil } }
    private var game: Game? { tile?.gameID.flatMap { id in model.game(id) } }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 6) {
                switch panel {
                case .tile: tileContent
                case .browse: browseContent
                }
            }
            .padding(.vertical, 30)
            .padding(.horizontal, 20)
        }
        .frame(width: 640)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar.ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.raised).frame(width: 2) }
        .focusSection()
        .defaultFocus($focused, firstFocus)
        .onExitCommand { back() }
        .onAppear { focusFirst() }
        .onChange(of: category) { focusFirst() }
    }

    private func focusFirst() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            focused = firstFocus
        }
    }

    /// Back: a category's channels → the browser → the tile's panel (when replacing) → closed.
    private func back() {
        if category != nil {
            category = nil
        } else if case .browse(let i?) = panel {
            mv.panel = .tile(i)
        } else {
            mv.panel = nil
        }
    }

    private var firstFocus: String {
        switch panel {
        case .tile:
            if let tile, let game, mv.streams(game, model: model).contains(where: { $0.channel.id == tile.channel.id }) {
                return "s\(tile.channel.id)"
            }
            return "replace"
        case .browse:
            if let category { return model.channelsByCategory[category.id]?.first.map { "c\($0.id)" } ?? "up" }
            if let r = mv.recentForMultiview(model: model).first { return "r\(r.channel.id)" }
            if let g = mv.liveGames(model: model).first?.games.first { return "g\(g.id)" }
            if let c = mv.favouriteChannels(model: model).first { return "f\(c.id)" }
            return mv.channelCategories(model: model).first.map { "k\($0.category.id)" } ?? "none"
        }
    }

    @ViewBuilder
    private var tileContent: some View {
        if let tile, let index {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr(game?.title ?? tile.channel.name))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                if let game, game.state != .upcoming, !(game.isEvent && !game.hasSides) {
                    Text("\(game.hasScore ? "\(game.away.score) – \(game.home.score)  ·  " : "")\(game.state == .live ? game.statusText : game.headerText)")
                        .font(.system(size: 25, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                } else if let game {
                    Text(tr(game.headerText)).font(.system(size: 25, weight: .semibold)).foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)

            if let game {
                let list = mv.streams(game, model: model)
                if !list.isEmpty {
                    TVSectionTitle(text: "Streams", count: list.count)
                        .padding(.leading, 22)
                        .padding(.top, 6)
                }
                ForEach(list) { match in
                    let playing = match.channel.id == tile.channel.id
                    Button {
                        mv.panel = nil
                        mv.swap(index, to: match.channel, game: game, model: model)
                    } label: {
                        HStack(spacing: 14) {
                            ReliabilityDot(channelID: match.channel.id, size: 12, bare: true)
                            Text(tr(match.channel.name))
                                .font(.system(size: 25, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if playing {
                                Text("playing").font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.accent)
                            }
                            TVBadge(text: model.measuredQuality[match.channel.id] ?? match.quality)
                        }
                    }
                    .buttonStyle(TVRowButtonStyle(selected: playing))
                    .focused($focused, equals: "s\(match.channel.id)")
                }
            }

            actionRow("Replace with another game or channel…", icon: "arrow.left.arrow.right", id: "replace") {
                mv.panel = .browse(index)
            }
            .padding(.top, 14)
            if mv.addBlockedReason(model: model) == nil {
                actionRow("Add another stream…", icon: "plus.rectangle.on.rectangle", id: "add") {
                    mv.panel = .browse(nil)
                }
            }
            actionRow("Remove tile", icon: "xmark.rectangle", id: "remove", danger: true) {
                mv.remove(index, model: model)
            }
        }
    }

    private func actionRow(_ title: String, icon: String, id: String, danger: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(tr(title), systemImage: icon)
                .font(.system(size: 29, weight: .semibold))
                .foregroundStyle(danger ? Theme.danger : Theme.text)
        }
        .buttonStyle(TVRowButtonStyle())
        .focused($focused, equals: id)
    }

    /// A pick from the browser: a new tile, or the tile's stream replaced.
    private func place(_ channel: Channel?, game: Game?) {
        let target = index
        mv.panel = nil
        mv.place(channel, game: game, into: target, model: model)
    }

    @ViewBuilder
    private var browseContent: some View {
        Text(tr(index.map { "Replace tile \($0 + 1)" } ?? "Add a stream"))
            .font(.system(size: 34, weight: .bold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        if let category {
            Button {
                self.category = nil
            } label: {
                Label(tr(category.name), systemImage: "chevron.left")
                    .font(.system(size: 29, weight: .semibold))
                    .lineLimit(1)
            }
            .buttonStyle(TVRowButtonStyle())
            .focused($focused, equals: "up")
            ForEach(model.channelsByCategory[category.id] ?? []) { channel in
                if !model.hiddenChannelIDs.contains(channel.id) { channelRow(channel, prefix: "c") }
            }
        } else {
            // 3.16: recently watched streams first.
            let recent = mv.recentForMultiview(model: model)
            if !recent.isEmpty {
                TVSectionTitle(text: "Recently watched", count: recent.count)
                    .padding(.leading, 22)
                ForEach(recent, id: \.channel.id) { r in
                    Button {
                        place(r.channel, game: nil)
                    } label: {
                        HStack(spacing: 14) {
                            ReliabilityDot(channelID: r.channel.id, size: 12, bare: true)
                            Text(tr(model.playerTitle(r)))
                                .font(.system(size: 25, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if r.gameTitle != nil || model.playerTitle(r) != r.channel.name {
                                Text(tr(r.channel.name))
                                    .font(.system(size: 23, weight: .semibold))
                                    .opacity(0.8)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(TVRowButtonStyle())
                    .focused($focused, equals: "r\(r.channel.id)")
                }
            }
            let groups = mv.liveGames(model: model)
            ForEach(groups, id: \.sport) { group in
                TVSectionTitle(text: group.sport.rawValue, count: group.games.count)
                    .padding(.leading, 22)
                    .padding(.top, 14)
                ForEach(group.games) { game in
                    Button {
                        place(nil, game: game)
                    } label: {
                        HStack(spacing: 14) {
                            Text(tr(game.title))
                                .font(.system(size: 25, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if !(game.isEvent && !game.hasSides) && game.hasScore {
                                Text("\(game.away.score) – \(game.home.score)")
                                    .font(.system(size: 23, weight: .bold).monospacedDigit())
                            }
                            Text(tr(game.statusText))
                                .font(.system(size: 23, weight: .semibold))
                                .opacity(0.7)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(TVRowButtonStyle(selected: game.id == tile?.gameID))
                    .focused($focused, equals: "g\(game.id)")
                }
            }
            let favourites = mv.favouriteChannels(model: model)
            if !favourites.isEmpty {
                TVSectionTitle(text: "Favourite channels", count: favourites.count)
                    .padding(.leading, 22)
                    .padding(.top, 14)
                ForEach(favourites) { channel in channelRow(channel, prefix: "f") }
            }
            let categories = mv.channelCategories(model: model)
            if !categories.isEmpty {
                TVSectionTitle(text: "Channels", count: categories.count)
                    .padding(.leading, 22)
                    .padding(.top, 14)
            }
            ForEach(categories, id: \.category.id) { entry in
                Button {
                    category = entry.category
                } label: {
                    HStack(spacing: 14) {
                        Text(tr(entry.category.name))
                            .font(.system(size: 25, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(entry.channels.count)")
                            .font(.system(size: 23, weight: .semibold).monospacedDigit())
                            .opacity(0.8)
                        Image(systemName: "chevron.right").font(.system(size: 23, weight: .semibold)).opacity(0.8)
                    }
                }
                .buttonStyle(TVRowButtonStyle())
                .focused($focused, equals: "k\(entry.category.id)")
            }
            if recent.isEmpty && groups.isEmpty && categories.isEmpty {
                Text("Nothing to add right now.")
                    .font(.system(size: 25))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 22)
                // Something to stand on, so Back still works.
                Button("Back") { back() }
                    .buttonStyle(TVRowButtonStyle())
                    .focused($focused, equals: "none")
            }
        }
    }

    private func channelRow(_ channel: Channel, prefix: String) -> some View {
        let playing = mv.tiles.contains { $0.channel.id == channel.id }
        return Button {
            place(channel, game: nil)
        } label: {
            HStack(spacing: 14) {
                ReliabilityDot(channelID: channel.id, size: 12, bare: true)
                Text(tr(channel.name))
                    .font(.system(size: 25, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if playing {
                    Text("playing").font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.accent)
                }
            }
        }
        .buttonStyle(TVRowButtonStyle(selected: playing))
        .focused($focused, equals: "\(prefix)\(channel.id)")
    }
}

/// Hold select on an EPG channel (2.39): watch this channel beside the stream that's playing.
struct WatchAlongsideButton: View {
    let channel: Channel
    @Environment(AppModel.self) var model
    @AppStorage(Prefs.multiview) private var multiviewOn = true

    var body: some View {
        if multiviewOn && channel.id != model.pinned?.channel.id {
            Button("Watch alongside", systemImage: "rectangle.split.2x1") {
                if model.pinned == nil || model.nowPlaying != nil {
                    model.notice = "Start a stream first, then hold a channel to watch it alongside"
                } else {
                    TVMultiview.shared.watchAlongside(channel, game: nil, model: model)
                }
            }
        }
    }
}
