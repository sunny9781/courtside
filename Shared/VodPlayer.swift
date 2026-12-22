import Foundation
import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
import AVKit
#endif
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

/// The film and episode player (3.35, like Android's VodPlayer.kt): its own player, separate from the live one, so
/// films can be paused, moved back and forward, and given another audio language or subtitles. VLC plays every
/// container providers use (mp4, mkv, avi…). The live stream has already stopped (VodStore.beforePlay), so this is
/// the only connection. Saves where you are every 10 seconds and on closing; the next episode starts by itself.
@MainActor
final class VodPlayerController: ObservableObject {
    static let shared = VodPlayerController()

    struct Track: Identifiable, Hashable {
        let id: Int32
        let name: String
    }

    @Published private(set) var play: VodPlay?
    /// The episode on screen (moves on as the next ones play).
    @Published private(set) var episode: VodEpisode?
    @Published private(set) var position = 0   // ms
    @Published private(set) var duration = 0   // ms
    @Published private(set) var playing = false
    @Published private(set) var buffering = true
    @Published private(set) var failed: String?
    @Published private(set) var audioTracks: [Track] = []
    @Published private(set) var subtitleTracks: [Track] = []
    @Published private(set) var audioTrack: Int32 = -1
    @Published private(set) var subtitleTrack: Int32 = -1
    /// "1080p", "4K"… once the picture is known.
    @Published private(set) var resolution = ""

    let view: PlatformView
    private var timer: Timer?
    private var url: URL?
    private var lastSaved = Date.distantPast
    private var reopened = false
    private var started = false
    /// 3.152: paused with its connection closed (the app is in the background, or the Mac asleep). Play opens it again
    /// at the same spot.
    private var released = false
    /// A seek asked for before the film reported its length.
    private var pendingSeek: Int?

    #if os(iOS) && canImport(VLCKitSPM)
    // 3.62 (as Android 3.40): on iPhone and iPad, films in a container Apple's player reads (mp4, m4v, mov, m3u8) play
    // through AVPlayer so they can float in Picture in Picture; the rest (mkv, avi, ts…) stay on VLC, which has none.
    // If AVPlayer can't play one, it opens again on VLC at the same spot.
    private let av = AVPlayer()
    private let avView = FilmAVView()
    private let vlcView = UIView()
    private var pip: AVPictureInPictureController?
    private var pipDelegate: FilmPiPDelegate?
    private var pipObservation: NSKeyValueObservation?
    private var forceVLC = false
    @Published private(set) var usingAV = false
    @Published private(set) var pipPossible = false
    @Published private(set) var pipActive = false
    private(set) var pipStarting = false
    /// 3.62: the Chromecast's name while the film plays there (the phone's player is stopped meanwhile).
    @Published private(set) var castingTo: String?
    #endif

    #if canImport(VLCKitSPM)
    private let player = VLCMediaPlayer()
    #else
    private let player = AVPlayer()
    private let layer = AVPlayerLayer()
    #endif

