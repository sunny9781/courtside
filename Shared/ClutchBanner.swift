import SwiftUI

/// Clutch Alert (3.64, Sunny; 3.92 persistent with X dismiss + temporary 10s in Settings): a small banner in a corner
/// while you watch, when another game in a favourite sport is close near the end. Stays until dismissed, watched, or
/// the game stops being close — except in Settings, where it alerts temporarily for 10 seconds so it never blocks controls.
struct ClutchBanner: View {
    @Environment(AppModel.self) var model
    /// Apple TV: whether full screen is showing (Select watches, Right + Select dismisses).
    var fullScreen = false
    /// 3.92: in Settings, show temporarily for 10 seconds then hide so it doesn't block settings panels.
    var inSettings = false
    /// 3.92 (Apple TV full screen): true when the X dismiss button is highlighted (Right), false when Watch is highlighted.
    var dismissSelected = false
    @State private var hiddenInSettings = false

    var body: some View {
        if let g = model.clutch, !(inSettings && hiddenInSettings) {
            let away = g.away.abbr.isEmpty ? g.away.shortName : g.away.abbr
            let home = g.home.abbr.isEmpty ? g.home.shortName : g.home.abbr
            HStack(spacing: s(12)) {
                Image(systemName: "flame.fill").font(.system(size: f(20))).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: s(2)) {
                    Text("CLUTCH ALERT · \(g.league.name)").font(.system(size: f(11), weight: .bold)).foregroundStyle(Theme.accent)
                    // 3.118 Hide scores: the teams and "Close game" instead of the score (which the app no longer has).
                    Text(g.hasScore ? "\(away) \(g.away.score) – \(g.home.score) \(home)" : "\(away) at \(home) · Close game").font(.system(size: f(16), weight: .bold))
                        .foregroundStyle(Theme.text).lineLimit(1)
                    Text(g.statusText).font(.system(size: f(12))).foregroundStyle(Theme.soft).lineLimit(1)
                }
                #if os(tvOS)
                if fullScreen {
                    Text("Watch")
                        .font(.system(size: f(12), weight: .bold))
                        .foregroundStyle(!dismissSelected ? Theme.onAccent : Theme.text)
                        .padding(.horizontal, s(11)).padding(.vertical, s(5))
                        .background(Capsule().fill(!dismissSelected ? Theme.accent : Theme.raised))
                    Image(systemName: "xmark")
                        .font(.system(size: f(12), weight: .bold))
                        .foregroundStyle(dismissSelected ? Theme.onAccent : Theme.muted)
                        .frame(width: s(26), height: s(26))
                        .background(Circle().fill(dismissSelected ? Theme.accent : Theme.raised))
                } else {
                    Button { model.watchClutch() } label: {
                        Text("Watch").font(.system(size: f(12), weight: .bold))
                            .padding(.horizontal, s(10)).padding(.vertical, s(4))
                    }
                    .buttonStyle(TVPillButtonStyle())
                    Button { model.dismissClutch() } label: {
                        Image(systemName: "xmark").font(.system(size: f(12), weight: .bold))
                            .frame(width: s(24), height: s(24))
                    }
                    .buttonStyle(TVPillButtonStyle())
                }
                #else
                Button("Watch") { model.watchClutch() }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.accent))
                    .buttonStyle(.plain)
                Button { model.dismissClutch() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted)
                        .frame(width: 44, height: 44)   // 3.124: Apple's 44-point tap target (was 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                #endif
            }
            .padding(.horizontal, s(14))
            .padding(.vertical, s(10))
            // 3.124 (Sunny): the app's raised panel colour with an orange-to-pink edge, like the rest of Arena Night
            // (it was plain black with a thin orange line).
            .background(RoundedRectangle(cornerRadius: s(14)).fill(Color(hex: 0x241F3A).opacity(0.97)))
            .overlay(RoundedRectangle(cornerRadius: s(14)).strokeBorder(
                LinearGradient(colors: [Theme.accent, Theme.accentPink], startPoint: .leading, endPoint: .trailing), lineWidth: s(1.5)))
            .transition(.opacity)
            .task(id: "\(inSettings)|\(g.id)") {
                hiddenInSettings = false
                guard inSettings else { return }
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                hiddenInSettings = true
            }
        }
    }

    /// Text: Apple TV about double, never under 24 pt there (3.124, readable from the couch).
    private func f(_ v: CGFloat) -> CGFloat {
        #if os(tvOS)
        return max(v * 2, 24)
        #else
        return v
        #endif
    }

    /// Apple TV sizes are about double (10-foot screen).
    private func s(_ v: CGFloat) -> CGFloat {
        #if os(tvOS)
        return v * 2
        #else
        return v
        #endif
    }
}

