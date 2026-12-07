import SwiftUI

/// Multiview on iPhone and iPad (2.97, Sunny): two to four streams (3.9), one under the other when upright, two
/// side by side or a 2×2 grid when sideways and on iPad, over the whole app. Add in the top bar adds a tile. Tile 1 is the
/// stream already playing at the top (no reopen); tile 2 opens on a second player (VLC). Tap a tile to give it the
/// sound; press and hold to swap its stream, pick another game or remove it; Done leaves, keeping the tile with the
/// sound in the player at the top. The logic (connections, picking streams, opening and closing) is shared with the
/// Mac and Apple TV in Shared/Multiview.swift.
struct IOSMultiviewView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var mv = Multiview.shared

    var body: some View {
        VStack(spacing: 12) {
            header
            GeometryReader { geo in
                if mv.handingOver {
                    handover
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    tiles(size: geo.size)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            Text("Tap a tile for its sound  ·  Press and hold to replace or remove")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .disabled(mv.leaving)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in mv.tick(model: model) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .statusBarHidden()
        // Messages (another tile already plays that stream...) show over multiview too.
        .overlay(alignment: .bottom) { IOSNotice().padding(.bottom, 40) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Multiview")
                .font(.title3.bold())
                .foregroundStyle(Theme.text)
            if let max = model.account?.maxConnections, max > 0 {
                Label("\(mv.tiles.count) of \(max)", systemImage: "person.2.fill")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(mv.tiles.count >= max ? Theme.onAccent : Theme.muted)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(mv.tiles.count >= max ? Theme.accent : Theme.raised))
            }
            Spacer()
            if mv.leaving || mv.adding { ProgressView() }
            if mv.addBlockedReason(model: model) == nil {
                Menu {
                    MultiviewBrowseMenu(target: nil)
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.raised))
                }
                .disabled(mv.adding)
            }
            Button("Done") { mv.leave(model: model) }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(Capsule().fill(Theme.accent))
        }
    }

    /// Leaving with tile 2 (2.98): only its video, over the top player opening the same stream underneath, until
    /// that takes over (no gap in the sound or picture).
    private var handover: some View {
        ZStack {
            Color.black
            if !DemoData.isOn {
                IOSVideo()
                IOSVideoSurface(view: mv.controller(mv.sound).view)
            }
        }
    }

    /// Upright iPhone: one under the other, each 16:9 and as wide as fits. Sideways or on iPad: side by side, or a
    /// 2×2 grid for three or four.
    private func tiles(size: CGSize) -> some View {
        let caption: CGFloat = 26
        let rects = Multiview.frames(count: mv.tiles.count, big: nil, size: size, gap: 14, caption: caption + 6,
                                     stacked: size.width < size.height)
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(mv.tiles.indices), id: \.self) { i in
                if rects.indices.contains(i) {
                    let r = rects[i]
                    VStack(alignment: .leading, spacing: 6) {
                        tileVideo(i)
                            .frame(width: r.width, height: r.height)
                            .contentShape(Rectangle())
                            .onTapGesture { mv.select(i) }
                            .contextMenu { tileMenu(i) }
                        tileCaption(i)
                            .frame(width: r.width, height: caption, alignment: .leading)
                    }
                    .padding(.leading, r.minX)
                    .padding(.top, r.minY)
                }
            }
        }
    }

    @ViewBuilder
    private func tileVideo(_ i: Int) -> some View {
        if mv.tiles[i].slot == 0 {
            IOSMainTile(tile: mv.tiles[i], sound: mv.sound == i)
        } else {
            IOSSecondTile(controller: mv.controller(i), tile: mv.tiles[i], sound: mv.sound == i)
        }
    }

    @ViewBuilder
    private func tileCaption(_ i: Int) -> some View {
        if mv.tiles[i].slot == 0 {
            IOSMainTileCaption(channel: mv.tiles[i].channel)
        } else {
            IOSSecondTileCaption(controller: mv.controller(i), channel: mv.tiles[i].channel)
        }
    }

    /// Press and hold a tile: its game's streams (4K left out), replace it with any live game or channel, add another
/// tile, or remove it.
    @ViewBuilder
    private func tileMenu(_ index: Int) -> some View {
        if mv.tiles.indices.contains(index) {
            let tile = mv.tiles[index]
            if let game = tile.gameID.flatMap({ model.game($0) }) {
                let list = mv.streams(game, model: model)
                if !list.isEmpty {
                    Menu("Streams for \(game.title)") {
                        ForEach(list) { match in
                            Button {
                                mv.swap(index, to: match.channel, game: game, model: model)
                            } label: {
                                let quality = model.measuredQuality[match.channel.id] ?? match.quality
                                let name = "\(match.channel.name)\(quality.isEmpty ? "" : "  ·  \(quality)")"
                                if match.channel.id == tile.channel.id {
                                    Label(name, systemImage: "checkmark")
                                } else {
                                    Text(name)
                                }
                            }
                            .disabled(match.channel.id == tile.channel.id)
                        }
                    }
                }
            }
            Menu("Replace with") { MultiviewBrowseMenu(target: index) }
            if mv.addBlockedReason(model: model) == nil {
                Menu("Add another stream") { MultiviewBrowseMenu(target: nil) }
            }
            Button("Remove tile", systemImage: "xmark", role: .destructive) { mv.remove(index, model: model) }
        }
    }

}

