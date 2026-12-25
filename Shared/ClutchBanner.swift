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
        if let alert = model.startAlert {
            banner(heading: "STARTING NOW · \(alert.league)", main: alert.title, detail: "The game you asked about", id: alert.id)
        } else if let g = model.clutch, !(inSettings && hiddenInSettings) {
            let away = g.away.abbr.isEmpty ? g.away.shortName : g.away.abbr
            let home = g.home.abbr.isEmpty ? g.home.shortName : g.home.abbr
            banner(heading: "CLUTCH ALERT · \(g.league.name)",
                   // 3.118 Hide scores: the teams and "Close game" instead of the score (which the app no longer has).
                   main: g.hasScore ? "\(away) \(g.away.score) – \(g.home.score) \(home)" : "\(away) at \(home) · Close game",
                   detail: g.statusText, id: g.id)
        }
    }

    private func banner(heading: String, main: String, detail: String, id: String) -> some View {
            HStack(spacing: s(12)) {
                Image(systemName: "flame.fill").font(.system(size: f(20))).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: s(2)) {
                    Text(tr(heading)).font(.system(size: f(11), weight: .bold)).foregroundStyle(Theme.accent)
                    Text(tr(main)).font(.system(size: f(16), weight: .bold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(tr(detail)).font(.system(size: f(12))).foregroundStyle(Theme.soft).lineLimit(1)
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
                    Button { model.watchBanner() } label: {
                        Text("Watch").font(.system(size: f(12), weight: .bold))
                            .padding(.horizontal, s(10)).padding(.vertical, s(4))
                    }
                    .buttonStyle(TVPillButtonStyle())
                    Button { model.dismissBanner() } label: {
                        Image(systemName: "xmark").font(.system(size: f(12), weight: .bold))
                            .frame(width: s(24), height: s(24))
                    }
                    .buttonStyle(TVPillButtonStyle())
                }
                #else
                Button("Watch") { model.watchBanner() }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.accent))
                    .buttonStyle(.plain)
                Button { model.dismissBanner() } label: {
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
            .task(id: "\(inSettings)|\(id)") {
                hiddenInSettings = false
                guard inSettings else { return }
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                hiddenInSettings = true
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
