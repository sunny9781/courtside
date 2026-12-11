import Foundation
import SwiftUI
import AVFoundation

/// 2.83: live playback stats for the on-screen readout (Settings › Playback › Playback stats on screen): how fast the
/// stream is arriving, how much is buffered, stalls and dropped frames. To tell a slow or throttled connection (the
/// speed falls and the buffer runs out) from the stream or the box (speed steady, but stalls or dropped frames).
/// Same maths as Android's LiveStats.kt. Its own object so only the readout redraws twice a second.
@MainActor
final class LiveStats: ObservableObject {
    /// Megabits per second over the last 2 seconds (nil until known).
    @Published private(set) var nowMbps: Double?
    /// Average and lowest 2-second speed over the last minute.
    @Published private(set) var avgMbps: Double?
    @Published private(set) var lowMbps: Double?
    /// Seconds buffered ahead (nil when the player doesn't say: VLC).
    @Published private(set) var bufferSeconds: Double?
    @Published private(set) var stallCount = 0
    @Published private(set) var stallSeconds = 0
    /// Frames dropped in the last 10 seconds (nil when the player doesn't say).
    @Published private(set) var droppedRecent: Int?
    /// 3.53: the video as the stream describes it ("HEVC · 1920×1080 · 59.94 fps") and which player plays it, to tell
    /// apart two channels that both show "1080p 60 fps". Empty until known.
    @Published var video = ""

    private var samples: [(t: Date, bytes: Int64)] = []
    private var dropSamples: [(t: Date, total: Int64)] = []
    private var stalls: [(start: Date, end: Date?)] = []

    /// A new stream: start counting again.
    func reset() {
        samples = []; dropSamples = []; stalls = []
        nowMbps = nil; avgMbps = nil; lowMbps = nil; bufferSeconds = nil
        stallCount = 0; stallSeconds = 0; droppedRecent = nil; video = ""
    }

    /// Every half second while a stream is open. `bytes` and `dropped` are running totals for this stream.
    /// `stalled`: it had shown a picture and is buffering now.
    func tick(bytes: Int64?, dropped: Int64?, buffer: Double?, stalled: Bool) {
        let now = Date()
        if let bytes {
            samples.append((now, bytes))
            while samples.count > 2, now.timeIntervalSince(samples[0].t) > 60.5 { samples.removeFirst() }
            let last = samples[samples.count - 1]
            // 3.71: 6-second rolling window smooths out normal HLS/TS buffer bursts instead of flashing 0.0 Mb/s.
            nowMbps = (samples.last(where: { now.timeIntervalSince($0.t) >= 6 }) ?? samples.last(where: { now.timeIntervalSince($0.t) >= 2 }))
                .map { Self.mbps($0, last) }
            let first = samples[0]
            avgMbps = last.t.timeIntervalSince(first.t) >= 5 ? Self.mbps(first, last) : nil
            var low: Double?
            var j = 0
            for i in samples.indices {
                while j < samples.count && samples[j].t.timeIntervalSince(samples[i].t) < 6 { j += 1 }
                if j >= samples.count { break }
                let r = Self.mbps(samples[i], samples[j])
                low = min(low ?? r, r)
            }
            lowMbps = low
        }
        if let dropped {
            dropSamples.append((now, dropped))
            while dropSamples.count > 2, now.timeIntervalSince(dropSamples[0].t) > 10 { dropSamples.removeFirst() }
            droppedRecent = Int(max(0, dropped - dropSamples[0].total))
        }
        bufferSeconds = buffer.map { max(0, $0) }

        let open = stalls.last.map { $0.end == nil } ?? false
        if stalled && !open { stalls.append((now, nil)) }
        if !stalled && open { stalls[stalls.count - 1].end = now }
        stalls.removeAll { s in s.end.map { now.timeIntervalSince($0) > 300 } ?? false }
        stallCount = stalls.count
        let since = now.addingTimeInterval(-300)
        stallSeconds = Int(stalls.reduce(0) { sum, s in sum + max(0, (s.end ?? now).timeIntervalSince(max(s.start, since))) })
    }

