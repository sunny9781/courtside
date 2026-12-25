import SwiftUI

/*
 Start over and catch-up (3.172, Sunny), as Android's Catchup.kt: for channels the provider keeps an archive of
 (`tv_archive` in its channel list, so Xtream logins only). The show on now can be watched from its start, and earlier
 ones from the saved days. It plays in the film player, so it pauses and seeks.
*/

/// The list that's open: `shows` is nil while it loads.
struct CatchupState: Identifiable {
    let channel: Channel
    var shows: [Programme]? = nil
    var zone = ""
    var error: String? = nil
    var id: Int { channel.id }
}

/// "Start over / Catch-up" for press-and-hold menus; nothing for channels without an archive.
struct CatchupButton: View {
    @Environment(AppModel.self) var model
    let channel: Channel

    var body: some View {
        if model.canCatchUp(channel) {
            Button("Start over / Catch-up", systemImage: "clock.arrow.circlepath") { model.openCatchup(channel) }
        }
    }
}

private struct CatchupList: View {
    @Environment(AppModel.self) var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let state = model.catchup {
                Text(tr(state.channel.name)).font(.headline).lineLimit(1)
                if let shows = state.shows, !shows.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(shows, id: \.start) { show in
                                Button { model.playCatchup(show) } label: { row(show) }
                                #if !os(tvOS)
                                    .buttonStyle(.bordered)
                                #endif
                            }
                        }
                    }
                } else {
                    Text(tr(state.error ?? (state.shows == nil ? "Loading…" : "The provider has nothing saved for this channel right now.")))
                        .foregroundStyle(Theme.muted)
                    Spacer(minLength: 0)
                }
            }
            Button("Close") { model.closeCatchup() }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 440, height: 520)
        #endif
    }

    private func row(_ show: Programme) -> some View {
        let on = show.start <= Date() && show.end > Date()
        let time = show.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return VStack(alignment: .leading, spacing: 2) {
            Text(tr(show.title)).lineLimit(1)
            Text(tr(on ? "On now · Start over from \(time)" : time)).font(.caption).opacity(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CatchupSheet: ViewModifier {
    @Environment(AppModel.self) var model

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { model.catchup != nil }, set: { if !$0 { model.closeCatchup() } })) {
            CatchupList().environment(model)
        }
    }
}

extension View {
    func catchupSheet() -> some View { modifier(CatchupSheet()) }
}