    private init() {
        view = PlatformView()
        #if os(macOS)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        #else
        view.backgroundColor = .black
        #endif
        #if os(iOS) && canImport(VLCKitSPM)
        for v in [vlcView, avView] as [UIView] {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            v.backgroundColor = .black
            v.isUserInteractionEnabled = false
            view.addSubview(v)
        }
        avView.isHidden = true
        avView.playerLayer.player = av
        avView.playerLayer.videoGravity = .resizeAspect
        player.drawable = vlcView
        if AVPictureInPictureController.isPictureInPictureSupported(),
           let pip = AVPictureInPictureController(playerLayer: avView.playerLayer) {
            let delegate = FilmPiPDelegate(owner: self)
            pip.delegate = delegate
            // Swipe up to leave the app while a film plays → it floats.
            pip.canStartPictureInPictureAutomaticallyFromInline = true
            pipDelegate = delegate
            self.pip = pip
            pipObservation = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
                let possible = c.isPictureInPicturePossible
                Task { @MainActor in self?.pipPossible = possible }
            }
        }
        #elseif canImport(VLCKitSPM)
        player.drawable = view
        #else
        layer.player = player
        layer.videoGravity = .resizeAspect
        #if os(macOS)
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        #else
        view.layer.addSublayer(layer)
        #endif
        #endif
    }

    /// Starts a film or an episode (with the ones after it).
    func open(_ p: VodPlay) {
        stopPlayer()
        play = p
        episode = p.episode
        reopened = false
        #if os(iOS) && canImport(VLCKitSPM)
        forceVLC = false
        // A Chromecast already connected: the film goes straight to the TV.
        if CastManager.shared.isCasting { position = p.startAt; sendToCast(); return }
        #endif
        start(p.url, at: p.startAt)
    }

    private func start(_ u: URL, at ms: Int) {
        url = u
        failed = nil
        buffering = true
        playing = false
        started = false
        position = ms
        duration = 0
        resolution = ""
        audioTracks = []; subtitleTracks = []
        openedAt = Date()
        released = false
        #if os(iOS) && canImport(VLCKitSPM)
        usingAV = !forceVLC && Self.avPlays(u)
        avView.isHidden = !usingAV
        vlcView.isHidden = usingAV
        if usingAV {
            if player.media != nil { player.stop(); player.media = nil }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            av.replaceCurrentItem(with: AVPlayerItem(url: u))
            // 3.67: defer seek until .readyToPlay (avTick) so remote HTTP streams don't drop an early seek.
            if ms > 0 { pendingSeek = ms }
            av.play()
            startTimer()
            return
        }
        av.replaceCurrentItem(with: nil)
        #endif
        #if canImport(VLCKitSPM)
        let media = VLCMedia(url: u)
        media.addOption(":network-caching=3000")
        if ms > 0 { media.addOption(":start-time=\(Double(ms) / 1000)") }
        player.media = media
        player.play()
        #else
        player.replaceCurrentItem(with: AVPlayerItem(url: u))
        if ms > 0 { player.seek(to: CMTime(value: CMTimeValue(ms), timescale: 1000)) }
        player.play()
        #endif
        startTimer()
    }

    private var openedAt = Date.distantPast

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard play != nil else { return }
        #if os(iOS) && canImport(VLCKitSPM)
        if castingTo != nil { castTick(); return }
        if usingAV { avTick(); return }
        #endif
        #if canImport(VLCKitSPM)
        let state = player.state
        let t = Int(player.time.intValue)
        let len = Int(player.media?.length.intValue ?? 0)
        // 3.67: only assign @Published properties when values change so paused films don't redraw SwiftUI twice a second.
        if len > 0 && len != duration { duration = len }
        if t > 0 && t != position { position = t }
        let isPlaying = player.isPlaying
        if isPlaying != playing { playing = isPlaying }
        let isBuffering = state == .opening || (state == .buffering && !isPlaying)
        if isBuffering != buffering { buffering = isBuffering }
        if isPlaying && !started {
            started = true
            readTracks()
            if let s = pendingSeek { pendingSeek = nil; seek(to: s) }
        }
        if started && resolution.isEmpty {
            let size = player.videoSize
            if size.height > 0 { resolution = Self.label(width: Int(size.width), height: Int(size.height)) }
        }
        if state == .ended || (state == .stopped && started && duration > 0 && duration - position < 5000) {
            finished()
            return
        }
        // 3.67: VLC often stays .stopped briefly while opening slow streams; give it 5 s before treating as failure.
        if state == .error || (state == .stopped && !started && Date().timeIntervalSince(openedAt) >= 5) {
            failedToPlay()
            return
        }
        #else
        let t = player.currentTime().seconds
        if t.isFinite { position = Int(t * 1000) }
        if let d = player.currentItem?.duration.seconds, d.isFinite { duration = Int(d * 1000) }
        playing = player.timeControlStatus == .playing
        buffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if playing { started = true }
        if player.currentItem?.status == .failed { failedToPlay(); return }
        if duration > 0 && position >= duration - 500 && started && !playing { finished(); return }
        #endif
        if Date().timeIntervalSince(lastSaved) >= 10 && started { save() }
    }

    private static func label(width: Int, height: Int) -> String {
        let h = max(height, width * 9 / 16)
        if width >= 3200 || h >= 2000 { return "4K" }
        if h >= 1000 { return "1080p" }
        if h >= 700 { return "720p" }
        return "\(height)p"
    }

    private func readTracks() {
        #if canImport(VLCKitSPM)
        func tracks(_ names: [Any]?, _ ids: [Any]?) -> [Track] {
            let n = names as? [String] ?? []
            let i = (ids as? [NSNumber] ?? []).map(\.int32Value)
            return zip(i, n).map { Track(id: $0, name: $1) }
        }
        audioTracks = tracks(player.audioTrackNames, player.audioTrackIndexes).filter { $0.id >= 0 }
        subtitleTracks = tracks(player.videoSubTitlesNames, player.videoSubTitlesIndexes).filter { $0.id >= 0 }
        audioTrack = player.currentAudioTrackIndex
        subtitleTrack = player.currentVideoSubTitleIndex
        #endif
    }

    /// One reopen at the same spot, then a message (like Android).
    private func failedToPlay() {
        #if os(iOS) && canImport(VLCKitSPM)
        if usingAV, let url {
            // Apple's player can't read this one: VLC plays it (no Picture in Picture then).
            ConnLog.add("Film: AVPlayer couldn't play it; using VLC")
            forceVLC = true
            start(url, at: position)
            return
        }
        #endif
        guard let url, !reopened else {
            timer?.invalidate()
            buffering = false
            failed = "This film couldn't be played. The provider may not have it right now."
            ConnLog.add("Film didn't play (\(play?.key ?? "?"))")
            return
        }
        reopened = true
        ConnLog.add("Film stopped; opening it again (\(play?.key ?? "?"))")
        start(url, at: position)
    }

    /// The film or episode ended: the next episode plays, or the player closes.
    private func finished() {
        save(ended: true)
        guard let p = play, !p.next.isEmpty else { close(); return }
        let (e, u) = p.next[0]
        let rest = Array(p.next.dropFirst())
        let nextPlay = VodPlay(item: p.item, title: p.title, url: u, key: e.key, startAt: 0, episode: e, next: rest)
        ConnLog.add("Next episode \(e.id)")
        play = nextPlay
        episode = e
        reopened = false
        VodStore.shared.playing = nextPlay
        #if os(iOS) && canImport(VLCKitSPM)
        forceVLC = false
        if castingTo != nil { position = 0; sendToCast(); return }
        #endif
        start(u, at: 0)
    }

    private func save(ended: Bool = false) {
        guard let p = play else { return }
        lastSaved = Date()
        let len = duration > 0 ? duration : (episode?.durationSecs ?? 0) * 1000
        VodStore.shared.saveProgress(p, episode: episode, position: ended ? len : position, duration: len)
    }

    // MARK: Controls

    func togglePause() {
        #if os(iOS) && canImport(VLCKitSPM)
        if castingTo != nil { CastManager.shared.filmTogglePause(); return }
        #endif
        if released, let url { start(url, at: position); return }
        #if os(iOS) && canImport(VLCKitSPM)
        if usingAV {
            if av.timeControlStatus == .paused { av.play() } else { av.pause(); save() }
            return
        }
        #endif
        #if canImport(VLCKitSPM)
        if player.isPlaying { player.pause(); save() } else { player.play() }
        #else
        if player.timeControlStatus == .playing { player.pause(); save() } else { player.play() }
        #endif
    }

    func pause() {
        #if os(iOS) && canImport(VLCKitSPM)
        if castingTo != nil { save(); return }   // the TV carries on
        av.pause()
        #endif
        #if canImport(VLCKitSPM)
        if player.isPlaying { player.pause() }
        #else
        player.pause()
        #endif
        save()
    }

    /// Moves `seconds` back (negative) or forward.
    func skip(_ seconds: Int) {
        seek(to: position + seconds * 1000)
    }

    func seek(to ms: Int) {
        let target = max(0, duration > 0 ? min(ms, duration - 2000) : ms)
        #if os(iOS) && canImport(VLCKitSPM)
        if castingTo != nil { position = target; CastManager.shared.filmSeek(to: target); return }
        #endif
        if released { position = target; return }
        guard started else { pendingSeek = target; return }
        position = target
        #if os(iOS) && canImport(VLCKitSPM)
        if usingAV { av.seek(to: CMTime(value: CMTimeValue(target), timescale: 1000)); return }
        #endif
        #if canImport(VLCKitSPM)
        player.time = VLCTime(int: Int32(clamping: target))
        #else
        player.seek(to: CMTime(value: CMTimeValue(target), timescale: 1000))
        #endif
    }

    func setAudio(_ id: Int32) {
        #if os(iOS) && canImport(VLCKitSPM)
        if usingAV { selectAV(.audible, id); audioTrack = id; return }
        #endif
        #if canImport(VLCKitSPM)
        player.currentAudioTrackIndex = id
        audioTrack = id
        #endif
    }

    /// -1 turns subtitles off.
    func setSubtitle(_ id: Int32) {
        #if os(iOS) && canImport(VLCKitSPM)
        if usingAV { selectAV(.legible, id); subtitleTrack = id; return }
        #endif
        #if canImport(VLCKitSPM)
        player.currentVideoSubTitleIndex = id
        subtitleTrack = id
        #endif
    }

    /// Plays the next episode now.
    func nextEpisode() {
        guard play?.next.isEmpty == false else { return }
        save()
        finished()
    }

    /// Saves where you are and closes the player.
    func close() {
        #if os(iOS) && canImport(VLCKitSPM)
        if castingTo != nil {
            if play != nil { save() }
            castingTo = nil
            CastManager.shared.onFilmFinished = nil
            CastManager.shared.onFilmError = nil
            CastManager.shared.stopFilm()
        }
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        #endif
        if play != nil, started { save() }
        stopPlayer()
        play = nil
        episode = nil
        VodStore.shared.playing = nil
    }

    /// 3.152: pauses, saves your place and closes the connection, so a film left paused on a sleeping Apple TV, phone or
    /// Mac doesn't use up the account's stream. Play carries on from the same spot.
    func release() {
        guard play != nil, !released, failed == nil else { return }
        #if os(iOS) && canImport(VLCKitSPM)
        if castingTo != nil { save(); return }
        #endif
        if let s = pendingSeek { position = s; pendingSeek = nil }
        if started { save() }
        stopPlayer()
        buffering = false
        released = true
    }

    private func stopPlayer() {
        released = false
        timer?.invalidate()
        timer = nil
        #if os(iOS) && canImport(VLCKitSPM)
        av.replaceCurrentItem(with: nil)
        #endif
        #if canImport(VLCKitSPM)
        if player.media != nil {
            player.stop()
            player.media = nil
            ConnLog.add("Closed film")
        }
        #else
        player.replaceCurrentItem(with: nil)
        #endif
        playing = false
    }

    /// The app went to the background: pause, save and close the connection (`release`).
    func pauseAndSave() {
        guard play != nil else { return }
        #if os(iOS) && canImport(VLCKitSPM)
        if castingTo != nil { save(); return }
        if usingAV {
            // 3.62: it may be floating in Picture in Picture (which starts as you swipe up): checked a moment later.
            save()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if !self.pipActive && !self.pipStarting && UIApplication.shared.applicationState == .background { self.release() }
            }
            return
        }
        #endif
        release()
    }

    /// Chips under the title: resolution and the sound, when known.
    var infoChips: [String] {
        var out: [String] = []
        if !resolution.isEmpty { out.append(resolution) }
        if let a = audioTracks.first(where: { $0.id == audioTrack }), audioTracks.count > 1 { out.append(a.name) }
        return out
    }
}