/// Tile 1: the player that was already playing at the top (Apple's player or VLC).
private struct IOSMainTile: View {
    @ObservedObject private var playback = IOSPlayback.shared
    let tile: Multiview.Tile
    let sound: Bool

    var body: some View {
        IOSMultiviewTileFrame(tile: tile, sound: sound, picture: !playback.resolution.isEmpty, status: playback.status,
                              resolution: playback.resolution, frameRate: playback.frameRate, audio: playback.audio) {
            IOSVideo()
        }
    }
}

/// Tiles on multiview's own players (VLC).
private struct IOSSecondTile: View {
    @ObservedObject var controller: PlaybackController
    let tile: Multiview.Tile
    let sound: Bool

    var body: some View {
        IOSMultiviewTileFrame(tile: tile, sound: sound, picture: !controller.resolution.isEmpty, status: controller.status,
                              resolution: controller.resolution, frameRate: controller.frameRate, audio: controller.audio) {
            IOSVideoSurface(view: controller.view)
        }
    }
}

/// A tile's video with the score (or channel) top left, the sound top right and an orange outline on the tile with
/// the sound. The player at the top is hidden while multiview is open, so each tile records what it measures.
private struct IOSMultiviewTileFrame<Video: View>: View {
    @EnvironmentObject var model: AppModel
    let tile: Multiview.Tile
    let sound: Bool
    let picture: Bool
    let status: PlaybackController.Status
    let resolution: String
    let frameRate: Double
    let audio: String
    @ViewBuilder let video: () -> Video

    var body: some View {
        ZStack {
            Color.black
            if !DemoData.isOn { video() }
            if !picture {
                if case .failed = status {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                } else {
                    ProgressView()
                }
            }
        }
        .overlay(alignment: .topLeading) { chip.padding(8) }
        .overlay(alignment: .topTrailing) {
            Image(systemName: sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(sound ? Theme.accent : Theme.muted)
                .frame(width: 28, height: 28)
                .background(Circle().fill(.black.opacity(0.6)))
                .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(sound ? Theme.accent : Color.white.opacity(0.08), lineWidth: sound ? 2 : 1))
        .onChange(of: resolution) {
            if !resolution.isEmpty { model.recordQuality(tile.channel.id, resolution) }
        }
        .onChange(of: frameRate) {
            if frameRate > 0 { model.recordFrameRate(tile.channel.id, frameRate) }
        }
        .onChange(of: audio) {
            if !audio.isEmpty { model.recordAudio(tile.channel.id, audio) }
        }
    }

    private var chip: some View {
        Group {
            if let id = tile.gameID, let game = model.game(id) {
                Text(GameScoreText.slim(game))
            } else {
                Text(tile.channel.name)
            }
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(.black.opacity(0.65)))
    }
}

private struct IOSMainTileCaption: View {
    @ObservedObject private var playback = IOSPlayback.shared
    let channel: Channel

    var body: some View {
        IOSMultiviewCaption(channel: channel, resolution: playback.resolution, frameRate: playback.frameRate,
                            audio: playback.audio)
    }
}

private struct IOSSecondTileCaption: View {
    @ObservedObject var controller: PlaybackController
    let channel: Channel

    var body: some View {
        IOSMultiviewCaption(channel: channel, resolution: controller.resolution, frameRate: controller.frameRate,
                            audio: controller.audio)
    }
}

/// Under a tile: reliability dot, channel name, quality.
private struct IOSMultiviewCaption: View {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    let resolution: String
    let frameRate: Double
    let audio: String

    var body: some View {
        HStack(spacing: 6) {
            ReliabilityDot(channelID: channel.id, size: 8, bare: true)
            Text(channel.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.soft)
                .lineLimit(1)
            let quality = resolution.isEmpty ? (model.measuredQuality[channel.id] ?? "") : resolution
            if !quality.isEmpty { IOSBadge(text: quality).fixedSize() }
            if frameRate > 0 { IOSBadge(text: PlaybackController.fpsLabel(frameRate)).fixedSize() }
            if !audio.isEmpty { IOSBadge(text: audio).fixedSize() }
            Spacer(minLength: 0)
        }
    }
}

/// "Watch alongside" for press-and-hold menus (game-screen streams, game cards, EPG channels): only while a stream
/// plays in the player at the top (not on a Chromecast) and multiview is on in Settings › Playback.
struct IOSWatchAlongsideButton: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(Prefs.multiview) private var multiviewOn = true
    @ObservedObject private var cast = CastManager.shared
    var channel: Channel? = nil
    var game: Game? = nil

    var body: some View {
        if multiviewOn, !cast.isCasting, model.pinned != nil, model.nowPlaying == nil,
           channel?.id != model.pinned?.channel.id {
            Button {
                Multiview.shared.watchAlongside(channel, game: game, model: model)
            } label: {
                Label("Watch alongside", systemImage: "rectangle.split.1x2")
            }
        }
    }
}
