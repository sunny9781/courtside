import Foundation
import Combine
import AVFoundation
#if os(macOS)
import AppKit
typealias PlatformView = NSView
#else
import UIKit
typealias PlatformView = UIView
#endif
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

/// Wraps VLC when the VLCKit package is added to the project, and falls back to Apple's player otherwise.
@MainActor
final class PlaybackController: ObservableObject {
    enum Status: Equatable {
        case idle, opening, buffering, playing, paused, ended
        case failed(String)
    }

    // 3.37: the player state below is polled twice a second; only a real change redraws the views watching it
    // (setting the same value used to redraw every player bar, strip and tile on each poll).

    var status: Status = .idle { willSet { if newValue != status { objectWillChange.send() } } }
    var resolution: String = "" { willSet { if newValue != resolution { objectWillChange.send() } } }
    /// Frames per second of the current stream (0 until known), e.g. 59.94.
    var frameRate: Double = 0 { willSet { if newValue != frameRate { objectWillChange.send() } } }
    /// The sound: "Stereo", "5.1 Dolby", "5.1 Dolby+" (VLC engine only).
    var audio: String = "" { willSet { if newValue != audio { objectWillChange.send() } } }
    /// Sound is playing even if VLC can't name it (no "Stereo"/"5.1"): clears an earlier "No sound" for the channel.
    var soundHeard: Bool = false { willSet { if newValue != soundHeard { objectWillChange.send() } } }
    /// "HDR10", "HLG", "Dolby Vision" when the stream is HDR (Apple TV's HDR player only; VLC doesn't say).
    var dynamicRange: String = "" { willSet { if newValue != dynamicRange { objectWillChange.send() } } }
    /// 3.155: the audio languages and subtitles the channel sends, and which are on (-1 = no subtitles).
    private(set) var audioTracks: [LiveTrack] = [] { willSet { if newValue != audioTracks { objectWillChange.send() } } }
    private(set) var subtitleTracks: [LiveTrack] = [] { willSet { if newValue != subtitleTracks { objectWillChange.send() } } }
    private(set) var audioTrack: Int32 = -1 { willSet { if newValue != audioTrack { objectWillChange.send() } } }
    private(set) var subtitleTrack: Int32 = -1 { willSet { if newValue != subtitleTrack { objectWillChange.send() } } }
    /// There is something to choose.
    var hasTrackChoice: Bool { audioTracks.count > 1 || !subtitleTracks.isEmpty }
    /// Half-second ticks since this opening of the stream started playing: its tracks are only asked for after 2 seconds.
    private var trackPolls = 0
    /// What was picked on this channel, by name, so a stream that drops and opens again keeps it. Subtitle "" = off.
    private var pickedAudio: String?
    private var pickedSubtitle: String?
    /// The remembered choice has been set on this opening of the stream.
    private var audioApplied = false
    private var subtitleApplied = false
    /// Incoming speed, buffer, stalls and dropped frames for the on-screen readout (2.83).
    let live = LiveStats()
    private var liveBytes = LiveCounter()
    private var liveDropped = LiveCounter()
    /// Half-second ticks the current stream has been playing (to time the frame-rate check).
    private var playingPolls = 0
    /// Called when a stream starts or stops (the app uses it to re-check connections in use).
    var onChange: (() -> Void)?

    let view: PlatformView
    private var timer: Timer?
    /// The stream currently loaded, so asking for it again doesn't reconnect.
    private(set) var currentURL: URL?

    /// One player shared by the mini player and full screen, so switching between them never reconnects.
    static let shared = PlaybackController()

    static var usesVLC: Bool {
        #if canImport(VLCKitSPM)
        return true
        #else
        return false
        #endif
    }

    #if canImport(VLCKitSPM)
    private let player = VLCMediaPlayer()
    #if os(tvOS) && canImport(KSPlayer)
    /// Apple TV: 4K channels play with the HDR player (KSPlayer, see HDRPlayer), in the same view, so HDR reaches the
    /// TV as HDR (VLC turns it into a dark standard-range picture). Everything else stays on VLC.
    private let hdr = HDRPlayer()
    /// Streams the HDR player couldn't show this session: they go straight to VLC next time.
    private var hdrFailed: Set<URL> = []
    #endif
    #if os(tvOS)
    /// The current stream plays with the HDR player.
    @Published private(set) var usesHDRPlayer = false
    /// What the TV should switch to for it (frame rate, HDR), from the stream itself; applied in full screen.
    @Published private(set) var displayCriteria: AVDisplayCriteria?
    #endif
    #else
    private let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    #endif

