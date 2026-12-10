import SwiftUI

/// Clutch Alert (3.63, Sunny): a small banner in a corner while you watch, when another game in a favourite sport is
/// close near the end. It goes by itself after 20 seconds (AppModel.checkClutch). Apple TV: the remote's centre
/// button switches to it in full screen (TVPlayerView); on a page it only tells you. iPhone/iPad and Mac: Watch, or ✕.
struct ClutchBanner: View {
    @EnvironmentObject var model: AppModel
    /// Apple TV: whether full screen is showing (the centre button switches there).
    var fullScreen = false

    var body: some View {
        if let g = model.clutch {
            let away = g.away.abbr.isEmpty ? g.away.shortName : g.away.abbr
            let home = g.home.abbr.isEmpty ? g.home.shortName : g.home.abbr
            HStack(spacing: s(12)) {
                Image(systemName: "flame.fill").font(.system(size: s(20))).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: s(2)) {
                    Text("CLUTCH ALERT · \(g.league.name)").font(.system(size: s(11), weight: .bold)).foregroundStyle(Theme.accent)
                    Text("\(away) \(g.away.score) – \(g.home.score) \(home)").font(.system(size: s(16), weight: .bold))
                        .foregroundStyle(Theme.text).lineLimit(1)
                    Text(g.statusText).font(.system(size: s(12))).foregroundStyle(Theme.soft).lineLimit(1)
                }
                #if os(tvOS)
                Text(fullScreen ? "Press select to watch" : "On Sports")
                    .font(.system(size: s(12), weight: .semibold)).foregroundStyle(Theme.text)
                    .padding(.horizontal, s(10)).padding(.vertical, s(5))
                    .background(Capsule().fill(Theme.raised))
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
            .background(RoundedRectangle(cornerRadius: s(14)).fill(.black.opacity(0.82)))
            .overlay(RoundedRectangle(cornerRadius: s(14)).stroke(Theme.accent.opacity(0.7), lineWidth: 1))
            .transition(.opacity)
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
