import SwiftUI
import UIKit
import AVKit
import AVFoundation
import Combine

/// A view whose layer is an AVPlayerLayer.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Apple's player, used first on iPhone/iPad because it can do Picture in Picture (including automatically when
/// you swipe up to leave the app) and AirPlay video. Plays the provider's HLS (.m3u8) version of each channel.
@MainActor
final class AVEngine: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    static let shared = AVEngine()

    private(set) var status: PlaybackController.Status = .idle { willSet { if newValue != status { objectWillChange.send() } } }
    private(set) var resolution: String = "" { willSet { if newValue != resolution { objectWillChange.send() } } }
    private(set) var frameRate: Double = 0 { willSet { if newValue != frameRate { objectWillChange.send() } } }
    /// "HDR10", "HLG" or "Dolby Vision" from the video track's format (2.21); empty for SDR or not known yet.
    private(set) var dynamicRange: String = "" { willSet { if newValue != dynamicRange { objectWillChange.send() } } }
    private var rangeLookup: Task<Void, Never>?
    /// The video track's own frame rate, asked once per stream (2.90).
    private var fpsLookup: Task<Void, Never>?
    /// The sound ("Stereo", "5.1 Dolby"...), from the audio track's format.
    private(set) var audio: String = "" { willSet { if newValue != audio { objectWillChange.send() } } }
    /// The picture's shape (width ÷ height, pixel aspect included), 16:9 until the stream says otherwise. The video
    /// view is sized to it so turning the phone scales the picture evenly instead of stretching it (3.37).
    private(set) var aspect: CGFloat = 16 / 9 { willSet { if newValue != aspect { objectWillChange.send() } } }
    /// When the picture started playing (for "No sound").
    private var playingSince: Date?
    private var audioLookup: Task<Void, Never>?
    @Published private(set) var pipActive = false
    @Published private(set) var pipStarting = false

    /// 3.158: the audio languages and subtitles the channel sends, and which are on (-1 = no subtitles). Apple's player
    /// only lists what the provider's playlist names, so some channels offer more on VLC or on the TVs.
    private(set) var audioTracks: [LiveTrack] = [] { willSet { if newValue != audioTracks { objectWillChange.send() } } }
    private(set) var subtitleTracks: [LiveTrack] = [] { willSet { if newValue != subtitleTracks { objectWillChange.send() } } }
    private(set) var audioTrack: Int32 = -1 { willSet { if newValue != audioTrack { objectWillChange.send() } } }
    private(set) var subtitleTrack: Int32 = -1 { willSet { if newValue != subtitleTrack { objectWillChange.send() } } }
    private var audioGroup: AVMediaSelectionGroup?
    private var subtitleGroup: AVMediaSelectionGroup?
    /// The stream (its item) the tracks were asked for; a reopened stream is a new one.
    private weak var tracksItem: AVPlayerItem?
    private var pickedAudio: String?
    private var pickedSubtitle: String?   // "" = off

    /// Incoming speed, buffer, stalls and dropped frames for the on-screen readout (2.83).
    let live = LiveStats()
    private var liveBytes = LiveCounter()
    private var liveDropped = LiveCounter()
    private var liveProgress: Double = -1
    private var liveProgressAt = Date()
    let view = PlayerLayerView()
    let player = AVPlayer()
    private(set) var currentURL: URL?
    private var pip: AVPictureInPictureController?
    private var timer: Timer?
    /// Called when the floating window's "back to app" button is tapped, and when it's closed.
    var onPiPRestore: (() -> Void)?
    var onPiPClosed: (() -> Void)?
    private var restoring = false

    override init() {
        super.init()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true                      // AirPlay video
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        if AVPictureInPictureController.isPictureInPictureSupported(),
           let pip = AVPictureInPictureController(playerLayer: view.playerLayer) {
            pip.delegate = self
            pip.canStartPictureInPictureAutomaticallyFromInline = true   // swipe up to leave the app → floats
            self.pip = pip
        }
    }

    static var pipSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func play(_ url: URL, bufferMs: Int) {
        if url == currentURL, status != .idle, status != .ended {
            if case .failed = status {} else {
                if status == .paused { player.play() }
                return
            }
        }
        StreamStats.shared.begin(url)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        currentURL = url
        status = .opening
        resolution = ""
        frameRate = 0
        audio = ""
        dynamicRange = ""
        rangeLookup?.cancel()
        rangeLookup = nil
        fpsLookup?.cancel()
        fpsLookup = nil
        playingSince = nil
        audioLookup?.cancel()
        lastBufferMs = bufferMs
        freezeWatch.reset()
        droppedSince = nil
        live.reset()
        clearTracks()
        pickedAudio = nil
        pickedSubtitle = nil
        if player.currentItem != nil { ConnLog.add("Closed \(ConnLog.stream((player.currentItem?.asset as? AVURLAsset)?.url))") }
        ConnLog.add("Opened \(ConnLog.stream(url))")
        player.allowsExternalPlayback = true
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = Double(bufferMs) / 1000
        player.replaceCurrentItem(with: item)
        player.play()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.poll()
                if let item = self.player.currentItem {
                    // 2.85: a picture that stopped moving for over a second counts as a stall too.
                    let position = CMTimeGetSeconds(item.currentTime())
                    if position != self.liveProgress || self.status != .playing { self.liveProgress = position; self.liveProgressAt = Date() }
                    let frozen = self.status == .playing && Date().timeIntervalSince(self.liveProgressAt) > 1.2
                    self.live.tick(item: item, bytes: &self.liveBytes, dropped: &self.liveDropped,
                                   stalled: !self.resolution.isEmpty && (self.status == .buffering || frozen))
                }
                let picture = !self.resolution.isEmpty
                StreamStats.shared.tick(picture: picture, playing: picture && self.status == .playing,
                                        buffering: picture && self.status == .buffering)
                // 3.119: what the game screen's Stats for nerds keeps from this viewing.
                StreamStats.shared.note(bytes: self.liveBytes.total > 0 ? self.liveBytes.total : nil, resolution: self.resolution,
                                        fps: self.frameRate, audio: self.audio, hdr: self.dynamicRange)
            }
        }
    }

    /// Called when a stream keeps freezing even after restarting it, so the app can move to the next stream.
    var onRepeatedFreezing: (() -> Void)?
    private let freezeWatch = FreezeWatch()
    private var droppedSince: Date?
    private var lastReconnect = Date.distantPast
    private var lastBufferMs = 2000

    /// Starts the stream again without showing it (the resolution and frame rate stay as they were).
    private func restartQuietly() {
        guard let url = currentURL else { return }
        ConnLog.add("Opened \(ConnLog.stream(url)) again")
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = Double(lastBufferMs) / 1000
        player.replaceCurrentItem(with: item)
        player.play()
    }

    func togglePause() {
        if player.timeControlStatus == .paused { player.play() } else { player.pause() }
    }

    func stop() {
        StreamStats.shared.end()
        timer?.invalidate()
        timer = nil
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        if let url = currentURL { ConnLog.add("Closed \(ConnLog.stream(url))") }
        audioLookup?.cancel()
        audioLookup = nil
        rangeLookup?.cancel()
        rangeLookup = nil
        fpsLookup?.cancel()
        fpsLookup = nil
        audio = ""
        dynamicRange = ""
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentURL = nil
        status = .idle
        resolution = ""
        frameRate = 0
        clearTracks()
    }

    private func clearTracks() {
        audioTracks = []; subtitleTracks = []
        audioTrack = -1; subtitleTrack = -1
        audioGroup = nil; subtitleGroup = nil
        tracksItem = nil
    }

    /// Asked once per stream, once it plays; what was picked or remembered is set then.
    private func readTracks(_ item: AVPlayerItem) {
        guard tracksItem !== item else { return }
        tracksItem = item
        let asset = item.asset
        Task { @MainActor [weak self] in
            let sounds = try? await asset.loadMediaSelectionGroup(for: .audible)
            let texts = try? await asset.loadMediaSelectionGroup(for: .legible)
            guard let self, self.player.currentItem === item else { return }
            self.audioGroup = sounds
            self.subtitleGroup = texts
            func list(_ group: AVMediaSelectionGroup?) -> [LiveTrack] {
                (group?.options ?? []).enumerated()
                    .filter { !$0.element.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
                    .map { LiveTrack(id: Int32($0.offset), name: $0.element.displayName) }
            }
            self.audioTracks = list(sounds)
            self.subtitleTracks = list(texts)
            func on(_ group: AVMediaSelectionGroup?) -> Int32 {
                guard let group, let option = item.currentMediaSelection.selectedMediaOption(in: group),
                      let i = group.options.firstIndex(of: option) else { return -1 }
                return Int32(i)
            }
            self.audioTrack = on(sounds)
            self.subtitleTrack = on(texts)
            if self.audioTracks.count > 1, let wanted = self.audioTracks.first(where: { $0.name == self.pickedAudio })
                ?? LiveTrackChoice.audio(in: self.audioTracks), wanted.id != self.audioTrack { self.select(audio: wanted.id) }
            if self.pickedSubtitle == "" || (self.pickedSubtitle == nil && LiveTrackChoice.subtitles == .off) {
                if self.subtitleTrack >= 0 { self.select(subtitle: -1) }
            } else if let wanted = self.subtitleTracks.first(where: { $0.name == self.pickedSubtitle })
                ?? LiveTrackChoice.subtitle(in: self.subtitleTracks), wanted.id != self.subtitleTrack { self.select(subtitle: wanted.id) }
        }
    }

    private func select(audio id: Int32) {
        guard let item = player.currentItem, let group = audioGroup, group.options.indices.contains(Int(id)) else { return }
        item.select(group.options[Int(id)], in: group)
        audioTrack = id
    }

    private func select(subtitle id: Int32) {
        guard let item = player.currentItem, let group = subtitleGroup else { return }
        item.select(group.options.indices.contains(Int(id)) ? group.options[Int(id)] : nil, in: group)
        subtitleTrack = id
    }

    func setAudioTrack(_ id: Int32) {
        guard let track = audioTracks.first(where: { $0.id == id }) else { return }
        LiveTrackChoice.remember(audio: track)
        pickedAudio = track.name
        select(audio: id)
    }

    /// -1 turns subtitles off.
    func setSubtitleTrack(_ id: Int32) {
        let track = subtitleTracks.first { $0.id == id }
        LiveTrackChoice.remember(subtitle: track)
        pickedSubtitle = track?.name ?? ""
        select(subtitle: track == nil ? -1 : id)
    }

    /// The picture moved to another place on screen (full screen <-> mini player): attach the video layer to the
    /// player again and carry on if the move left it stopped.
    func surfaceMoved() {
        guard !pipActive, !pipStarting, currentURL != nil else { return }
        view.playerLayer.player = nil
        view.playerLayer.player = player
        if status != .paused, player.timeControlStatus == .paused { player.play() }
    }

    func startPictureInPicture() {
        guard let pip, pip.isPictureInPicturePossible else { return }
        pip.startPictureInPicture()
    }

    private func poll() {
        guard let item = player.currentItem else { return }
        switch item.status {
        case .failed:
            // It had been playing: the connection dropped, so open it again (every 3 s, up to 2 minutes) instead
            // of stopping.
            if !resolution.isEmpty, currentURL != nil {
                let now = Date()
                if droppedSince == nil { StreamStats.shared.dropped() }
                let since = droppedSince ?? now
                droppedSince = since
                if now.timeIntervalSince(since) < 120 {
                    status = .buffering
                    if now.timeIntervalSince(lastReconnect) >= 3 {
                        lastReconnect = now
                        ConnLog.add("Stream dropped: opening it again")
                        restartQuietly()
                    }
                    return
                }
            }
            status = .failed("This stream couldn't be opened.")
        case .readyToPlay:
            switch player.timeControlStatus {
            case .playing: status = .playing
            case .paused: status = .paused
            default: status = .buffering
            }
        default:
            status = .opening
        }
        if status == .playing { droppedSince = nil; readTracks(item) }
        let size = item.presentationSize
        if size.height > 0, size.width > 0 {
            let shape = min(max(size.width / size.height, 1), 2.5)
            if abs(shape - aspect) > 0.01 { aspect = shape }
        }
        if size.height > 0 {
            resolution = size.height >= 2000 ? "4K" : (size.height >= 1000 ? "1080p" : (size.height >= 700 ? "720p" : "\(Int(size.height))p"))
        }
        updateFrameRate(item)
        if dynamicRange.isEmpty, rangeLookup == nil, status == .playing,
           let track = item.tracks.first(where: { $0.assetTrack?.mediaType == .video })?.assetTrack {
            rangeLookup = Task { @MainActor [weak self] in
                guard let formats = try? await track.load(.formatDescriptions), !Task.isCancelled,
                      let label = Self.rangeLabel(formats) else { return }
                self?.dynamicRange = label
            }
        }
        // No sound 8 seconds into the picture: "No sound" (2.17, a dead audio feed), replaced if it turns up later.
        if status == .playing, !resolution.isEmpty {
            let since = playingSince ?? Date()
            playingSince = since
            if audio.isEmpty, Date().timeIntervalSince(since) > 8 { audio = StreamSections.noSound }
        }
        if audio.isEmpty || audio == StreamSections.noSound, audioLookup == nil || audioLookup?.isCancelled == true, status == .playing,
           let track = item.tracks.first(where: { $0.assetTrack?.mediaType == .audio })?.assetTrack {
            audioLookup = Task { @MainActor [weak self] in
                guard let formats = try? await track.load(.formatDescriptions), !Task.isCancelled,
                      let label = Self.soundLabel(formats) else { return }
                self?.audio = label
            }
        }
        // Hiccups are waited out with the connection open; only 10 seconds without progress reopens the stream.
        let watching = !resolution.isEmpty && (status == .playing || status == .buffering || status == .opening)
        switch freezeWatch.check(progress: player.currentTime().seconds, watching: watching) {
        case .restart: StreamStats.shared.froze(); restartQuietly()
        case .skip: onRepeatedFreezing?()
        case .none: break
        }
    }

    /// Frame rate (2.90). First the stream's own figure (the video track's nominal rate, or the FRAME-RATE the HLS
    /// playlist gives its variants). Streams that don't say get it counted from the picture, but only after 4 seconds
    /// of steady playing: Apple's count right after a stream opens covers the first couple of frames only, which is
    /// how 1080p games showed "1 fps" and "6 fps". Counts under 10 are ignored, and the rest snap to 24/25/30/50/60.
    private func updateFrameRate(_ item: AVPlayerItem) {
        guard frameRate == 0 else { return }
        if fpsLookup == nil, let asset = item.asset as? AVURLAsset {
            let track = item.tracks.first(where: { $0.assetTrack?.mediaType == .video })?.assetTrack
            let height = item.presentationSize.height
            guard track != nil || status == .playing else { return }
            fpsLookup = Task { @MainActor [weak self] in
                var fps = 0.0
                if let track, let rate = try? await track.load(.nominalFrameRate) { fps = Double(rate) }
                if fps <= 0, let variants = try? await asset.load(.variants) {
                    let rates = variants.compactMap { v -> (Double, Double)? in
                        guard let attrs = v.videoAttributes, let rate = attrs.nominalFrameRate, rate > 0 else { return nil }
                        return (Double(attrs.presentationSize.height), rate)
                    }
                    // The variant that matches the picture's height, else the best one.
                    fps = rates.first(where: { height > 0 && abs($0.0 - height) < 8 })?.1
                        ?? rates.max(by: { $0.0 < $1.0 })?.1 ?? 0
                }
                guard !Task.isCancelled, let self, self.frameRate == 0, let snapped = Self.snapFrameRate(fps) else { return }
                self.frameRate = snapped
            }
            return
        }
        guard status == .playing, let since = playingSince, Date().timeIntervalSince(since) >= 4,
              let counted = item.tracks.first(where: { $0.assetTrack?.mediaType == .video })?.currentVideoFrameRate,
              let snapped = Self.snapFrameRate(Double(counted)) else { return }
        frameRate = snapped
    }

    /// A frame rate as one of the usual ones (23.976, 24, 25, 29.97, 30, 50, 59.94, 60) when it's within 8% of it;
    /// over 61 is halved (interlaced streams count fields). Under 10 is nil: a count taken too early, not a real rate.
    nonisolated static func snapFrameRate(_ raw: Double) -> Double? {
        guard raw.isFinite, raw >= 10 else { return nil }
        let fps = raw > 61 ? raw / 2 : raw
        let usual = [23.976, 24, 25, 29.97, 30, 50, 59.94, 60]
        guard let nearest = usual.min(by: { abs($0 - fps) < abs($1 - fps) }) else { return fps }
        return abs(nearest - fps) / nearest <= 0.08 ? nearest : fps
    }

    /// HDR10 (PQ), HLG or Dolby Vision from the video format; nil for SDR.
    private static func rangeLabel(_ formats: [CMFormatDescription]) -> String? {
        guard let f = formats.first else { return nil }
        switch CMFormatDescriptionGetMediaSubType(f) {
        case kCMVideoCodecType_DolbyVisionHEVC, 0x64766131 /* dva1 */, 0x64766176 /* dvav */: return "Dolby Vision"
        default: break
        }
        let transfer = CMFormatDescriptionGetExtension(f, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
        if transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String) { return "HDR10" }
        if transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) { return "HLG" }
        return nil
    }

    /// "Stereo", "5.1 Dolby", "Dolby+" and so on, from the audio track's format (like the VLC label on the Mac).
    private static func soundLabel(_ formats: [CMFormatDescription]) -> String? {
        guard let f = formats.first else { return nil }
        let channels = Int(CMAudioFormatDescriptionGetStreamBasicDescription(f)?.pointee.mChannelsPerFrame ?? 0)
        let layout: String
        switch channels {
        case 0: layout = ""
        case 1: layout = "Mono"
        case 2: layout = "Stereo"
        case 6: layout = "5.1"
        case 8: layout = "7.1"
        default: layout = "\(channels) ch"
        }
        let codec: String
        switch CMFormatDescriptionGetMediaSubType(f) {
        case kAudioFormatAC3: codec = "Dolby"
        case kAudioFormatEnhancedAC3: codec = "Dolby+"
        default: codec = ""
        }
        let label = [layout, codec].filter { !$0.isEmpty }.joined(separator: " ")
        return label.isEmpty ? nil : label
    }

    // MARK: Picture in Picture

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in self.pipStarting = true }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in
            self.pipStarting = false
            self.pipActive = true
        }
    }

    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in self.pipStarting = false }
    }

    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in
            self.restoring = true
            self.onPiPRestore?()
            completionHandler(true)
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in
            self.pipActive = false
            self.pipStarting = false
            if !self.restoring { self.onPiPClosed?() }   // closed with the X: stop
            self.restoring = false
        }
    }
}