/// 3.155 (Sunny): what a Clutch Alert looks like, in Settings › Clutch Alert: a small screen with a game on and the
/// banner in its corner. Made-up teams and a drawn court, no real logos. Only a picture: nothing in it can be picked.
struct ClutchPreview: View {
    @AppStorage(Prefs.hideScores) private var hideScores = false

    #if os(tvOS)
    private let k: CGFloat = 2
    #else
    private let k: CGFloat = 1
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * k) {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [Color(hex: 0x1B2A4A), Color(hex: 0x0E1526)], startPoint: .top, endPoint: .bottom)
                Canvas { ctx, size in court(ctx, size) }
                banner.padding(10 * k)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12 * k))
            .overlay(RoundedRectangle(cornerRadius: 12 * k).strokeBorder(Theme.border, lineWidth: k))
            Text("What it looks like while you watch (example teams).")
                .font(.system(size: k == 2 ? 23 : 12))
                .foregroundStyle(Theme.muted)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example of a Clutch Alert banner in the corner of the screen")
    }

    private var banner: some View {
        HStack(spacing: 8 * k) {
            Image(systemName: "flame.fill").font(.system(size: 15 * k)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: k) {
                Text("CLUTCH ALERT").font(.system(size: 9 * k, weight: .bold)).foregroundStyle(Theme.accent)
                Text(hideScores ? "OWLS at BEARS · Close game" : "OWLS 101 – 100 BEARS")
                    .font(.system(size: 12 * k, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1)
                Text("4th · 0:42").font(.system(size: 10 * k)).foregroundStyle(Theme.soft)
            }
            Text("Watch").font(.system(size: 10 * k, weight: .bold)).foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 9 * k).padding(.vertical, 4 * k)
                .background(Capsule().fill(Theme.accent))
        }
        .padding(.horizontal, 10 * k)
        .padding(.vertical, 7 * k)
        .background(RoundedRectangle(cornerRadius: 10 * k).fill(Color(hex: 0x241F3A).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 10 * k).strokeBorder(
            LinearGradient(colors: [Theme.accent, Theme.accentPink], startPoint: .leading, endPoint: .trailing), lineWidth: 1.5 * k))
        .fixedSize()
    }

    /// A basketball court seen from the stands, in faint lines.
    private func court(_ ctx: GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let line = GraphicsContext.Shading.color(.white.opacity(0.22))
        var floor = Path()
        floor.move(to: CGPoint(x: w * 0.20, y: h * 0.48))
        floor.addLine(to: CGPoint(x: w * 0.80, y: h * 0.48))
        floor.addLine(to: CGPoint(x: w * 1.02, y: h * 1.02))
        floor.addLine(to: CGPoint(x: -w * 0.02, y: h * 1.02))
        floor.closeSubpath()
        ctx.fill(floor, with: .color(Color(hex: 0xB9763F).opacity(0.38)))
        ctx.stroke(floor, with: line, lineWidth: 1.5 * k)
        var half = Path()
        half.move(to: CGPoint(x: w * 0.5, y: h * 0.48))
        half.addLine(to: CGPoint(x: w * 0.5, y: h))
        ctx.stroke(half, with: line, lineWidth: 1.5 * k)
        ctx.stroke(Path(ellipseIn: CGRect(x: w * 0.40, y: h * 0.65, width: w * 0.20, height: h * 0.18)), with: line, lineWidth: 1.5 * k)
        // The ball.
        let r = h * 0.028
        ctx.fill(Path(ellipseIn: CGRect(x: w * 0.56 - r, y: h * 0.58 - r, width: r * 2, height: r * 2)), with: .color(Color(hex: 0xE8853A)))
    }
}
