import SwiftUI

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    /// Settings › Account › Edit account: starts filled in, and saves instead of signing in.
    var editing: XtreamCredentials? = nil
    /// Settings › Account › Add account (2.91): saves another login, switched off.
    var adding = false
    var onDone: (() -> Void)? = nil
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    /// 2.96: an M3U playlist instead of Xtream Codes. Editing keeps the account's type.
    @State private var m3u = false
    @State private var playlist = ""
    @State private var guide = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "basketball.fill")
                        .foregroundStyle(Theme.accent)
                    Text("Courtside")
                        .foregroundStyle(Theme.text)
                }
                .font(Theme.display(28))

                Text(intro)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if editing == nil {
                    Picker("", selection: $m3u) {
                        Text("Xtream Codes").tag(false)
                        Text("M3U playlist").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(busy)
                }

                if m3u {
                    VStack(alignment: .leading, spacing: 10) {
                        Field(placeholder: "Playlist address (M3U)", text: $playlist)
                        Field(placeholder: "Guide address (XMLTV, optional)", text: $guide)
                        Text("Leave the guide empty to use the one the playlist names, if any.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    VStack(spacing: 10) {
                        Field(placeholder: "Server, for example http://example.com:8080", text: $server)
                        Field(placeholder: "Username", text: $username)
                        Field(placeholder: "Password", text: $password, secure: true)
                    }
                }

                if let message {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.danger)
                }

                HStack(spacing: 12) {
                    Button(adding ? "Add account" : editing == nil ? "Sign in" : "Save") {
                        Task { await signIn() }
                    }
                    .buttonStyle(AccentButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || !ready)

                    if busy {
                        ProgressView()
                            .controlSize(.small)
                    }
                    if let onDone {
                        Spacer()
                        Button("Cancel", action: onDone)
                            .buttonStyle(GhostButtonStyle())
                            .keyboardShortcut(.cancelAction)
                    }
                }
            }
            .padding(36)
            .frame(width: 460)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
            }
        }
        .onAppear {
            guard let editing else { return }
            if editing.isM3U {
                m3u = true
                playlist = editing.server
                guide = editing.guide ?? ""
            } else {
                server = editing.server; username = editing.username; password = editing.password
            }
        }
        .onChange(of: m3u) { message = nil }
    }

    private var intro: String {
        if m3u {
            return adding ? "Add an M3U playlist. It's saved switched off; turn it on in Settings › Account."
                 : editing == nil ? "Sign in with your M3U playlist address. It's saved privately on this Mac and never leaves it."
                                  : "Change your playlist or guide address. They're checked before they're saved."
        }
        return adding ? "Add another Xtream Codes login. It's saved switched off; turn it on in Settings › Account."
             : editing == nil ? "Sign in with your Xtream Codes details. They're saved privately on this Mac and never leave it."
                              : "Change your Xtream Codes details. They're checked before they're saved."
    }

    private var ready: Bool {
        m3u ? !playlist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            : !server.isEmpty && !username.isEmpty && !password.isEmpty
    }

    /// What was typed, as a login: Xtream Codes or an M3U playlist (kept whole, with its guide).
    private var typed: XtreamCredentials {
        if m3u { return .m3u(playlist: playlist, guide: guide) }
        return XtreamCredentials(server: server.trimmingCharacters(in: .whitespaces),
                                 username: username.trimmingCharacters(in: .whitespaces), password: password)
    }

    private func signIn() async {
        busy = true
        let creds = typed
        if adding {
            message = await model.addAccount(creds)
            busy = false
            if message == nil { onDone?() }
            return
        }
        if editing != nil {
            message = await model.updateAccount(creds)
            busy = false
            if message == nil { onDone?() }
            return
        }
        message = await model.signIn(creds)
        busy = false
    }
}
