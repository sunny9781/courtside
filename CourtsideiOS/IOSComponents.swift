import SwiftUI
import UIKit

/// Team logo with the abbreviation as a fallback.
struct IOSTeamLogo: View {
    let team: Team
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let url = team.logo {
                SmallLogoImage(url: url, size: size) {
                    fallback
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
    }

    private var fallback: some View {
        Text(tr(team.abbr.isEmpty ? String(team.name.prefix(3)).uppercased() : team.abbr))
            .font(.system(size: size * 0.32, weight: .bold))
            .foregroundStyle(Theme.soft)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.raised))
    }
}

struct IOSLeagueLogo: View {
    @Environment(AppModel.self) var model
    let league: League
    var size: CGFloat = 22

    var body: some View {
        if let url = model.leagueLogos[league.id] {
            SmallLogoImage(url: url, size: size) {
                Color.clear
            }
            .frame(width: size, height: size)
        } else {
            Image(systemName: league.sport.symbol)
                .font(.system(size: size * 0.6))
                .foregroundStyle(Theme.accent)
                .frame(width: size, height: size)
        }
    }
}

/// Small rounded label: "LIVE", "1080p", "4K", "60 fps".
struct IOSBadge: View {
    let text: String
    var fill: Color = Theme.raised
    var color: Color = Theme.soft

    var body: some View {
        Text(tr(text))
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(fill))
            .fixedSize()
    }
}

struct IOSChannelIcon: View {
    let url: URL?
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let url {
                SmallLogoImage(url: url, size: size) {
                    symbol
                }
            } else {
                symbol
            }
        }
        .frame(width: size, height: size)
    }

    private var symbol: some View {
        Image(systemName: "tv")
            .font(.system(size: size * 0.45))
            .foregroundStyle(Theme.muted)
    }
}

/// "1/2": connections in use on the IPTV account. Orange at the limit.
struct IOSConnectionsPill: View {
    let account: AccountInfo?

    var body: some View {
        if let max = account?.maxConnections, max > 0 {
            let active = account?.activeConnections ?? 0
            let full = active >= max
            HStack(spacing: 5) {
                Image(systemName: "person.2.fill")
                Text("\(active)/\(max)")
            }
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(full ? Theme.onAccent : Theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(full ? Theme.accent : Theme.raised))
        }
    }
}

extension View {
    /// Arena Night (3.60): a settings form on the night page background instead of the system's grey (rows get
    /// `Theme.card` from `.listRowBackground`).
    func arenaForm() -> some View {
        scrollContentBackground(.hidden).background(PageBackground())
    }
}

/// A filter chip (sports and leagues on Home). Selected: the orange-to-pink fill (Arena Night, 3.60).
struct IOSChip<Label: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 36)
                .foregroundStyle(selected ? Theme.text : Theme.soft)
                .background(Capsule().fill(selected ? Theme.selectedFill : AnyShapeStyle(Theme.card)))
                .overlay(Capsule().stroke(selected ? Color.clear : Theme.border, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct IOSVideoSurface: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView {
        // The video never takes taps, so tapping it shows the controls (and the resolution and frame rate).
        // It sits in a container of its own: when it moves (full screen, another tab's player) the place it
        // left can't pull it back out.
        let container = VideoContainer()
        container.backgroundColor = .black
        container.isUserInteractionEnabled = false
        view.isUserInteractionEnabled = false
        view.removeFromSuperview()
        view.frame = container.bounds
        container.addSubview(view)
        // 3.128: moving to the mini player (or back) takes the picture out of the screen for a moment. Heavy streams
        // (4K at 50 fps) could stay stopped after that, so the player is told its picture has a new home.
        DispatchQueue.main.async {
            if view is PlayerLayerView { AVEngine.shared.surfaceMoved() }
            else if view === IOSPlayback.shared.vlc.view { IOSPlayback.shared.vlc.surfaceMoved() }
        }
        return container
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Keeps the video the size of its place. The first size it gets (just moved here) is applied at once, so the
/// picture doesn't grow out of a corner; later changes (turning the phone) follow the screen's own animation (3.37).
final class VideoContainer: UIView {
    private var placed = false

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let video = subviews.first, video.frame != bounds else { return }
        if placed {
            video.frame = bounds
        } else {
            UIView.performWithoutAnimation {
                video.frame = bounds
                video.layoutIfNeeded()
            }
        }
        if bounds.width > 0, bounds.height > 0 { placed = true }
    }
}
