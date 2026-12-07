import Foundation
import SwiftUI
import AVFoundation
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
    /// A seek asked for before the film reported its length.
    private var pendingSeek: Int?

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
        #if canImport(VLCKitSPM)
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
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard play != nil else { return }
        #if canImport(VLCKitSPM)
        let state = player.state
        let t = Int(player.time.intValue)
        let len = Int(player.media?.length.intValue ?? 0)
        if len > 0 { duration = len }
        if t > 0 { position = t }
        playing = player.isPlaying
        buffering = state == .opening || state == .buffering && !player.isPlaying
        if player.isPlaying && !started {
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
        if state == .error || (state == .stopped && !started) {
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
        #if canImport(VLCKitSPM)
        if player.isPlaying { player.pause(); save() } else { player.play() }
        #else
        if player.timeControlStatus == .playing { player.pause(); save() } else { player.play() }
        #endif
    }

    func pause() {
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
        guard started else { pendingSeek = target; return }
        position = target
        #if canImport(VLCKitSPM)
        player.time = VLCTime(int: Int32(clamping: target))
        #else
        player.seek(to: CMTime(value: CMTimeValue(target), timescale: 1000))
        #endif
    }

    func setAudio(_ id: Int32) {
        #if canImport(VLCKitSPM)
        player.currentAudioTrackIndex = id
        audioTrack = id
        #endif
    }

    /// -1 turns subtitles off.
    func setSubtitle(_ id: Int32) {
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
        if play != nil, started { save() }
        stopPlayer()
        play = nil
        episode = nil
        VodStore.shared.playing = nil
    }

    private func stopPlayer() {
        timer?.invalidate()
        timer = nil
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

    /// The app went to the background: pause and save (Android's onStop).
    func pauseAndSave() {
        guard play != nil else { return }
        pause()
    }

    /// Chips under the title: resolution and the sound, when known.
    var infoChips: [String] {
        var out: [String] = []
        if !resolution.isEmpty { out.append(resolution) }
        if let a = audioTracks.first(where: { $0.id == audioTrack }), audioTracks.count > 1 { out.append(a.name) }
        return out
    }
}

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
struct VodPoster: View {
    let item: VodItem
    var progress: Double? = nil
    var corner: CGFloat = 10

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: corner).fill(Theme.card)
            if let url = item.posterURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
            if let progress, progress > 0 {
                GeometryReader { g in
                    VStack {
                        Spacer()
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.black.opacity(0.6))
                            Rectangle().fill(Theme.accent).frame(width: g.size.width * progress)
                        }
                        .frame(height: 5)
                    }
                }
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: corner))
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