    /// Apple TV has the HDR player (KSPlayer) for 4K.
    static var hasHDRPlayer: Bool {
        #if os(tvOS) && canImport(KSPlayer)
        return true
        #else
        return false
        #endif
    }

    /// Whether this player's viewings count towards the reliability dots. StreamStats follows one viewing at a time,
    /// so a second player (Apple TV multiview, 2.30) leaves it to the main one.
    private let measuresStats: Bool
    private var stats: StreamStats? { measuresStats ? StreamStats.shared : nil }
    /// No sound from this player (Apple TV multiview: only the tile with the sound plays audio).
    @Published private(set) var muted = false
    /// The muted volume still has to reach VLC (it only takes it once the sound output exists).
    private var volumeDirty = false

    init(measuresStats: Bool = true) {
        self.measuresStats = measuresStats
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
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
        #if os(macOS)
        playerLayer.frame = view.bounds
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(playerLayer)
        #else
        view.layer.addSublayer(playerLayer)
        #endif
        #endif
    }

    /// Called when a stream keeps freezing even after restarting it, so the app can move to the next stream.
    /// (Not called any more since 2.5: hiccups are waited out and dropped streams reconnect.)
    var onRepeatedFreezing: (() -> Void)?
    /// When the stream dropped after showing a picture and started being reopened (nil while it plays).
    private var droppedSince: Date?
    private var lastReconnect = Date.distantPast
    private let freezeWatch = FreezeWatch()
    private var lastBufferMs = 2000
    /// The next stream, waiting for the old one's connection to close (see open).
    private var pendingOpen: DispatchWorkItem?

    /// `hdrPlayer`: play with the HDR player (Apple TV, 4K channels), falling back to VLC on the same stream if it
    /// shows nothing.
    func play(_ url: URL, bufferMs: Int, hdrPlayer: Bool = false) {
        if url == currentURL, status != .idle, status != .ended {
            if case .failed = status {} else {
                if status == .paused { togglePause() }
                return
            }
        }
        freezeWatch.reset()
        droppedSince = nil
        stats?.begin(url)
        live.reset()
        pickedAudio = nil
        pickedSubtitle = nil
        #if os(tvOS) && canImport(KSPlayer)
        hdr.audioID = nil
        #endif
        #if os(tvOS) && canImport(KSPlayer)
        wantHDR = hdrPlayer && !hdrFailed.contains(url)
        #endif
        open(url, bufferMs: bufferMs, quiet: false)
    }

    #if os(tvOS) && canImport(KSPlayer)
    private var wantHDR = false
    #endif

    /// The stream dropped after it had shown a picture (the provider closed it, or the network went): open the same
    /// stream again instead of stopping, every 3 seconds for up to 2 minutes, showing it as buffering. The old
    /// connection is already gone, so this never makes two. False for a stream that never showed a picture (a
    /// stream that doesn't work, which should fail as before) or after 2 minutes of trying.
    private func reconnectAfterDrop() -> Bool {
        guard !resolution.isEmpty, currentURL != nil else { return false }
        let now = Date()
        if droppedSince == nil { stats?.dropped() }
        let since = droppedSince ?? now
        droppedSince = since
        guard now.timeIntervalSince(since) < 120 else { return false }
        status = .buffering
        if now.timeIntervalSince(lastReconnect) >= 3 {
            lastReconnect = now
            restartQuietly()
        }
        return true
    }

    /// Starts the stream again without showing it: keeps the resolution and frame rate shown as they were.
    private func restartQuietly() {
        guard let url = currentURL else { return }
        open(url, bufferMs: lastBufferMs, quiet: true)
    }

    /// When the last stream was closed, and how long to leave before the next one opens.
    private var closedAt = Date.distantPast
    private var closeGap = 0.0

