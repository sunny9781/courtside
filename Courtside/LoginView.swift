import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) var model
    /// Settings › Account › Edit account: starts filled in, and saves instead of signing in.
    var editing: XtreamCredentials? = nil
    /// Settings › Account › Add account (2.91): saves another login, switched off.
    var adding = false
    var onDone: (() -> Void)? = nil
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    /// 2.96: an M3U playlist instead of Xtream Codes; 3.44: or a Stalker portal (MAC). Editing keeps the account's type.
    @State private var kind = LoginKind.xtream
    private var m3u: Bool { kind == .m3u }
    private var portal: Bool { kind == .portal }
    @State private var playlist = ""
    @State private var guide = ""
    @State private var portalURL = ""
    @State private var mac = "00:1A:79:"
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            PageBackground()
            HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image("BrandMark")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 30)
                    Text("Tipoff\(Text("TV").foregroundStyle(Theme.accent))")
                        .foregroundStyle(Theme.text)
                }
                .font(Theme.display(28))

                Text(tr(intro))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if editing == nil {
                    Picker("", selection: $kind) {
                        ForEach(LoginKind.allCases) { Text(tr($0.title)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(busy)
                }

                if portal {
                    VStack(alignment: .leading, spacing: 10) {
                        Field(placeholder: "Portal address, for example http://example.com:8080/c/", text: $portalURL)
                        Field(placeholder: "MAC address, like 00:1A:79:AB:CD:EF", text: $mac)
                        Text("The portal address and MAC address your provider gave you for a MAG box. Most portals allow one stream at a time.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if m3u {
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
                    Text(tr(message))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.danger)
                }

                HStack(spacing: 12) {
                    Button(tr(adding ? "Add account" : editing == nil ? "Sign in" : "Save")) {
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
            kind = LoginKind.of(editing)
            if editing.isStalker {
                portalURL = editing.server
                mac = editing.username
            } else if editing.isM3U {
                playlist = editing.server
                guide = editing.guide ?? ""
            } else {
                server = editing.server; username = editing.username; password = editing.password
            }
        }
        .onChange(of: kind) { message = nil }
    }

    private var intro: String {
        if portal {
            return adding ? "Add a Stalker portal login. It's saved switched off; turn it on in Settings › Account."
                 : editing == nil ? "Sign in with your Stalker portal address and MAC address. They're saved privately on this Mac and never leave it."
                                  : "Change the portal address or MAC address. They're checked before they're saved."
        }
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
        portal ? !portalURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Stalker.normalMac(mac) != nil
        : m3u ? !playlist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            : !server.isEmpty && !username.isEmpty && !password.isEmpty
    }

    /// What was typed, as a login: Xtream Codes or an M3U playlist (kept whole, with its guide).
    private var typed: XtreamCredentials {
        if portal { return .stalker(portal: portalURL, mac: mac) }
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