/// Picks the player for each stream: Apple's first (Picture in Picture, AirPlay, casting), VLC when a channel
/// won't play that way. Channels that needed VLC are remembered.
@MainActor
final class IOSPlayback: ObservableObject {
    static let shared = IOSPlayback()

    let av = AVEngine.shared
    let vlc = PlaybackController.shared
    @Published private(set) var usingVLC = false
    @Published private(set) var channelID: Int?
    private var vlcOnly: Set<Int> = Set(UserDefaults.standard.array(forKey: "vlcOnlyChannels") as? [Int] ?? [])
    private var fallback: Task<Void, Never>?
    /// No sound (multiview, 2.97: only the tile with the sound plays audio). Kept across streams until turned off.
    private(set) var muted = false
    private var bag: Set<AnyCancellable> = []

    private init() {
        // Re-publish changes from whichever player is in use.
        av.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        vlc.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
    }

    var status: PlaybackController.Status { usingVLC ? vlc.status : av.status }
    var resolution: String { usingVLC ? vlc.resolution : av.resolution }
    var frameRate: Double { usingVLC ? vlc.frameRate : av.frameRate }
    var dynamicRange: String { usingVLC ? "" : av.dynamicRange }
    var audio: String { usingVLC ? vlc.audio : av.audio }
    /// The picture's shape. VLC's size leaves out the pixel shape (1440×1080 broadcasts are 16:9), so it stays 16:9
    /// there; VLC still fits the picture inside.
    var aspect: CGFloat { usingVLC ? 16 / 9 : av.aspect }
    var live: LiveStats { usingVLC ? vlc.live : av.live }
    var audioTracks: [LiveTrack] { usingVLC ? vlc.audioTracks : av.audioTracks }
    var subtitleTracks: [LiveTrack] { usingVLC ? vlc.subtitleTracks : av.subtitleTracks }
    var audioTrack: Int32 { usingVLC ? vlc.audioTrack : av.audioTrack }
    var subtitleTrack: Int32 { usingVLC ? vlc.subtitleTrack : av.subtitleTrack }
    var hasTrackChoice: Bool { audioTracks.count > 1 || !subtitleTracks.isEmpty }
    func setAudioTrack(_ id: Int32) { if usingVLC { vlc.setAudioTrack(id) } else { av.setAudioTrack(id) } }
    func setSubtitleTrack(_ id: Int32) { if usingVLC { vlc.setSubtitleTrack(id) } else { av.setSubtitleTrack(id) } }
    var isActive: Bool { channelID != nil }
    var canPictureInPicture: Bool { !usingVLC && AVEngine.pipSupported }