    private func open(_ url: URL, bufferMs: Int, quiet: Bool) {
        lastBufferMs = bufferMs
        currentURL = url
        if !quiet {
            status = .opening
            onChange?()
            resolution = ""
            frameRate = 0
            audio = ""
            soundHeard = false
            dynamicRange = ""
            playingPolls = 0
            clearTracks()
        }
        trackPolls = 0
        audioApplied = false
        subtitleApplied = false
        // One connection at a time: close the old stream first and give the provider a moment to see it gone
        // before opening the next, so switching (or flipping quickly through channels) never counts as two.
        // Flipping fast only opens the channel you stop on.
        pendingOpen?.cancel()
        #if os(tvOS) && canImport(KSPlayer)
        let closingHDR = hdr.isOpen
        #else
        let closingHDR = false
        #endif
        if closeCurrent() { closedAt = Date(); closeGap = closingHDR ? 1.0 : 0.4 }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentURL == url else { return }
            self.pendingOpen = nil
            ConnLog.add("Opened \(ConnLog.stream(url))\(quiet ? " again (it froze)" : "")")
            let playURL = url
            #if canImport(VLCKitSPM)
            #if os(tvOS) && canImport(KSPlayer)
            self.usesHDRPlayer = self.wantHDR
            self.displayCriteria = nil
            if self.wantHDR {
                self.hdr.onVideoFormat = { [weak self] fps, isHDR, criteria in
                    guard let self, self.usesHDRPlayer else { return }
                    // 3.86: set displayCriteria BEFORE frameRate atomically during stream open so the TV switches HDMI
                    // mode ONCE while loading (never 2+ seconds later after video starts playing).
                    self.displayCriteria = isHDR ? criteria : nil
                    if fps > 0 { self.frameRate = fps }
                }
                self.hdr.open(playURL, bufferMs: bufferMs, in: self.view)
                return
            }
            #endif
            let media = VLCMedia(url: playURL)
            media.addOption(":network-caching=\(bufferMs)")
            self.player.media = media
            self.player.play()
            if self.muted { self.volumeDirty = true }
            #else
            let item = AVPlayerItem(url: playURL)
            item.preferredForwardBufferDuration = Double(bufferMs) / 1000
            self.player.replaceCurrentItem(with: item)
            self.player.play()
            #endif
        }
        pendingOpen = work
        // The HDR player's connection closes from its own thread: give it a little longer. 3.152: counted from when the
        // last stream closed, so flipping on before the next one opened doesn't skip the wait.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, closeGap - Date().timeIntervalSince(closedAt)), execute: work)
        startPolling()
    }

    /// Closes whatever stream is open (its network connection included). True if one was.
    @discardableResult
    private func closeCurrent() -> Bool {
        #if canImport(VLCKitSPM)
        var had = false
        #if os(tvOS) && canImport(KSPlayer)
        if hdr.isOpen {
            hdr.close()
            displayCriteria = nil
            had = true
        }
        #endif
        guard player.media != nil else {
            if had { ConnLog.add("Closed \(ConnLog.stream(currentURL)) (HDR player)") }
            return had
        }
        ConnLog.add("Closed \(ConnLog.stream(player.media?.url))")
        player.stop()
        player.media = nil
        return true
        #else
        guard player.currentItem != nil else { return false }
        ConnLog.add("Closed \(ConnLog.stream((player.currentItem?.asset as? AVURLAsset)?.url))")
        player.pause()
        player.replaceCurrentItem(with: nil)
        return true
        #endif
    }

    /// Opens the current stream again from scratch (Apple TV: after full screen, when the TV switching its
    /// refresh rate back can leave the picture black).
    func reload(bufferMs: Int) {
        guard let url = currentURL else { return }
        currentURL = nil
        #if os(tvOS) && canImport(KSPlayer)
        play(url, bufferMs: bufferMs, hdrPlayer: wantHDR)
        #else
        play(url, bufferMs: bufferMs)
        #endif
    }

    /// Turns this player's sound off or back on (Apple TV multiview). Plays on as before either way.
    func setMuted(_ on: Bool) {
        muted = on
        volumeDirty = true
        applyMute()
    }

    private func applyMute() {
        #if canImport(VLCKitSPM)
        #if os(tvOS) && canImport(KSPlayer)
        hdr.muted = muted
        #endif
        // VLC only keeps a volume once the stream's sound output exists, so while muted it's set again on each poll
        // (a reopened stream gets a fresh output).
        if let sound = player.audio as VLCAudio? {
            let target: Int32 = muted ? 0 : 100
            if sound.volume != target { sound.volume = target }
            volumeDirty = muted || sound.volume != target
        }
        #else
        player.isMuted = muted
        volumeDirty = false
        #endif
    }

    func togglePause() {
        #if canImport(VLCKitSPM)
        #if os(tvOS) && canImport(KSPlayer)
        if usesHDRPlayer {
            hdr.togglePause()
            return
        }
        #endif
        if player.isPlaying { player.pause() } else { player.play() }
        #else
        if player.rate > 0 { player.pause() } else { player.play() }
        #endif
    }

    /// The picture moved to another place on screen (iPhone: full screen <-> mini player): give VLC its view again
    /// and carry on if the move left it stopped.
    func surfaceMoved() {
        #if canImport(VLCKitSPM) && os(iOS)
        guard player.media != nil else { return }
        player.drawable = view
        if status == .playing, !player.isPlaying { player.play() }
        #endif
    }

    func stop() {
        stats?.end()
        timer?.invalidate()
        timer = nil
        pendingOpen?.cancel()
        pendingOpen = nil
        closeCurrent()
        currentURL = nil
        #if os(tvOS)
        usesHDRPlayer = false
        #endif
        clearTracks()
        status = .idle
        onChange?()
    }

    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.poll()
                self.feedLive()
                let picture = !self.resolution.isEmpty
                self.stats?.tick(picture: picture, playing: picture && self.status == .playing,
                                        buffering: picture && self.status == .buffering)
                // 3.119: what the game screen's Stats for nerds keeps from this viewing.
                self.stats?.note(bytes: self.liveBytes.total > 0 ? self.liveBytes.total : nil, resolution: self.resolution,
                                 fps: self.frameRate, audio: self.audio, hdr: self.dynamicRange)
            }
        }
    }

    private func poll() {
        // Between closing one stream and opening the next there's nothing to look at.
        if pendingOpen != nil { return }
        #if canImport(VLCKitSPM)
        #if os(tvOS) && canImport(KSPlayer)
        if usesHDRPlayer {
            pollHDR()
            return
        }
        #endif
        switch player.state {
        case .opening:
            status = .opening
        case .buffering:
            status = player.isPlaying ? .playing : .buffering
        case .playing:
            status = .playing
        case .paused:
            status = .paused
        case .error:
            if !reconnectAfterDrop() { status = .failed("This stream couldn't be opened. Try another stream for this game.") }
        case .ended:
            if !reconnectAfterDrop() { status = .ended }
        case .stopped:
            if status == .playing, !reconnectAfterDrop() { status = .ended }
        default:
            break
        }
        if status == .playing { droppedSince = nil }
        if muted || volumeDirty { applyMute() }
        let size = player.videoSize
        if size.height > 0 { resolution = Self.label(size.height) }
        // Hiccups are waited out with the connection open; only 10 seconds without progress reopens the stream.
        let watching = !resolution.isEmpty && (status == .playing || status == .buffering || status == .opening)
        switch freezeWatch.check(progress: Double(player.time.intValue), watching: watching) {
        case .restart: stats?.froze(); restartQuietly()
        case .skip: onRepeatedFreezing?()
        case .none: break
        }
        // Frame rate: asked once per stream, after it has been playing for 2 seconds (asking VLC for track
        // details while a stream is still starting up can crash).
        if status == .playing {
            playingPolls += 1
            if playingPolls == 4 && frameRate == 0, let fps = Self.videoFrameRate(player.media) { frameRate = fps }
            // 3.53: the codec, size and exact frame rate for the stats panel, asked at the same safe moment.
            if playingPolls >= 4 && playingPolls % 4 == 0 && live.video.isEmpty, let info = Self.videoInfo(player.media) {
                live.video = info + " (VLC)"
            }
            // Sound: asked every 2 seconds until VLC knows it. Still nothing after 8 seconds of picture: "No sound"
            // (2.17, a dead audio feed), replaced if the sound turns up later.
            // Sound VLC can't name (no channel count, a plain AAC/MP2 track, or no track details yet) still counts:
            // "No sound" only when there's no audio track and VLC has decoded no audio at all (2.50).
            if playingPolls >= 4 && playingPolls % 4 == 0 && (audio.isEmpty || audio == StreamSections.noSound) {
                if let sound = Self.soundLabel(player.media) { audio = sound }
                else if Self.hasSound(player.media) { audio = ""; soundHeard = true }
            }
            if playingPolls == 16 && audio.isEmpty && !Self.hasSound(player.media) { audio = StreamSections.noSound }
            trackPolls += 1
            if trackPolls >= 4 && trackPolls % 4 == 0 { readTracks() }
        }
        #else
        guard let item = player.currentItem else { return }
        switch item.status {
        case .failed:
            status = .failed("Apple's player can't play this stream. Add the VLCKit package in Xcode for the built-in VLC engine.")
        case .readyToPlay:
            switch player.timeControlStatus {
            case .playing: status = .playing
            case .paused: status = .paused
            default: status = .buffering
            }
        default:
            status = .opening
        }
        if item.presentationSize.height > 0 { resolution = Self.label(item.presentationSize.height) }
        #endif
    }

    // MARK: Audio languages and subtitles (3.155)

    private func clearTracks() {
        audioTracks = []; subtitleTracks = []
        audioTrack = -1; subtitleTrack = -1
    }

    /// Reads what the channel offers, every 2 seconds (captions inside the picture turn up late), and sets what was
    /// picked or remembered once per opening.
    private func readTracks() {
        #if canImport(VLCKitSPM)
        #if os(tvOS) && canImport(KSPlayer)
        if usesHDRPlayer {
            audioTracks = hdr.audioTracks
            audioTrack = hdr.audioTrackOn
            subtitleTracks = hdr.subtitleTracks
            subtitleTrack = -1
            return
        }
        #endif
        func tracks(_ names: [Any]?, _ ids: [Any]?) -> [LiveTrack] {
            zip((ids as? [NSNumber] ?? []).map(\.int32Value), names as? [String] ?? [])
                .filter { $0.0 >= 0 }.map { LiveTrack(id: $0.0, name: $0.1) }
        }
        audioTracks = tracks(player.audioTrackNames, player.audioTrackIndexes)
        subtitleTracks = tracks(player.videoSubTitlesNames, player.videoSubTitlesIndexes)
        if !audioApplied, audioTracks.count > 1 {
            audioApplied = true
            let wanted = picked(pickedAudio, in: audioTracks) ?? LiveTrackChoice.audio(in: audioTracks)
            if let wanted, wanted.id != player.currentAudioTrackIndex { player.currentAudioTrackIndex = wanted.id }
        }
        // (Not in multiview's other tiles, which share the screen.)
        if measuresStats, !subtitleApplied, !subtitleTracks.isEmpty {
            if pickedSubtitle == "" || (pickedSubtitle == nil && LiveTrackChoice.subtitles == .off) {
                subtitleApplied = true
                if player.currentVideoSubTitleIndex >= 0 { player.currentVideoSubTitleIndex = -1 }
            } else if let wanted = picked(pickedSubtitle, in: subtitleTracks) ?? wantedSubtitle {
                subtitleApplied = true
                if wanted.id != player.currentVideoSubTitleIndex { player.currentVideoSubTitleIndex = wanted.id }
            }
        }
        audioTrack = player.currentAudioTrackIndex
        subtitleTrack = player.currentVideoSubTitleIndex
        #endif
    }

    /// A pick made earlier on this channel: by name, or by language (VLC and the HDR player name tracks differently).
    private func picked(_ name: String?, in tracks: [LiveTrack]) -> LiveTrack? {
        guard let name, !name.isEmpty else { return nil }
        if let same = tracks.first(where: { $0.name == name }) { return same }
        guard let language = LiveTrackChoice.language(name) else { return nil }
        return tracks.first { LiveTrackChoice.language($0.name)?.caseInsensitiveCompare(language) == .orderedSame }
    }

    /// The remembered subtitles. On Apple TV they only last for the channel they were picked on; a pick VLC names in its
    /// own way still gets the channel's first subtitles.
    private var wantedSubtitle: LiveTrack? {
        #if os(tvOS)
        return pickedSubtitle == nil ? nil : subtitleTracks.first
        #else
        return LiveTrackChoice.subtitle(in: subtitleTracks)
        #endif
    }

    func setAudioTrack(_ id: Int32) {
        guard let track = audioTracks.first(where: { $0.id == id }), id != audioTrack else { return }
        LiveTrackChoice.remember(audio: track)
        pickedAudio = track.name
        audioTrack = id
        #if canImport(VLCKitSPM)
        #if os(tvOS) && canImport(KSPlayer)
        if usesHDRPlayer {
            // The HDR player takes its audio track when it opens a stream, so the stream is opened again with it.
            hdr.audioID = id
            restartQuietly()
            return
        }
        #endif
        player.currentAudioTrackIndex = id
        #endif
    }

    /// -1 turns subtitles off.
    func setSubtitleTrack(_ id: Int32) {
        let track = subtitleTracks.first { $0.id == id }
        #if os(tvOS) && canImport(KSPlayer)
        if usesHDRPlayer {
            // The HDR player can't draw subtitles: this channel carries on with VLC, which can (no HDR meanwhile). Only
            // for this channel, so subtitles once don't cost HDR everywhere.
            guard let track, let url = currentURL else { return }
            pickedSubtitle = track.name
            wantHDR = false
            open(url, bufferMs: lastBufferMs, quiet: true)
            return
        }
        #endif
        #if !os(tvOS)
        LiveTrackChoice.remember(subtitle: track)
        #endif
        pickedSubtitle = track?.name ?? ""
        subtitleTrack = track == nil ? -1 : id
        #if canImport(VLCKitSPM)
        player.currentVideoSubTitleIndex = track == nil ? -1 : id
        #endif
    }

    private var liveProgress: Double = -1
    private var liveProgressAt = Date()
    /// When the picture last moved on (any change of play position, a jump back after a reopen too).
    private func noteProgress(_ position: Double) {
        if position != liveProgress || status != .playing { liveProgress = position; liveProgressAt = Date() }
    }

    /// Hands the player's running totals (bytes downloaded, frames dropped) and buffer to the readout. Each stream
    /// opened (a reopen too) starts its own totals, so they're counted per source (see LiveCounter).
    private func feedLive() {
        guard currentURL != nil, pendingOpen == nil else { return }
        // 2.85: a stall is buffering, or a picture that stopped moving for over a second while the player still says
        // it's playing (the HDR player often does that, so Sunny saw stalls the readout didn't count).
        var stalled: Bool {
            guard !resolution.isEmpty else { return false }
            if status == .buffering { return true }
            return status == .playing && Date().timeIntervalSince(liveProgressAt) > 1.2
        }
        #if canImport(VLCKitSPM)
        #if os(tvOS) && canImport(KSPlayer)
        if usesHDRPlayer {
            noteProgress(hdr.playbackTime)
            let source = AnyHashable(hdr.openedAt)
            liveBytes.feed(source, hdr.bytesRead)
            liveDropped.feed(source, hdr.droppedFrames)
            live.tick(bytes: liveBytes.total, dropped: liveDropped.total, buffer: hdr.bufferedSeconds, stalled: stalled)
            return
        }
        #endif
        guard let media = player.media else { return }
        noteProgress(Double(player.time.intValue) / 1000)
        // VLCKit hands these over as 32-bit numbers, which wrap after 4 GB (a 4K stream does that in under an hour).
        let source = AnyHashable(ObjectIdentifier(media))
        liveBytes.feed(source, Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: media.numberOfReadBytesOnInput))), wraps32: true)
        liveDropped.feed(source, Int64(media.numberOfLostPictures))
        live.tick(bytes: liveBytes.total, dropped: liveDropped.total, buffer: nil, stalled: stalled)
        #else
        guard let item = player.currentItem else { return }
        noteProgress(CMTimeGetSeconds(item.currentTime()))
        live.tick(item: item, bytes: &liveBytes, dropped: &liveDropped, stalled: stalled)
        #endif
    }

    #if os(tvOS) && canImport(KSPlayer)
    /// The HDR player (4K channels): its state, size, frame rate and sound. If it shows no picture within 7 seconds
    /// (or fails before showing one), it is closed and, once its connection is gone, the same stream opens on VLC.
    private func pollHDR() {
        // (Not while reopening a stream that dropped: that one has worked, so it stays on the HDR player.)
        let noPicture = !hdr.hasShownPicture && droppedSince == nil
        if noPicture && (hdr.state == .failed || Date().timeIntervalSince(hdr.openedAt) > 7) {
            if let url = currentURL {
                hdrFailed.insert(url)
                wantHDR = false
                open(url, bufferMs: lastBufferMs, quiet: false)   // closes the HDR player first
            }
            return
        }
        switch hdr.state {
        case .opening: status = .opening
        case .buffering: status = .buffering
        case .playing: status = .playing
        case .paused: status = .paused
        case .ended:
            if !reconnectAfterDrop() { status = .ended }
        case .failed:
            if !reconnectAfterDrop() { status = .failed("This stream couldn't be opened. Try another stream for this game.") }
        }
        if status == .playing { droppedSince = nil }
        let height = hdr.videoHeight
        if height > 0 { resolution = Self.label(height) }
        let watching = !resolution.isEmpty && (status == .playing || status == .buffering)
        switch freezeWatch.check(progress: hdr.time, watching: watching) {
        case .restart: stats?.froze(); restartQuietly()
        case .skip: onRepeatedFreezing?()
        case .none: break
        }
        if status == .playing {
            playingPolls += 1
            // 3.86: KSPlayer's track metadata is safe to read immediately (no 2-second VLC delay).
            if frameRate == 0 {
                let fps = hdr.frameRate
                if fps > 0 { frameRate = fps }
            }
            if playingPolls >= 4 && (audio.isEmpty || audio == StreamSections.noSound), let sound = hdr.sound, !sound.isEmpty { audio = sound }
            if playingPolls == 16 && audio.isEmpty { audio = StreamSections.noSound }
            trackPolls += 1
            if trackPolls >= 4 && trackPolls % 4 == 0 { readTracks() }
            if playingPolls >= 4 && dynamicRange.isEmpty, let range = hdr.dynamicRangeLabel { dynamicRange = range }
            if playingPolls >= 4 && playingPolls % 4 == 0 && live.video.isEmpty {
                let info = hdr.videoInfo
                if !info.isEmpty { live.video = info + " (HDR player)" }
            }
        }
    }
    #endif

    #if canImport(VLCKitSPM)
    /// Is there any sound: an audio track in VLC's track details, or audio VLC has actually decoded.
    private static func hasSound(_ media: VLCMedia?) -> Bool {
        guard let media else { return false }
        if media.numberOfDecodedAudioBlocks > 0 { return true }
        let tracks = media.tracksInformation as? [[AnyHashable: Any]] ?? []
        return tracks.contains { ($0["type"] as? String) == "audio" }
    }

    /// The audio track as "Stereo", "5.1 Dolby" and so on, from VLC's track details.
    private static func soundLabel(_ media: VLCMedia?) -> String? {
        guard let tracks = media?.tracksInformation as? [[AnyHashable: Any]] else { return nil }
        for track in tracks where (track["type"] as? String) == "audio" {
            let channels = (track["channels_number"] as? NSNumber)?.intValue ?? 0
            let layout: String
            switch channels {
            case 0: layout = ""
            case 1: layout = "Mono"
            case 2: layout = "Stereo"
            case 6: layout = "5.1"
            case 8: layout = "7.1"
            default: layout = "\(channels) ch"
            }
            // VLC's codec code is four letters packed into a number, first letter lowest.
            var codec = ""
            if let raw = (track["codec"] as? NSNumber)?.uint32Value {
                let bytes = [raw & 0xff, (raw >> 8) & 0xff, (raw >> 16) & 0xff, (raw >> 24) & 0xff]
                let fourcc = String(bytes: bytes.map { UInt8($0) }, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? ""
                switch fourcc {
                case "a52": codec = "Dolby"
                case "eac3": codec = "Dolby+"
                case "dts": codec = "DTS"
                case "mlp", "trhd": codec = "TrueHD"
                default: codec = ""
                }
            }
            let label = [layout, codec].filter { !$0.isEmpty }.joined(separator: " ")
            return label.isEmpty ? nil : label
        }
        return nil
    }

    /// Reads the video track's frame rate. Interlaced TV streams often report double (100 for 50i), so
    /// anything over 60 is halved.
    /// 3.53, for the stats panel: "HEVC · 1920×1080 · 59.94 fps" from VLC's track details.
    private static func videoInfo(_ media: VLCMedia?) -> String? {
        guard let tracks = media?.tracksInformation as? [[AnyHashable: Any]] else { return nil }
        for track in tracks where (track["type"] as? String) == "video" {
            // VLC's four-letter codes are stored lowest byte first.
            let code = (track["codec"] as? NSNumber)?.uint32Value ?? 0
            let chars = String(bytes: [0, 8, 16, 24].map { UInt8((code >> $0) & 0xFF) }, encoding: .ascii) ?? ""
            let codec: String
            switch chars {
            case "h264", "avc1", "avc3": codec = "H.264"
            case "hevc", "hvc1", "hev1": codec = "HEVC"
            case "mpgv", "mp2v": codec = "MPEG-2"
            case "av01": codec = "AV1"
            case "VP90", "vp09": codec = "VP9"
            default: codec = chars.trimmingCharacters(in: .whitespaces).isEmpty ? "?" : chars
            }
            let width = (track["width"] as? NSNumber)?.intValue ?? 0
            let height = (track["height"] as? NSNumber)?.intValue ?? 0
            let num = (track["frame_rate_num"] as? NSNumber)?.doubleValue ?? 0
            let den = (track["frame_rate_den"] as? NSNumber)?.doubleValue ?? 0
            let fps = num > 0 && den > 0 ? String(format: "%.2f fps", num / den) : ""
            return [codec, height > 0 ? "\(width)×\(height)" : "", fps].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return nil
    }

    private static func videoFrameRate(_ media: VLCMedia?) -> Double? {
        guard let tracks = media?.tracksInformation as? [[AnyHashable: Any]] else { return nil }
        for track in tracks where (track["type"] as? String) == "video" {
            let num = (track["frame_rate_num"] as? NSNumber)?.doubleValue ?? 0
            let den = (track["frame_rate_den"] as? NSNumber)?.doubleValue ?? 0
            guard num > 0, den > 0 else { continue }
            var fps = num / den
            if fps > 61 { fps /= 2 }
            return fps
        }
        return nil
    }
    #endif

    /// "60 fps", "59.94 fps", "23.98 fps": the true rate (3.57, Sunny), whole numbers only when it is one. 2.79 to
    /// 3.56 rounded (59.94 showed as 60), which hid the difference between channels.
    static func fpsLabel(_ fps: Double) -> String {
        guard fps > 0 else { return "" }
        if abs(fps - fps.rounded()) < 0.005 { return "\(Int(fps.rounded())) fps" }
        return String(format: "%.2f fps", fps)
    }

    private static func label(_ height: CGFloat) -> String {
        if height >= 2000 { return "4K" }
        if height >= 1000 { return "1080p" }
        if height >= 700 { return "720p" }
        return "\(Int(height))p"
    }
}

/// A running total from a player's counter (bytes read, frames dropped), across reopens: each new source (a new VLC
/// media, a new HDR player) counts again from 0, and its growth is added on.
struct LiveCounter {
    private var source: AnyHashable?
    private var last: Int64 = 0
    private(set) var total: Int64 = 0

    mutating func feed(_ source: AnyHashable, _ value: Int64, wraps32: Bool = false) {
        if source != self.source { self.source = source; last = 0 }
        var grew = value - last
        if grew < 0 { grew = wraps32 ? grew + (1 << 32) : value }
        total += grew
        last = value
    }
}
