import SwiftUI

/// 3.155 (Sunny): one audio language or subtitle the live channel sends, for the picker in full screen (Android's
/// LiveTracks.kt). Offered only when there is something to choose: two audio tracks or more, or any subtitles.
struct LiveTrack: Identifiable, Hashable {
    let id: Int32
    let name: String
}

/// What was picked last, used on the next channels too: the audio language, and subtitles on or off with their
/// language. Until something is picked, channels open exactly as before.
enum LiveTrackChoice {
    enum Subtitles: Int { case neverChosen, on, off }

    private static var store: UserDefaults { .standard }

    static var audioLanguage: String? {
        get { store.string(forKey: "liveAudioLanguage") }
        set { store.set(newValue, forKey: "liveAudioLanguage") }
    }
    static var subtitles: Subtitles {
        get { Subtitles(rawValue: store.integer(forKey: "liveSubtitles")) ?? .neverChosen }
        set { store.set(newValue.rawValue, forKey: "liveSubtitles") }
    }
    static var subtitleLanguage: String? {
        get { store.string(forKey: "liveSubtitleLanguage") }
        set { store.set(newValue, forKey: "liveSubtitleLanguage") }
    }

    /// The language in a track's name: "English", or "Track 1 - [English]" as VLC writes it. Nil when it says none.
    static func language(_ name: String) -> String? {
        if let open = name.lastIndex(of: "["), let close = name.lastIndex(of: "]"), open < close {
            return String(name[name.index(after: open)..<close])
        }
        let plain = name.lowercased()
        return ["track", "closed captions", "subtitles", "audio"].contains(where: plain.hasPrefix) ? nil : name
    }

    static func remember(audio track: LiveTrack) {
        if let language = language(track.name) { audioLanguage = language }
    }

    static func remember(subtitle track: LiveTrack?) {
        subtitles = track == nil ? .off : .on
        if let track { subtitleLanguage = language(track.name) }
    }

    /// The remembered audio language among these, when it's there.
    static func audio(in tracks: [LiveTrack]) -> LiveTrack? {
        audioLanguage.flatMap { wanted in tracks.first { same(language($0.name), wanted) } }
    }

    /// The subtitles to turn on for a channel: the remembered language, or ones that don't say their language
    /// (captions inside the picture usually don't).
    static func subtitle(in tracks: [LiveTrack]) -> LiveTrack? {
        guard subtitles == .on else { return nil }
        if let wanted = subtitleLanguage, let match = tracks.first(where: { same(language($0.name), wanted) }) { return match }
        return tracks.first { language($0.name) == nil }
    }

    private static func same(_ a: String?, _ b: String) -> Bool { a?.caseInsensitiveCompare(b) == .orderedSame }
}

#if !os(tvOS)
/// The picker on iPhone, iPad and Mac: a menu with a tick on what's playing.
struct LiveTrackMenu<Icon: View>: View {
    let audio: [LiveTrack]
    let audioOn: Int32
    let subtitles: [LiveTrack]
    let subtitleOn: Int32
    let pickAudio: (Int32) -> Void
    /// -1 = off.
    let pickSubtitle: (Int32) -> Void
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        Menu {
            if audio.count > 1 {
                Section("Audio") {
                    ForEach(audio) { t in line(t.name, on: t.id == audioOn) { pickAudio(t.id) } }
                }
            }
            if !subtitles.isEmpty {
                Section("Subtitles") {
                    line("Off", on: subtitleOn < 0) { pickSubtitle(-1) }
                    ForEach(subtitles) { t in line(t.name, on: t.id == subtitleOn) { pickSubtitle(t.id) } }
                }
            }
        } label: { icon() }
        .accessibilityLabel("Audio and subtitles")
    }

    private func line(_ name: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            if on { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
    }
}
#endif
