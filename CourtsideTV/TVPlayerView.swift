import SwiftUI
import UIKit
import AVKit
import CoreMedia

/// Full-screen player.
/// - Swipe or press up/down: previous/next stream for this game (or channel in this category).
/// - Click: stream information (channel, what's on, resolution, frame rate, sound) and the streams watched before
///   (most recent on the left, with resolution, frame rate and sound). Left/right picks one, click plays it; Back
///   hides it all again. With nothing showing, left/right flips back to the stream watched just before.
/// - Play/Pause: pause. Back (Menu): close.
/// A stream that fails, stops, or buffers for 10 seconds switches to the next one (USA and Canada first).
struct TVPlayerView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @AppStorage(Prefs.bufferMs) private var bufferMs = 2000
    @AppStorage(Prefs.autoSwitch) private var autoSwitch = false
    @AppStorage(Prefs.matchFrameRate) private var matchFrameRate = false
    @AppStorage(Prefs.statsForNerds) private var statsForNerds = true
    @ObservedObject private var controller = PlaybackController.shared
    @FocusState private var focused: Bool
    @State private var tried: Set<Int> = []
    @State private var stalledSince: Date?
    @State private var switchingAutomatically = false
    @State private var showInfo = true
    /// The stream information panel (click the remote's centre button).
    @State private var showDetails = false
    @State private var detailsTask: Task<Void, Never>?
    /// Which of the recently watched streams is picked (left/right while the information shows).
    @State private var recentIndex = 0
    @State private var hideTask: Task<Void, Never>?
    @State private var flipLabel: String?
    @State private var flipTask: Task<Void, Never>?
    /// 3.92: in full screen with Clutch Alert visible, Left/Right toggles between Watch (false) and X dismiss (true).
    @State private var clutchDismissSelected = false
    /// 3.158: the audio and subtitles picker, opened from the strip.
    @State private var choosing: Choice?
    let item: NowPlaying

    enum Choice { case audio, subtitles }

    private var position: Int {
        (item.lineup.firstIndex(where: { $0.id == item.channel.id }) ?? 0) + 1
    }

    var body: some View {
        // A button the size of the screen: the remote's centre button reliably reaches it (a tap gesture didn't).
        Button { toggleDetails() } label: {
        ZStack {
            Color.black.ignoresSafeArea()
            TVVideoSurface(view: controller.view)
                .ignoresSafeArea()

            statusOverlay

            // 3.16: hold select on a recently watched stream in the strip: watch it alongside this one.
            TVPlayPauseHold(action: holdInStrip, pressType: .select)
                .frame(width: 0, height: 0)

            // 2.66: clicking left/right on the remote (not swiping) flips back to the last stream.
            TVArrowClick { dir in
                if !showDetails {
                    if model.bannerID != nil { clutchDismissSelected = dir > 0 } else { flipToLast() }
                }
            }
                .frame(width: 0, height: 0)

            // 3.71/3.81 (Sunny): channel info bar at the top with playback stats directly under the resolution/fps chips
            // on the top-right; previously watched history strip along the bottom.
            VStack(spacing: 0) {
                infoBar
                    .opacity(showInfo || showDetails ? 1 : 0)
                if statsForNerds && showDetails {
                    LiveStatsBox(stats: controller.live, scale: 1.55)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 12)
                        .padding(.trailing, 70)
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)

            if showDetails {
                recentStrip
                    .padding(.bottom, 30)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            }

            // Clutch Alert (3.64/3.92): top right; Select watches (or dismisses when X is highlighted via Right).
            ClutchBanner(fullScreen: true, dismissSelected: clutchDismissSelected)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 50)
                .padding(.trailing, 60)
                .onChange(of: model.bannerID) { clutchDismissSelected = false }

            if let flipLabel {
                Text(tr(flipLabel))
                    .font(.system(size: 29, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 18)
                    .background(Capsule().fill(.black.opacity(0.75)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 50)
                    .transition(.opacity)
            }
        }
        }
        .buttonStyle(TVBareButtonStyle())
        .focused($focused)
        .onMoveCommand { direction in
            switch direction {
            case .up: model.step(-1)
            case .down: model.step(1)
            case .left where showDetails:
                moveInStrip(-1)
            case .right where showDetails:
                moveInStrip(1)
            case .left where !showDetails && model.bannerID != nil:
                clutchDismissSelected = false
            case .right where !showDetails && model.bannerID != nil:
                clutchDismissSelected = true
            default: poke()
            }
        }
        .confirmationDialog(choosing == .subtitles ? "Subtitles" : "Audio language", isPresented: Binding(
            get: { choosing != nil }, set: { if !$0 { choosing = nil } })) {
            if choosing == .audio {
                ForEach(controller.audioTracks) { t in
                    Button(tr(t.id == controller.audioTrack ? "✓ \(t.name)" : t.name)) { controller.setAudioTrack(t.id) }
                }
                if !controller.subtitleTracks.isEmpty { Button("Subtitles…") { Task { choosing = .subtitles } } }
            } else {
                Button(tr(controller.subtitleTrack < 0 ? "✓ Off" : "Off")) { controller.setSubtitleTrack(-1) }
                ForEach(controller.subtitleTracks) { t in
                    Button(tr(t.id == controller.subtitleTrack ? "✓ \(t.name)" : t.name)) { controller.setSubtitleTrack(t.id) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .onPlayPauseCommand {
            // The press that ends a hold (which opened full screen) isn't a pause.
            guard !TVRemoteHold.justHeld else { return }
            controller.togglePause()
            poke()
        }
        .onExitCommand {
            // Back hides the information first, then closes full screen.
            if showDetails {
                detailsTask?.cancel()
                withAnimation(.easeOut(duration: 0.2)) { showDetails = false }
            } else if let g = model.takeBannerForBack() {
                // 3.98 (Sunny): Back with the Clutch Alert showing opens that game's feed screen (the stream you
                // were on carries on in the mini player); OK is what switches to it.
                model.closePlayer()
                nav.tab = .home
                nav.homeSelection = .league(g.league.id)
                nav.homePath = [g.id]
            } else {
                model.closePlayer()
            }
        }
        .onAppear {
            focused = true
            tried = [item.channel.id]
            start()
        }
        .everySecond {
            checkForStall()
        }
        .onChange(of: item.channel.id) {
            stalledSince = nil
            start()
            if switchingAutomatically {
                switchingAutomatically = false
            } else {
                tried = [item.channel.id]
                showFlipLabel()
            }
        }
        .onChange(of: controller.resolution) {
            if !controller.resolution.isEmpty {
                model.recordQuality(item.channel.id, controller.resolution)
            }
        }
        .onChange(of: controller.audio) { model.recordAudio(item.channel.id, controller.audio) }
        .onChange(of: controller.soundHeard) { if controller.soundHeard { model.soundHeard(item.channel.id) } }
        .onChange(of: controller.dynamicRange) { model.recordHDR(item.channel.id, controller.dynamicRange) }
        .onChange(of: controller.frameRate) {
            model.recordFrameRate(item.channel.id, controller.frameRate)
            // 3.86: displayCriteria is set atomically before frameRate when HDR, so matching immediately here never races HDR.
            if matchFrameRate && controller.displayCriteria == nil && controller.frameRate > 0 {
                DisplayMatcher.match(frameRate: controller.frameRate, height: controller.resolution)
            }
        }
        // 4K on the HDR player: switch the TV to the stream's own frame rate and dynamic range (HDR10, Dolby Vision,
        // HLG), like other apps do, so HDR shows as HDR. The Apple TV's Match Content settings still decide.
        .onChange(of: controller.displayCriteria) {
            if let criteria = controller.displayCriteria {
                DisplayMatcher.apply(criteria)
            }
        }
        .onAppear {
            // Already playing in the corner: switch now.
            if let criteria = controller.displayCriteria { DisplayMatcher.apply(criteria) }
            // 3.53: standard range (VLC, or the HDR player playing SDR) whose frame rate was already known.
            else if matchFrameRate && controller.frameRate > 0 {
                DisplayMatcher.match(frameRate: controller.frameRate, height: controller.resolution)
            }
        }
        .onDisappear {
            hideTask?.cancel()
            flipTask?.cancel()
            // 3.80: keep HDR active while the stream keeps playing in corner/transparent mode so switching back and
            // forth doesn't flicker the TV. Only reset when nothing is playing.
            if model.pinned == nil { DisplayMatcher.reset() }
        }
    }

    // MARK: Playback

    private func start() {
        model.startStream(item.channel, on: controller, bufferMs: bufferMs)
        poke()
    }

    private func checkForStall() {
        guard autoSwitch, item.lineup.count > 1 else { return }
        switch controller.status {
        case .failed, .ended:
            switchToNext(reason: "The stream stopped")
        case .buffering, .opening:
            if let since = stalledSince {
                if Date().timeIntervalSince(since) >= 10 { switchToNext(reason: "The stream stalled") }
            } else {
                stalledSince = Date()
            }
        default:
            stalledSince = nil
        }
    }

    private func switchToNext(reason: String) {
        stalledSince = nil
        let untried = item.lineup.filter { !tried.contains($0.id) }
        let preferred = untried.filter { ["USA", "Canada"].contains(Matcher.country(of: $0) ?? "") }
        guard let next = preferred.first ?? untried.first else {
            flipMessage("\(reason). No other streams left to try.")
            return
        }
        tried.insert(next.id)
        switchingAutomatically = true
        controller.stop()
        model.switchStream(to: next)
        flipMessage("\(reason). Switched to \(next.name)")
    }

    // MARK: Overlays

    private var recents: [NowPlaying] { model.recentStreams(besides: item, limit: 10) }

    /// 2.65: left or right click (with nothing showing; 2.66: not a swipe) flips straight back to the stream watched just before; press again
    /// to flip back. Ignored for half a second after a flip so a swipe can't open two streams on the one connection.
    @MainActor private static var lastFlip = Date.distantPast
    private func flipToLast() {
        guard let last = recents.first, Date().timeIntervalSince(Self.lastFlip) > 0.5 else { poke(); return }
        Self.lastFlip = Date()
        model.play(last.channel, gameTitle: last.gameTitle, lineup: last.lineup)
        flipMessage("Back to \(last.channel.name)")
    }

    /// What can be picked in the strip: -3 = audio and subtitles (3.158, when the channel has a choice), -2 = Reconnect, -1 = the bin, 0… = a recent stream.
    private var stripItems: [Int] {
        (controller.hasTrackChoice ? [-3] : []) + [-2] + (recents.isEmpty ? [] : [-1] + Array(recents.indices))
    }
    private var picked: Int { stripItems.contains(recentIndex) ? recentIndex : (recents.isEmpty ? -2 : 0) }

    private func moveInStrip(_ d: Int) {
        let items = stripItems
        let i = items.firstIndex(of: picked) ?? 0
        recentIndex = items[min(max(i + d, 0), items.count - 1)]
        keepDetails()
    }

    /// Reconnect (2.16): close the stream, give the provider a moment to see it gone, then open the same one again.
    private func reconnect() {
        ConnLog.add("Reconnect pressed")
        controller.stop()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            start()
        }
    }

    /// Centre button: show Reconnect, the bin and the recent streams (and the info bar) for 8 seconds (no stream
    /// information panel since 2.11). While they show, it does what's picked.
    private func toggleDetails() {
        // The release that ends a hold (watch alongside) isn't a click.
        guard !TVRemoteHold.justHeld else { return }
        // 3.64/3.92: while the Clutch Alert banner shows, Select watches (or dismisses if X is selected via Right).
        if !showDetails, model.bannerID != nil {
            if clutchDismissSelected { model.dismissBanner() } else { model.watchBanner() }
            clutchDismissSelected = false
            return
        }
        detailsTask?.cancel()
        if showDetails {
            withAnimation(.easeOut(duration: 0.2)) { showDetails = false }
            let list = recents
            switch picked {
            case -3: choosing = controller.audioTracks.count > 1 ? .audio : .subtitles
            case -2: reconnect()
            case -1: model.clearWatched()
            default:
                let pick = list[picked]
                model.play(pick.channel, gameTitle: pick.gameTitle, lineup: pick.lineup)
            }
            return
        }
        recentIndex = recents.isEmpty ? -2 : 0
        withAnimation(.easeOut(duration: 0.2)) { showDetails = true }
        keepDetails()
    }

    /// Hold select with a recent stream picked in the strip (3.16, as on Android): it plays alongside this one in
    /// multiview. Anywhere else a hold does nothing.
    private func holdInStrip() {
        let list = recents
        guard showDetails, picked >= 0, list.indices.contains(picked) else { return }
        detailsTask?.cancel()
        showDetails = false
        TVMultiview.shared.alongsideFromHistory(list[picked], model: model)
    }

    /// Shows the information for another 8 seconds.
    private func keepDetails() {
        poke()
        detailsTask?.cancel()
        detailsTask = Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { showDetails = false } }
        }
    }

    /// The streams watched before this one, most recent on the left, along the bottom above the info bar.
    private var recentStrip: some View {
        let list = recents
        return VStack(alignment: .leading, spacing: 12) {
            Text(tr(picked == -3 ? "AUDIO AND SUBTITLES · CLICK" : picked == -2 ? "RECONNECT TO THIS STREAM · CLICK" : picked == -1 ? "CLEAR RECENT STREAMS · CLICK"
                 : "RECENTLY WATCHED · CLICK TO SWITCH · HOLD TO WATCH ALONGSIDE"))
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(Theme.muted)
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                // Audio and subtitles (3.158), Reconnect, then the bin (clears the list).
                if controller.hasTrackChoice { stripIcon("captions.bubble", picked: picked == -3).id(-3) }
                stripIcon("arrow.clockwise", picked: picked == -2).id(-2)
                if !list.isEmpty { stripIcon("trash", picked: picked == -1).id(-1) }
                ForEach(Array(list.enumerated()), id: \.element.channel.id) { i, recent in
                    let picked = i == self.picked
                    let id = recent.channel.id
                    let tags = [model.measuredQuality[id], model.measuredHDR[id],
                                model.measuredFrameRate[id].map(PlaybackController.fpsLabel), model.measuredAudio[id]]
                        .compactMap { $0 }.filter { !$0.isEmpty }
                    HStack(spacing: 14) {
                        TVChannelIcon(url: recent.channel.icon, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr(model.playerTitle(recent)))
                                .font(.system(size: 25, weight: .semibold))
                                .foregroundStyle(Theme.text)
                            Text(tr(recent.channel.name))
                                .font(.system(size: 23))
                                .foregroundStyle(Theme.soft)
                            if !tags.isEmpty {
                                HStack(spacing: 6) {
                                    ForEach(tags, id: \.self) { TVBadge(text: $0, fill: .white.opacity(0.12), color: .white.opacity(0.85)) }
                                }
                                .padding(.top, 4)
                            }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(width: 360, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 20).fill(.black.opacity(picked ? 0.35 : 0.18)))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(picked ? Theme.accent : .white.opacity(0.08),
                                                                     lineWidth: picked ? 4 : 1))
                    .scaleEffect(picked ? 1.04 : 1)
                    .animation(.easeOut(duration: 0.15), value: recentIndex)
                    .id(i)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            }
            // 2.66: 4 cards fit; up to 10 scroll into view as left/right moves along.
            .scrollDisabled(true)
            .onChange(of: picked) { _, now in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(now) } }
            .onAppear { proxy.scrollTo(picked) }
            }
        }
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stripIcon(_ symbol: String, picked: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 34, weight: .semibold))
            .foregroundStyle(.white.opacity(picked ? 0.9 : 0.6))
            .frame(width: 76, height: 76)
            .background(RoundedRectangle(cornerRadius: 20).fill(.black.opacity(picked ? 0.35 : 0.18)))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(picked ? Theme.accent : .white.opacity(0.08),
                                                             lineWidth: picked ? 4 : 1))
            .scaleEffect(picked ? 1.04 : 1)
            .animation(.easeOut(duration: 0.15), value: picked)
    }

    private func poke() {
        withAnimation(.easeOut(duration: 0.2)) { showInfo = true }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            // Wait for the picture rather than checking once: a channel still opening or buffering at 4 seconds
            // (slow channels, the HDR player, a reconnect) used to leave the information on screen for good.
            while !Task.isCancelled, controller.status != .playing {
                try? await Task.sleep(for: .milliseconds(500))
            }
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.4)) { showInfo = false }
            }
        }
    }

    /// Flipping by hand: the channel shows in the info bar along the bottom, not at the top as well.
    private func showFlipLabel() {}

    private func flipMessage(_ text: String, seconds: Double = 4) {
        withAnimation(.easeOut(duration: 0.15)) { flipLabel = text }
        flipTask?.cancel()
        flipTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.3)) { flipLabel = nil }
            }
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch controller.status {
        // Only before the first picture: "buffering" flickers on while streams play fine, so it isn't shown.
        case .opening where controller.resolution.isEmpty, .buffering where controller.resolution.isEmpty,
             .idle where controller.resolution.isEmpty:
            // No "Opening…" message, just the spinner until the picture comes.
            ProgressView()
        case .failed(let why):
            VStack(spacing: 20) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.accent)
                Text(tr(why))
                    .font(.system(size: 29))
                    .foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 900)
                Text(tr(item.lineup.count > 1 ? "Swipe up or down for another stream." : "Press Back to choose another channel."))
                    .font(.system(size: 29))
                    .foregroundStyle(Theme.muted)
            }
        case .ended:
            Text("The stream stopped. Swipe up or down for another stream.")
                .font(.system(size: 29))
                .foregroundStyle(Theme.soft)
        case .paused:
            Image(systemName: "pause.fill")
                .font(.system(size: 80))
                .foregroundStyle(Theme.text.opacity(0.85))
        case .playing, .opening, .buffering, .idle:
            EmptyView()
        }
    }

    private var infoBar: some View {
        HStack(alignment: .center, spacing: 24) {
            TVChannelIcon(url: item.channel.icon, size: 72)
            VStack(alignment: .leading, spacing: 6) {
                Text(tr(model.playerTitle(item)))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text(tr(item.lineup.count > 1
                     ? "\(item.channel.name) · \(position) of \(item.lineup.count) · Swipe up or down to switch"
                     : item.channel.name))
                    .font(.system(size: 29))
                    .foregroundStyle(Theme.soft)
            }
            .lineLimit(1)
            Spacer()
            if !controller.resolution.isEmpty {
                TVBadge(text: controller.resolution)
            }
            if !controller.dynamicRange.isEmpty {
                TVBadge(text: controller.dynamicRange)
            }
            if controller.frameRate > 0 {
                TVBadge(text: PlaybackController.fpsLabel(controller.frameRate))
            }
            if !controller.audio.isEmpty {
                TVBadge(text: controller.audio)
            }
        }
        .padding(.horizontal, 80)
        .padding(.vertical, 44)
        .background(
            LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }
}

