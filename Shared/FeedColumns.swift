import SwiftUI

/// 3.119: Stats for nerds on the game screen (Apple apps, like Android 3.116). Each feed row ends in five plain,
/// aligned columns (no chips) with their names in the time bar above: RES · MBPS · FPS · HDR · AUDIO.
/// Settings › Stats for nerds on game screens (on by default); off = the old 2 × 2 chips.
///
/// Honest numbers only. Nothing is tested in the background (most plans allow one connection; a probe would cut the
/// stream you're watching):
/// - The feed playing in the mini player: MBPS is live (1-minute average, orange), the rest as the player reports it.
/// - A feed played before: what it really played at. This session's readings first (AppModel.measured*), then its last
///   real play on this device of 30 s or more (StreamStats.measured, kept across restarts).
/// - Never played: only the resolution its name or category says, greyed; the other columns show "–".
/// A played feed with no HDR shows "SDR" (known), a never-played one "–" (not known).
enum FeedColumns {
    struct Spec {
        let res: CGFloat, mbps: CGFloat, fps: CGFloat, hdr: CGFloat, audio: CGFloat, gap: CGFloat
        let text: CGFloat, head: CGFloat
        /// Phones: short labels (fps rounded, "HDR", sound as 5.1 / 2.0 / Atmos).
        let compact: Bool
        var width: CGFloat { res + mbps + fps + hdr + audio + gap * 4 }
    }

    static let tv = Spec(res: 72, mbps: 60, fps: 66, hdr: 74, audio: 120, gap: 10, text: 20, head: 15, compact: false)
    static let mac = Spec(res: 42, mbps: 36, fps: 40, hdr: 46, audio: 72, gap: 6, text: 11.5, head: 9.5, compact: false)
    static let tablet = Spec(res: 44, mbps: 38, fps: 40, hdr: 46, audio: 70, gap: 6, text: 12, head: 9.5, compact: false)
    static let phone = Spec(res: 36, mbps: 28, fps: 20, hdr: 28, audio: 34, gap: 3, text: 11, head: 8.5, compact: true)

    static let dash = "–"

    static func hdrShort(_ hdr: String, compact: Bool) -> String {
        switch hdr {
        case "Dolby Vision": return "DV"
        case "HDR10": return compact ? "HDR" : "HDR10"
        default: return hdr
        }
    }

    /// Phones: just the channels ("5.1", "2.0") or Atmos; TVs and Mac: the whole label ("5.1 Dolby+").
    static func audioShort(_ audio: String, compact: Bool) -> String {
        guard compact else { return audio }
        if audio.contains("Atmos") { return "Atmos" }
        if audio.hasPrefix("Stereo") { return "2.0" }
        if audio.hasPrefix("Mono") { return "1.0" }
        return String(audio.split(separator: " ").first ?? Substring(audio))
    }

    static func fps(_ fps: Double, compact: Bool) -> String {
        compact || abs(fps - fps.rounded()) < 0.005 ? "\(Int(fps.rounded()))" : String(format: "%.2f", fps)
    }
}

/// The column names, in the guide's time bar above the rows.
struct FeedColumnsHeader: View {
    let spec: FeedColumns.Spec

    var body: some View {
        HStack(spacing: spec.gap) {
            head("RES", spec.res); head("MBPS", spec.mbps); head("FPS", spec.fps); head("HDR", spec.hdr); head("AUDIO", spec.audio)
        }
        .frame(width: spec.width, alignment: .leading)
    }

    private func head(_ t: String, _ w: CGFloat) -> some View {
        Text(t)
            .font(.system(size: spec.head, weight: .bold))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: w, alignment: .leading)
    }
}

/// One feed's columns. `nameQuality` = what its name says (shown greyed when it has never played). `live` = the
/// player's stats when this feed is the one playing (only that row reads the live speed).
struct FeedColumnsRow: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var stats = StreamStats.shared
    let channelID: Int
    let nameQuality: String
    let live: LiveStats?
    let spec: FeedColumns.Spec

    var body: some View {
        let past = stats.measured[channelID]
        let res = model.measuredQuality[channelID] ?? past.flatMap { $0.resolution.isEmpty ? nil : $0.resolution }
        let played = res != nil
        let fps = model.measuredFrameRate[channelID].flatMap { $0 >= 10 ? $0 : nil } ?? past.flatMap { $0.fps >= 10 ? $0.fps : nil }
        let hdr = model.measuredHDR[channelID].flatMap { $0.isEmpty ? nil : $0 } ?? past.flatMap { $0.hdr.isEmpty ? nil : $0.hdr }
        let audio = model.measuredAudio[channelID].flatMap { $0.isEmpty || $0 == StreamSections.noSound ? nil : $0 }
            ?? past.flatMap { $0.audio.isEmpty ? nil : $0.audio }
        // Live only for the feed in the player right now (and not in multiview, whose tiles aren't counted).
        let liveStats = Multiview.shared.active ? nil : live
        let faint = Theme.muted.opacity(0.6)
        let c = FeedColumns.self
        HStack(spacing: spec.gap) {
            cell(res ?? (nameQuality.isEmpty ? c.dash : nameQuality), spec.res,
                 !played ? (nameQuality.isEmpty ? faint : Theme.muted) : (res == "4K" ? Theme.accent : Theme.text),
                 bold: res == "4K")
            if let liveStats {
                LiveMbpsCell(stats: liveStats, spec: spec)
            } else {
                cell(past.map { String(format: "%.1f", $0.mbps) } ?? c.dash, spec.mbps, past == nil ? faint : Theme.text)
            }
            cell(fps.map { c.fps($0, compact: spec.compact) } ?? c.dash, spec.fps, fps == nil ? faint : Theme.text)
            cell(hdr.map { c.hdrShort($0, compact: spec.compact) } ?? (played ? "SDR" : c.dash), spec.hdr,
                 hdr != nil ? Theme.text : faint)
            cell(audio.map { c.audioShort($0, compact: spec.compact) } ?? c.dash, spec.audio, audio == nil ? faint : Theme.text)
        }
        .frame(width: spec.width, alignment: .leading)
    }

    private func cell(_ t: String, _ w: CGFloat, _ color: Color, bold: Bool = false) -> some View {
        Text(t)
            .font(.system(size: spec.text, weight: bold ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: w, alignment: .leading)
    }
}

/// The playing feed's speed, redrawn on its own as the player's stats change.
private struct LiveMbpsCell: View {
    @ObservedObject var stats: LiveStats
    let spec: FeedColumns.Spec

    var body: some View {
        let mbps = stats.avgMbps ?? stats.nowMbps
        Text(mbps.map { String(format: "%.1f", $0) } ?? "…")
            .font(.system(size: spec.text, weight: .semibold).monospacedDigit())
            .foregroundStyle(Theme.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: spec.mbps, alignment: .leading)
    }
}