#if os(iOS) && canImport(VLCKitSPM)
// MARK: iPhone/iPad: Apple's player, Picture in Picture and Chromecast (3.62)

extension VodPlayerController {
    /// Containers AVPlayer reads; everything else goes to VLC.
    static func avPlays(_ u: URL) -> Bool {
        ["mp4", "m4v", "mov", "m3u8"].contains(u.pathExtension.lowercased())
    }

    fileprivate func avTick() {
        guard let item = av.currentItem else { return }
        let t = av.currentTime().seconds
        if t.isFinite && t > 0 { let ms = Int(t * 1000); if ms != position { position = ms } }
        let d = item.duration.seconds
        if d.isFinite && d > 0 { let ms = Int(d * 1000); if ms != duration { duration = ms } }
        let isPlaying = av.timeControlStatus == .playing
        if isPlaying != playing { playing = isPlaying }
        let isBuffering = av.timeControlStatus == .waitingToPlayAtSpecifiedRate || item.status == .unknown
        if isBuffering != buffering { buffering = isBuffering }
        if item.status == .failed { failedToPlay(); return }
        if item.status == .readyToPlay, let s = pendingSeek { pendingSeek = nil; seek(to: s) }
        if isPlaying && !started {
            started = true
            readAVTracks(item)
        }
        if started && resolution.isEmpty {
            let size = item.presentationSize
            if size.height > 0 { resolution = Self.label(width: Int(size.width), height: Int(size.height)) }
        }
        if started && duration > 0 && position >= duration - 1000 && av.timeControlStatus == .paused && !pipActive {
            finished(); return
        }
        if Date().timeIntervalSince(lastSaved) >= 10 && started { save() }
    }