    func play(_ channel: Channel, model: AppModel, bufferMs: Int) {
        if channelID == channel.id {
            switch status {
            case .failed, .ended, .idle: break
            default:
                if status == .paused { togglePause() }
                return
            }
        }
        stop()
        channelID = channel.id
        if vlcOnly.contains(channel.id) {
            startVLC(channel, model: model, bufferMs: bufferMs)
            return
        }
        guard let hls = model.streamURL(for: channel, hls: true) else { return }
        usingVLC = false
        av.player.isMuted = muted
        av.play(hls, bufferMs: bufferMs)
        // If Apple's player can't show a picture within 8 seconds (fails, never starts, or plays sound over a black
        // screen because it can't decode the video, as with some 4K channels), use VLC for this channel from now on.
        fallback = Task { [weak self] in
            for _ in 0..<16 {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, self.channelID == channel.id else { return }
                if self.av.status == .playing && !self.av.resolution.isEmpty { return }
                if case .failed = self.av.status { break }
            }
            guard let self, !Task.isCancelled, self.channelID == channel.id,
                  !(self.av.status == .playing && !self.av.resolution.isEmpty) else { return }
            self.vlcOnly.insert(channel.id)
            UserDefaults.standard.set(Array(self.vlcOnly), forKey: "vlcOnlyChannels")
            self.av.stop()
            // 3.152: the provider needs a moment to see the first connection gone (as when switching channels).
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, self.channelID == channel.id else { return }
            self.startVLC(channel, model: model, bufferMs: bufferMs)
        }
    }