/// Switches the TV to the stream's frame rate (e.g. 50 Hz for UK/European channels, 59.94 for North American
/// ones) for smoother motion, the way Apple's own apps do. Only works when "Match Content › Match Frame Rate" is
/// on in the Apple TV's Settings › Video and Audio.
@MainActor
enum DisplayMatcher {
    /// The display manager, found carefully: where it lives has changed between tvOS versions, and asking an
    /// object that doesn't have it crashes the app. Nil when this Apple TV doesn't offer it.
    private static var manager: AVDisplayManager? {
        let key = "avDisplayManager"
        let selector = NSSelectorFromString(key)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if scene.responds(to: selector), let m = scene.value(forKey: key) as? AVDisplayManager { return m }
            for window in scene.windows where window.responds(to: selector) {
                if let m = window.value(forKey: key) as? AVDisplayManager { return m }
            }
        }
        return nil
    }

    /// Whether frame-rate switching can work here: the Apple TV offers it and its Match Content setting is on.
    static var systemAllows: Bool {
        manager?.isDisplayCriteriaMatchingEnabled ?? false
    }

    static var available: Bool { manager != nil }

    /// The frame rate the TV was last switched to (0 = not switched).
    private static var lastRate: Double = 0
    /// The HDR player switched the TV to HDR: kept active while that stream plays in corner/transparent mode (3.80),
    /// reset when playback stops or switches to a non-HDR channel.
    private(set) static var hdrApplied = false
    /// 3.83: last applied HDR criteria so switching between two channels with the same HDR format & fps never flickers.
    private static var lastCriteria: AVDisplayCriteria?

    static func match(frameRate fps: Double, height label: String) {
        guard fps > 0, let manager, manager.isDisplayCriteriaMatchingEnabled else { return }
        // 2.61: 59.94 and 60 (29.97 and 30, 23.976 and 24) count as the same, so flipping between them doesn't
        // make the TV go black for a difference nobody can see. (3.80: still switch when coming from an HDR stream.)
        if !hdrApplied, lastRate > 0, abs(fps / lastRate - 1) < 0.002 { return }
        hdrApplied = false
        lastCriteria = nil
        lastRate = fps
        let size: (Int32, Int32) = label == "4K" ? (3840, 2160) : (label == "720p" ? (1280, 720) : (1920, 1080))
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: kCMVideoCodecType_H264,
                                             width: size.0, height: size.1, extensions: nil,
                                             formatDescriptionOut: &format) == noErr, let format else { return }
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: Float(fps), formatDescription: format)
    }

    static func apply(_ criteria: AVDisplayCriteria) {
        guard let manager, manager.isDisplayCriteriaMatchingEnabled else { return }
        if hdrApplied, let last = lastCriteria, last.isEqual(criteria) { return }
        manager.preferredDisplayCriteria = criteria
        hdrApplied = true
        lastCriteria = criteria
        lastRate = 0
    }

    /// Leaving full screen: the TV keeps its frame rate (2.61: switching back made it flicker every time), but goes
    /// back out of HDR if the HDR player switched it.
    static func leaveFullScreen() {
        guard hdrApplied else { return }
        reset()
    }

    static func reset() {
        hdrApplied = false
        lastCriteria = nil
        lastRate = 0
        guard let manager, manager.preferredDisplayCriteria != nil else { return }
        manager.preferredDisplayCriteria = nil
    }
}

/// A button with no look of its own (the full-screen player).
struct TVBareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