    private func readAVTracks(_ item: AVPlayerItem) {
        let asset = item.asset
        Task { @MainActor in
            let audio = try? await asset.loadMediaSelectionGroup(for: .audible)
            let subs = try? await asset.loadMediaSelectionGroup(for: .legible)
            guard av.currentItem === item else { return }
            audioTracks = (audio?.options ?? []).enumerated().map { Track(id: Int32($0.offset), name: $0.element.displayName) }
            subtitleTracks = (subs?.options ?? []).enumerated().map { Track(id: Int32($0.offset), name: $0.element.displayName) }
            if let audio, let on = item.currentMediaSelection.selectedMediaOption(in: audio),
               let i = audio.options.firstIndex(of: on) { audioTrack = Int32(i) }
            if let subs, let on = item.currentMediaSelection.selectedMediaOption(in: subs),
               let i = subs.options.firstIndex(of: on) { subtitleTrack = Int32(i) } else { subtitleTrack = -1 }
        }
    }

    fileprivate func selectAV(_ kind: AVMediaCharacteristic, _ id: Int32) {
        guard let item = av.currentItem else { return }
        let asset = item.asset
        Task { @MainActor in
            guard let group = try? await asset.loadMediaSelectionGroup(for: kind) else { return }
            let option = id >= 0 && Int(id) < group.options.count ? group.options[Int(id)] : nil
            item.select(option, in: group)
        }
    }