    private static func mbps(_ a: (t: Date, bytes: Int64), _ b: (t: Date, bytes: Int64)) -> Double {
        let s = b.t.timeIntervalSince(a.t)
        return s <= 0 ? 0 : Double(b.bytes - a.bytes) * 8 / s / 1_000_000
    }

    static func label(_ mbps: Double?) -> String { mbps.map { String(format: "%.1f", $0) } ?? "…" }
}

extension LiveStats {
    /// Apple's player (iPhone, and the Apple apps without VLC): bytes and dropped frames from the access log, the
    /// buffer from what's loaded ahead.
    func tick(item: AVPlayerItem, bytes: inout LiveCounter, dropped: inout LiveCounter, stalled: Bool) {
        let events = item.accessLog()?.events ?? []
        let source = AnyHashable(ObjectIdentifier(item))
        bytes.feed(source, events.reduce(Int64(0)) { $0 + max(0, $1.numberOfBytesTransferred) })
        dropped.feed(source, Int64(events.reduce(0) { $0 + max(0, $1.numberOfDroppedVideoFrames) }))
        let now = item.currentTime()
        let ahead = item.loadedTimeRanges.map { $0.timeRangeValue }
            .first { $0.containsTime(now) }
            .map { CMTimeGetSeconds(CMTimeRangeGetEnd($0)) - CMTimeGetSeconds(now) }
        tick(bytes: bytes.total, dropped: dropped.total, buffer: ahead, stalled: stalled)
    }
}

/// The readout in a corner of full screen (2.83; 3.71: compact and semi-transparent).
struct LiveStatsBox: View {
    @ObservedObject var stats: LiveStats
    var scale: CGFloat = 1

    var body: some View {
        let amber = Color.orange
        let bufferLow = (stats.bufferSeconds ?? 0) < 3
        let slow = (stats.nowMbps ?? 0) >= 0 && (stats.avgMbps ?? 0) > 0 && (stats.nowMbps ?? 0) < stats.avgMbps! * 0.6 && bufferLow
        VStack(alignment: .leading, spacing: 2 * scale) {
            Text("Incoming \(LiveStats.label(stats.nowMbps)) Mb/s")
                .font(.system(size: 12 * scale, weight: .semibold)).foregroundStyle(slow ? amber : .white)
            Text("1 min: avg \(LiveStats.label(stats.avgMbps)) · low \(LiveStats.label(stats.lowMbps)) Mb/s")
                .font(.system(size: 10.5 * scale)).foregroundStyle(.white.opacity(0.68))
            if let buffer = stats.bufferSeconds {
                Text("Buffer \(String(format: "%.1f", buffer)) s")
                    .font(.system(size: 11.5 * scale)).foregroundStyle(buffer < 1 ? amber : .white)
            }
            Text("Stalls \(stats.stallCount) in 5 min" + (stats.stallSeconds > 0 ? " (\(stats.stallSeconds) s)" : ""))
                .font(.system(size: 11.5 * scale)).foregroundStyle(stats.stallCount > 0 ? amber : .white)
            if let dropped = stats.droppedRecent {
                Text("Dropped \(dropped) frames in 10 s")
                    .font(.system(size: 11.5 * scale)).foregroundStyle(dropped > 0 ? amber : .white)
            }
            if !stats.video.isEmpty {
                Text("Video \(stats.video)")
                    .font(.system(size: 10.5 * scale)).foregroundStyle(.white.opacity(0.68))
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 10 * scale)
        .padding(.vertical, 7 * scale)
        .background(.black.opacity(0.52), in: RoundedRectangle(cornerRadius: 10 * scale))
        .overlay(RoundedRectangle(cornerRadius: 10 * scale).stroke(.white.opacity(0.12), lineWidth: 1))
        .allowsHitTesting(false)
    }
}
