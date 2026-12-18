import SwiftUI

/// Clutch Alert (3.64, Sunny; 3.92 persistent with X dismiss + temporary 10s in Settings): a small banner in a corner
/// while you watch, when another game in a favourite sport is close near the end. Stays until dismissed, watched, or
/// the game stops being close — except in Settings, where it alerts temporarily for 10 seconds so it never blocks controls.
struct ClutchBanner: View {
    @EnvironmentObject var model: AppModel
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
                Image(systemName: "flame.fill").font(.system(size: s(20))).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: s(2)) {
                    Text("CLUTCH ALERT · \(g.league.name)").font(.system(size: s(11), weight: .bold)).foregroundStyle(Theme.accent)
                    // 3.118 Hide scores: the teams and "Close game" instead of the score (which the app no longer has).
                    Text(g.hasScore ? "\(away) \(g.away.score) – \(g.home.score) \(home)" : "\(away) at \(home) · Close game").font(.system(size: s(16), weight: .bold))
                        .foregroundStyle(Theme.text).lineLimit(1)
                    Text(g.statusText).font(.system(size: s(12))).foregroundStyle(Theme.soft).lineLimit(1)
                }
                #if os(tvOS)
                if fullScreen {
                    Text("Watch")
                        .font(.system(size: s(12), weight: .bold))
                        .foregroundStyle(!dismissSelected ? Theme.onAccent : Theme.text)
                        .padding(.horizontal, s(11)).padding(.vertical, s(5))
                        .background(Capsule().fill(!dismissSelected ? Theme.accent : Theme.raised))
                    Image(systemName: "xmark")
                        .font(.system(size: s(12), weight: .bold))
                        .foregroundStyle(dismissSelected ? Theme.onAccent : Theme.muted)
                        .frame(width: s(26), height: s(26))
                        .background(Circle().fill(dismissSelected ? Theme.accent : Theme.raised))
                } else {
                    Button { model.watchClutch() } label: {
                        Text("Watch").font(.system(size: s(12), weight: .bold))
                            .padding(.horizontal, s(10)).padding(.vertical, s(4))
                    }
                    .buttonStyle(TVPillButtonStyle())
                    Button { model.dismissClutch() } label: {
                        Image(systemName: "xmark").font(.system(size: s(12), weight: .bold))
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
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                #endif
            }
            .padding(.horizontal, s(14))
            .padding(.vertical, s(10))
            .background(RoundedRectangle(cornerRadius: s(14)).fill(.black.opacity(0.84)))
            .overlay(RoundedRectangle(cornerRadius: s(14)).stroke(Theme.accent.opacity(0.7), lineWidth: 1))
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

    /// Apple TV sizes are about double (10-foot screen).
    private func s(_ v: CGFloat) -> CGFloat {
        #if os(tvOS)
        return v * 2
        #else
        return v
        #endif
    }
}