    /// The Picture in Picture button on the film player.
    func startPictureInPicture() {
        guard usingAV, let pip, pip.isPictureInPicturePossible else { return }
        pip.startPictureInPicture()
    }

    fileprivate func pipChanged(active: Bool, starting: Bool) {
        pipActive = active
        pipStarting = starting
    }

    // MARK: Chromecast

    /// A Chromecast connected (or was already connected when the film opened): the film moves to the TV where you
    /// were, and the phone's player stops.
    func sendToCast() {
        guard let p = play, let name = CastManager.shared.deviceName else { return }
        let url = p.url   // `play` always holds the episode on screen (finished() moves it on)
        let at = position
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        timer?.invalidate()
        #if canImport(VLCKitSPM)
        if player.media != nil { player.stop(); player.media = nil }
        #endif
        av.replaceCurrentItem(with: nil)
        castingTo = name
        buffering = false
        failed = nil
        started = true
        CastManager.shared.onFilmFinished = { [weak self] in self?.finished() }
        CastManager.shared.onFilmError = { [weak self] ext in
            self?.failed = "The Chromecast couldn't play this video (it may not support the \(ext) format)."
        }
        CastManager.shared.castFilm(url, title: p.title, subtitle: episode.map { "\($0.label) · \($0.title)" },
                                    poster: p.item.posterURL, startMs: at)
        ConnLog.add("Film on Chromecast")
        startTimer()
    }

