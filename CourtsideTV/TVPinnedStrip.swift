import SwiftUI
import UIKit

/// The player in the bottom-left corner: shown only while something plays, in the same spot on every screen, and it
/// keeps playing as you move between Home, games, EPG and Settings. Each screen's left panel sits on top of it and
/// the page fills the space to its right. Move down onto the video and click it for full screen. Play/Pause on the
/// remote stops it.
struct TVPinnedStrip: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @AppStorage(Prefs.bufferMs) private var bufferMs = 2000
    @ObservedObject private var controller = PlaybackController.shared
    /// Multiview shows this player's video in its first tile meanwhile.
    @ObservedObject private var multiview = TVMultiview.shared
    let item: NowPlaying
    let game: Game?

    var body: some View {
        // Just the video, in the bottom-left corner of every screen (like the Android TV app).
        Button {
            model.play(item.channel, gameTitle: item.gameTitle, lineup: item.lineup)
        } label: {
            ZStack {
                Color.black
                // 3.88: also check !model.backdropSession so a corner strip tearing down never steals the video view from transparent mode.
                if model.nowPlaying == nil && !model.backdropSession && !multiview.active && !DemoData.isOn {
                    TVVideoSurface(view: controller.view)
                }
            }
            .frame(width: TVLayout.playerWidth, height: TVLayout.playerWidth * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: TVLayout.corner))
        }
        .buttonStyle(.card)
        .disabled(nav.tabsFocused)
    }
}

/// 3.84: Keeps the pinned stream playing and records its quality/fps/audio/HDR in BOTH corner and transparent modes
/// (previously lived inside TVPinnedStrip, which wasn't mounted in transparent mode so picking a new feed did nothing).
struct TVPinnedStreamSync: View {
    @Environment(AppModel.self) var model
    @AppStorage(Prefs.bufferMs) private var bufferMs = 2000
    @ObservedObject private var controller = PlaybackController.shared
    @ObservedObject private var multiview = TVMultiview.shared
    let item: NowPlaying

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: "\(item.channel.id)|\(model.nowPlaying == nil)|\(multiview.active)") {
                guard model.nowPlaying == nil, !multiview.active, !DemoData.isOn else { return }
                // Back from full screen this is the same stream, and play() carries on without reconnecting.
                model.startStream(item.channel, on: controller, bufferMs: bufferMs)
                model.checkConnectionsSoon()
            }
            .onChange(of: controller.resolution) {
                if model.nowPlaying == nil, !controller.resolution.isEmpty { model.recordQuality(item.channel.id, controller.resolution) }
            }
            .onChange(of: controller.frameRate) {
                if model.nowPlaying == nil { model.recordFrameRate(item.channel.id, controller.frameRate) }
            }
            .onChange(of: controller.audio) {
                if model.nowPlaying == nil { model.recordAudio(item.channel.id, controller.audio) }
            }
            .onChange(of: controller.soundHeard) {
                if model.nowPlaying == nil, controller.soundHeard { model.soundHeard(item.channel.id) }
            }
            .onChange(of: controller.dynamicRange) {
                if model.nowPlaying == nil { model.recordHDR(item.channel.id, controller.dynamicRange) }
            }
    }
}

/// What's playing, on one line along the very bottom of the screen: the channel, what's on with its times and
/// progress, and what's next. It never takes focus; pages scroll under it.
struct TVNowPlayingBar: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var controller = PlaybackController.shared
    let item: NowPlaying

    var body: some View {
        let channel = item.channel
        let now = model.currentProgramme(channel)
        let title = item.gameTitle ?? (now?.title.isEmpty == false ? now!.title : channel.name)
        VStack(spacing: 0) {
            if !model.backdropSession {
                Rectangle().fill(Theme.raised).frame(height: 2)
            }
            HStack(spacing: 18) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 25)).foregroundStyle(Theme.accent)
                TVChannelIcon(url: channel.icon, size: 44)
                Text(tr(channel.name)).font(.system(size: 29, weight: .semibold)).foregroundStyle(Theme.soft).lineLimit(1)
                if !controller.resolution.isEmpty { TVBadge(text: controller.resolution) }
                if !controller.dynamicRange.isEmpty { TVBadge(text: controller.dynamicRange) }
                if controller.frameRate > 0 { TVBadge(text: PlaybackController.fpsLabel(controller.frameRate)) }
                if !controller.audio.isEmpty { TVBadge(text: controller.audio) }
                Text(tr(title)).font(.system(size: 29, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1)
                if let now {
                    if !now.title.isEmpty && now.title != title {
                        Text(tr(now.title)).font(.system(size: 25)).foregroundStyle(Theme.soft).lineLimit(1)
                    }
                    Text("\(now.start.formatted(date: .omitted, time: .shortened)) – \(now.end.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 25)).foregroundStyle(Theme.muted).fixedSize()
                    ProgressView(value: min(max(Date().timeIntervalSince(now.start) / max(now.end.timeIntervalSince(now.start), 1), 0), 1))
                        .tint(Theme.accent).frame(width: 200)
                }
                Spacer(minLength: 0)
                // The EPG refresh at the right end (the closed rail only has room for "EPG…").
                GuideLoadWatcher(load: model.guideLoad) {
                    if let epg = tvEPGStatus(model), epg.busy {
                        Text(tr(epg.text)).font(.system(size: 23)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                    }
                }
            }
            .padding(.horizontal, TVLayout.margin + 8)
            .frame(maxHeight: .infinity)
            // Sits right at the bottom of the screen: a small gap under the text, no more.
            .padding(.bottom, 4)
        }
        .frame(height: TVLayout.barHeight)
        .frame(maxWidth: .infinity)
        .background(model.backdropSession ? Color.clear : Theme.bg)
    }
}