    private func startVLC(_ channel: Channel, model: AppModel, bufferMs: Int) {
        guard let url = model.streamURL(for: channel, hls: false) else { return }
        usingVLC = true
        vlc.setMuted(muted)
        vlc.play(url, bufferMs: bufferMs)
    }

    func setMuted(_ on: Bool) {
        muted = on
        av.player.isMuted = on
        vlc.setMuted(on)
    }

    func togglePause() {
        if usingVLC { vlc.togglePause() } else { av.togglePause() }
    }

    func stop() {
        fallback?.cancel()
        av.stop()
        vlc.stop()
        channelID = nil
        usingVLC = false
    }
}

/// Multiview's tile 1 on iPhone/iPad (2.97): the stream already playing at the top, no reopen.
extension IOSPlayback: MultiviewPlayer {
    var isOpen: Bool { channelID != nil }
    var hasPicture: Bool { !resolution.isEmpty }
    var hasFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    func openTile(_ channel: Channel, model: AppModel, bufferMs: Int) -> Bool {
        play(channel, model: model, bufferMs: bufferMs)
        return true
    }
}

/// The video of whichever player is in use.
struct IOSVideo: View {
    @ObservedObject private var playback = IOSPlayback.shared

    var body: some View {
        // 3.37: the view takes the picture's own shape (centred, black around it) rather than the whole space. While
        // the phone turns, the space changes shape but the picture only grows or shrinks, so it never stretches.
        Group {
            if playback.usingVLC {
                IOSVideoSurface(view: playback.vlc.view)
            } else {
                IOSVideoSurface(view: playback.av.view)
            }
        }
        .aspectRatio(playback.aspect, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The AirPlay button.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Theme.accent)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
