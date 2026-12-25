import SwiftUI

/// What a channel or guide refresh is doing, for the bar along the bottom of the screen (2.94, all apps, Sunny).
struct RefreshState: Equatable {
    let label: String
    /// 0...1, or nil when it isn't known how far along it is (the bar slides instead).
    let fraction: Double?
}

/// 3.132: a guide download's progress (fraction or megabytes so far), apart from the model so its many small changes
/// only redraw the views that show it.
@MainActor
final class GuideLoad: ObservableObject {
    @Published var fraction: Double?
    @Published var megabytes = 0
}

/// Redraws `content` as a guide download moves along (wrap whatever shows `refreshState`'s label or fraction).
struct GuideLoadWatcher<Content: View>: View {
    @ObservedObject var load: GuideLoad
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}

extension AppModel {
    var refreshState: RefreshState? {
        if downloadingChannels { return RefreshState(label: "Refreshing channels…", fraction: nil) }
        if guideReading { return RefreshState(label: "Reading EPG…", fraction: nil) }
        if guideDownloading {
            if let p = guideProgress { return RefreshState(label: "Refreshing EPG · \(Int(p * 100))%", fraction: p) }
            return RefreshState(label: guideMegabytes > 0 ? "Refreshing EPG · \(guideMegabytes) MB" : "Refreshing EPG…",
                                fraction: nil)
        }
        return nil
    }
}

/// A thin line across the full width: orange fills it as the guide comes in. When it isn't known how far along the
/// refresh is, an orange piece slides along it instead (one repeating animation, no redraw of the page).
struct RefreshBar: View {
    let fraction: Double?
    var height: CGFloat = 3
    @State private var sliding = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.raised)
                if let fraction {
                    Rectangle().fill(Theme.accent)
                        .frame(width: geo.size.width * min(max(fraction, 0), 1))
                        .animation(.easeOut(duration: 0.3), value: fraction)
                } else {
                    Rectangle().fill(Theme.accent)
                        .frame(width: geo.size.width * 0.3)
                        .offset(x: sliding ? geo.size.width : -geo.size.width * 0.3)
                        .onAppear {
                            sliding = false
                            withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) { sliding = true }
                        }
                        .onDisappear { sliding = false }
                }
            }
        }
        .frame(height: height)
        .clipped()
    }
}

/// While channels or the guide refresh: the bar along the very bottom, and (when `showLabel`) what it's doing at its
/// right end, just above it. Nothing otherwise. Never takes focus or clicks.
struct RefreshStrip: View {
    @Environment(AppModel.self) var model
    var showLabel = true
    var labelSize: CGFloat = 12
    var barHeight: CGFloat = 3

    var body: some View {
        GuideLoadWatcher(load: model.guideLoad) { strip }
    }

    @ViewBuilder private var strip: some View {
        if let state = model.refreshState {
            VStack(alignment: .trailing, spacing: labelSize * 0.35) {
                if showLabel {
                    Text(tr(state.label))
                        .font(.system(size: labelSize, weight: .medium))
                        .foregroundStyle(Theme.soft)
                        .lineLimit(1)
                        .padding(.horizontal, labelSize * 0.75)
                        .padding(.vertical, labelSize * 0.25)
                        .background(Capsule().fill(Theme.bg.opacity(0.88)))
                        .padding(.trailing, labelSize)
                }
                RefreshBar(fraction: state.fraction, height: barHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}