/// Hold Play/Pause on the remote: the player in the corner goes full screen (on Android TV this is a long press of
/// Back, but tvOS keeps holding Back for itself: it goes to the Apple TV Home screen). A short press still stops the
/// player in the corner, and pauses in full screen.
enum TVRemoteHold {
    /// When a hold last started or ended: the press that ends a hold isn't also taken as a short press.
    static var lastHold = Date.distantPast
    static var justHeld: Bool { Date().timeIntervalSince(lastHold) < 0.6 }
}

struct TVPlayPauseHold: UIViewRepresentable {
    let action: () -> Void
    /// A short press (only once it's clear it isn't a hold, so a hold never also counts as a short press).
    var tap: (() -> Void)? = nil
    /// The remote button held (multiview: select, for a tile's panel).
    var pressType: UIPress.PressType = .playPause

    func makeUIView(context: Context) -> HoldView {
        let view = HoldView()
        view.action = action
        view.tap = tap
        view.pressType = pressType
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: HoldView, context: Context) {
        view.action = action
        view.tap = tap
    }

    final class HoldView: UIView {
        var action: (() -> Void)?
        var tap: (() -> Void)?
        var pressType: UIPress.PressType = .playPause
        private var recognizer: UILongPressGestureRecognizer?
        private var tapRecognizer: UITapGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            if let tapRecognizer { tapRecognizer.view?.removeGestureRecognizer(tapRecognizer) }
            recognizer = nil
            tapRecognizer = nil
            guard let window else { return }
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.allowedPressTypes = [NSNumber(value: pressType.rawValue)]
            hold.minimumPressDuration = 0.6
            hold.cancelsTouchesInView = false
            window.addGestureRecognizer(hold)
            recognizer = hold
            guard tap != nil else { return }
            let press = UITapGestureRecognizer(target: self, action: #selector(tapped))
            press.allowedPressTypes = [NSNumber(value: pressType.rawValue)]
            press.cancelsTouchesInView = false
            press.require(toFail: hold)
            window.addGestureRecognizer(press)
            tapRecognizer = press
        }

        @objc private func tapped() {
            guard !TVRemoteHold.justHeld else { return }
            tap?()
        }

        @objc private func held(_ g: UILongPressGestureRecognizer) {
            switch g.state {
            case .began:
                TVRemoteHold.lastHold = Date()
                action?()
            case .ended, .cancelled:
                // Only after a hold began (a short press ends as .failed and stays a short press).
                TVRemoteHold.lastHold = Date()
            default: break
            }
        }
    }
}

/// Clicks of the remote's left/right (the clickpad's edge or the arrow buttons), not swipes: `onMoveCommand` can't
/// tell them apart, so a light swipe used to flip streams (2.66). Calls back with -1 for left, 1 for right.
struct TVArrowClick: UIViewRepresentable {
    let action: (Int) -> Void

    func makeUIView(context: Context) -> ClickView {
        let view = ClickView()
        view.action = action
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ClickView, context: Context) { view.action = action }

    final class ClickView: UIView {
        var action: ((Int) -> Void)?
        private var recognizers: [UITapGestureRecognizer] = []

        override func didMoveToWindow() {
            super.didMoveToWindow()
            recognizers.forEach { $0.view?.removeGestureRecognizer($0) }
            recognizers = []
            guard let window else { return }
            for (type, d) in [(UIPress.PressType.leftArrow, -1), (.rightArrow, 1)] {
                let r = UITapGestureRecognizer(target: self, action: d < 0 ? #selector(left) : #selector(right))
                r.allowedPressTypes = [NSNumber(value: type.rawValue)]
                r.cancelsTouchesInView = false
                window.addGestureRecognizer(r)
                recognizers.append(r)
            }
        }

        @objc private func left() { action?(-1) }
        @objc private func right() { action?(1) }
    }
}
