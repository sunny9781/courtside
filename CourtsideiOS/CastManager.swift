import SwiftUI
import UIKit
import GoogleCast

/// Chromecast, through Google's Cast toolkit and its standard media receiver. When a Chromecast is connected,
/// streams play on the TV (using the provider's HLS version of the channel) instead of on the phone.
@MainActor
final class CastManager: NSObject, ObservableObject, GCKSessionManagerListener, GCKRemoteMediaClientListener {
    static let shared = CastManager()

    /// The Chromecast's name while connected.
    @Published private(set) var deviceName: String?
    /// What's on the Chromecast right now.
    @Published private(set) var castingTitle: String?

    /// Whether Google's Cast toolkit was started this time (it isn't after it crashed the app while starting).
    private(set) static var isSetUp = false
    /// Saved while the Cast toolkit starts: still there at the next launch means it crashed the app.
    static let startingKey = "castStarting"
    /// Cast was switched off after it crashed the app while starting (Settings can switch it back on).
    static let disabledKey = "castDisabled"
    /// The build that was running when Cast was switched off.
    static let disabledBuildKey = "castDisabledBuild"

    /// Starts Cast once the app has finished launching (Google's recommended moment). If starting it crashed the app
    /// last time, it stays off so the app still opens, and Settings says so.
    static func setUp() {
        let defaults = UserDefaults.standard
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        if defaults.bool(forKey: startingKey) {
            defaults.set(false, forKey: startingKey)
            defaults.set(true, forKey: disabledKey)
            defaults.set(build, forKey: disabledBuildKey)
        } else if defaults.bool(forKey: disabledKey), defaults.string(forKey: disabledBuildKey) != build {
            // A new version may have fixed what crashed: try Cast again once.
            defaults.set(false, forKey: disabledKey)
        }
        guard !isSetUp, !defaults.bool(forKey: disabledKey) else { return }
        defaults.set(true, forKey: startingKey)
        defaults.synchronize()
        let criteria = GCKDiscoveryCriteria(applicationID: kGCKDefaultMediaReceiverApplicationID)
        let options = GCKCastOptions(discoveryCriteria: criteria)
        options.physicalVolumeButtonsWillControlDeviceVolume = true
        options.startDiscoveryAfterFirstTapOnCastButton = true
        GCKCastContext.setSharedInstanceWith(options)
        GCKCastContext.sharedInstance().sessionManager.add(shared)
        isSetUp = true
        // Discovery and resuming a session happen in the first seconds: still running after 10, Cast is fine.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            UserDefaults.standard.set(false, forKey: startingKey)
        }
    }

    /// Settings › Playback: switch Cast back on after it was turned off (takes effect next launch).
    static func enableAgain() {
        UserDefaults.standard.set(false, forKey: disabledKey)
    }

    var isCasting: Bool { deviceName != nil }

    func cast(_ url: URL, title: String, subtitle: String) {
        guard Self.isSetUp, let client = GCKCastContext.sharedInstance().sessionManager.currentCastSession?.remoteMediaClient else { return }
        let metadata = GCKMediaMetadata(metadataType: .generic)
        metadata.setString(title, forKey: kGCKMetadataKeyTitle)
        metadata.setString(subtitle, forKey: kGCKMetadataKeySubtitle)
        let info = GCKMediaInformationBuilder(contentURL: url)
        info.streamType = .live
        info.contentType = "application/x-mpegURL"
        info.metadata = metadata
        let request = GCKMediaLoadRequestDataBuilder()
        request.mediaInformation = info.build()
        request.autoplay = true
        filmLoaded = false
        client.loadMedia(with: request.build())
        castingTitle = title
    }

    // MARK: Films (3.62, as Android 3.40)

    /// A film loaded by `castFilm` played to its end (the film player saves it as watched and moves on).
    var onFilmFinished: (() -> Void)?
    /// The Chromecast couldn't play the film; gets its file extension.
    var onFilmError: ((String) -> Void)?
    private var filmLoaded = false
    private var filmExt = ""
    private weak var listenedClient: GCKRemoteMediaClient?

    private var client: GCKRemoteMediaClient? {
        guard Self.isSetUp else { return nil }
        return GCKCastContext.sharedInstance().sessionManager.currentCastSession?.remoteMediaClient
    }

    /// Plays a film or an episode on the Chromecast from `startMs` (buffered, so it can be paused and moved).
    func castFilm(_ url: URL, title: String, subtitle: String?, poster: URL?, startMs: Int) {
        guard let client else { return }
        if listenedClient !== client { client.add(self); listenedClient = client }
        let metadata = GCKMediaMetadata(metadataType: .movie)
        metadata.setString(title, forKey: kGCKMetadataKeyTitle)
        if let subtitle, !subtitle.isEmpty { metadata.setString(subtitle, forKey: kGCKMetadataKeySubtitle) }
        if let poster { metadata.addImage(GCKImage(url: poster, width: 480, height: 720)) }
        let ext = url.pathExtension.lowercased()
        let info = GCKMediaInformationBuilder(contentURL: url)
        info.streamType = .buffered
        switch ext {
        case "m3u8": info.contentType = "application/x-mpegURL"
        case "mkv": info.contentType = "video/x-matroska"
        case "webm": info.contentType = "video/webm"
        case "ts": info.contentType = "video/mp2t"
        case "mov": info.contentType = "video/quicktime"
        default: info.contentType = "video/mp4"
        }
        info.metadata = metadata
        let request = GCKMediaLoadRequestDataBuilder()
        request.mediaInformation = info.build()
        request.autoplay = true
        request.startTime = Double(max(0, startMs)) / 1000
        filmLoaded = true
        filmExt = ext.isEmpty ? "this" : ext
        client.loadMedia(with: request.build())
        castingTitle = title
    }

    var filmPosition: Int { Int(((client?.approximateStreamPosition()) ?? 0) * 1000) }
    var filmDuration: Int {
        let d = client?.mediaStatus?.mediaInformation?.streamDuration ?? 0
        return d.isFinite && d > 0 ? Int(d * 1000) : 0
    }
    var filmPlaying: Bool { client?.mediaStatus?.playerState == .playing }
    var filmBuffering: Bool {
        let s = client?.mediaStatus?.playerState
        return s == .buffering || s == .loading
    }

    func filmTogglePause() {
        guard let client else { return }
        if client.mediaStatus?.playerState == .playing { client.pause() } else { client.play() }
    }

    func filmSeek(to ms: Int) {
        let options = GCKMediaSeekOptions()
        options.interval = Double(max(0, ms)) / 1000
        client?.seek(with: options)
    }

    /// The film player closed: the Chromecast stops the film (it stays connected).
    func stopFilm() {
        filmLoaded = false
        onFilmFinished = nil
        onFilmError = nil
        client?.stop()
        castingTitle = nil
    }

    nonisolated func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) {
        guard let status = mediaStatus, status.playerState == .idle else { return }
        let reason = status.idleReason
        Task { @MainActor in
            guard self.filmLoaded else { return }
            if reason == .finished {
                self.filmLoaded = false
                self.onFilmFinished?()
            } else if reason == .error {
                self.filmLoaded = false
                self.onFilmError?(self.filmExt)
            }
        }
    }

    func disconnect() {
        guard Self.isSetUp else { return }
        GCKCastContext.sharedInstance().sessionManager.endSessionAndStopCasting(true)
    }

    nonisolated func sessionManager(_ sessionManager: GCKSessionManager, didStart session: GCKCastSession) {
        let name = session.device.friendlyName ?? "Chromecast"
        Task { @MainActor in self.deviceName = name }
    }

    nonisolated func sessionManager(_ sessionManager: GCKSessionManager, didResumeCastSession session: GCKCastSession) {
        let name = session.device.friendlyName ?? "Chromecast"
        Task { @MainActor in self.deviceName = name }
    }

    nonisolated func sessionManager(_ sessionManager: GCKSessionManager, didEnd session: GCKCastSession, withError error: Error?) {
        Task { @MainActor in
            self.deviceName = nil
            self.castingTitle = nil
            self.filmLoaded = false
        }
    }
}

/// Google's Cast button (shows only when a Chromecast is on the network, and only when Cast started).
struct CastButton: View {
    var body: some View {
        if CastManager.isSetUp { GoogleCastButton() }
    }
}

private struct GoogleCastButton: UIViewRepresentable {
    func makeUIView(context: Context) -> GCKUICastButton {
        let button = GCKUICastButton(frame: CGRect(x: 0, y: 0, width: 28, height: 28))
        button.tintColor = .white
        return button
    }
    func updateUIView(_ uiView: GCKUICastButton, context: Context) {}
}
