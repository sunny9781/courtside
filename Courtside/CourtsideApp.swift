import SwiftUI

@main
struct CourtsideApp: App {
    @State private var model = AppModel()

    init() {
        AppUpdater.renameAppFile()
        Prefs.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .pinQuestion()
                .catchupSheet()
                .environment(model)
                .frame(minWidth: 1000, minHeight: 680)
                .preferredColorScheme(.dark)
                .task { AppUpdater.shared.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)

        // The pinned player popped out into its own window.
        Window("Player", id: PopOutPlayer.windowID) {
            PopOutPlayer()
                .environment(model)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 960, height: 540)
    }
}

struct RootView: View {
    @Environment(AppModel.self) var model

    var body: some View {
        if model.credentials == nil {
            LoginView()
        } else {
            ShellView()
        }
    }
}