    /// The Chromecast disconnected: the film carries on here from where the TV was.
    func backFromCast() {
        guard castingTo != nil, let p = play else { return }
        castingTo = nil
        CastManager.shared.onFilmFinished = nil
        CastManager.shared.onFilmError = nil
        started = false
        start(p.url, at: position)
    }

    fileprivate func castTick() {
        let cast = CastManager.shared
        if cast.filmDuration > 0 && cast.filmDuration != duration { duration = cast.filmDuration }
        if cast.filmPosition != position { position = cast.filmPosition }
        if cast.filmPlaying != playing { playing = cast.filmPlaying }
        if cast.filmBuffering != buffering { buffering = cast.filmBuffering }
        if Date().timeIntervalSince(lastSaved) >= 10 { save() }
    }
}

/// A view whose layer is an AVPlayerLayer (Picture in Picture needs one).
final class FilmAVView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

final class FilmPiPDelegate: NSObject, AVPictureInPictureControllerDelegate {
    weak var owner: VodPlayerController?
    init(owner: VodPlayerController) { self.owner = owner }

    private func report(_ active: Bool, _ starting: Bool) {
        Task { @MainActor [weak owner] in owner?.pipChanged(active: active, starting: starting) }
    }
    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) { report(false, true) }
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { report(true, false) }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        report(false, false)
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { report(false, false) }
    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        // The film player is still open under it: going back to the app shows it.
        completionHandler(true)
    }
}
#endif

#if os(macOS)
struct VodVideoSurface: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        view.removeFromSuperview()
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        return container
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
#else
struct VodVideoSurface: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.isUserInteractionEnabled = false
        view.isUserInteractionEnabled = false
        view.removeFromSuperview()
        view.frame = container.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(view)
        return container
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
#endif

/// The parts of the player every app shows the same way: the progress line with times.
struct VodProgressLine: View {
    let position: Int
    let duration: Int
    var height: CGFloat = 6
    var font: Font = .system(size: 14, weight: .semibold)

    var body: some View {
        HStack(spacing: 14) {
            Text(vodClock(position)).font(font).monospacedDigit()
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule().fill(Theme.accent)
                        .frame(width: duration > 0 ? g.size.width * CGFloat(min(1, Double(position) / Double(duration))) : 0)
                }
            }
            .frame(height: height)
            Text(duration > 0 ? vodClock(duration) : "--:--").font(font).monospacedDigit()
        }
        .foregroundStyle(.white)
    }
}

/// A poster with a fallback when there's none (or it doesn't load), and a progress line when you've started it.
/// 3.87: uses LogoCache (background downsampled + memory/disk cached) instead of uncached AsyncImage, and drops
/// GeometryReader from the progress bar so Movies & TV Shows grids scroll smoothly at 60 fps.
struct VodPoster: View {
    let item: VodItem
    var progress: Double? = nil
    var corner: CGFloat = 10
    @State private var image: LogoPlatformImage?

    var body: some View {
        let shown = image ?? item.posterURL.flatMap { LogoCache.shared.cached($0) }
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: corner).fill(Theme.card)
            if let shown {
                #if canImport(UIKit)
                Image(uiImage: shown).resizable().aspectRatio(contentMode: .fill)
                #else
                Image(nsImage: shown).resizable().aspectRatio(contentMode: .fill)
                #endif
            } else {
                placeholder
            }
            if let progress, progress > 0 {
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.black.opacity(0.6))
                    Rectangle().fill(Theme.accent).scaleEffect(x: min(max(progress, 0), 1), y: 1, anchor: .leading)
                }
                .frame(height: 5)
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .task(id: item.posterURL) {
            guard image == nil, let url = item.posterURL else { return }
            if let found = await LogoCache.shared.load(url, maxPixelSize: 420) { image = found }
        }
    }

    private var placeholder: some View {
        VStack(spacing: 8) {
            Image(systemName: item.kind == .movie ? "film" : "tv")
                .font(.system(size: 30))
            Text(item.name)
                .font(.system(size: 14, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .padding(.horizontal, 8)
        }
        .foregroundStyle(Theme.muted)
    }
}
