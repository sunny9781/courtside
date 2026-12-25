import SwiftUI

struct TVLoginView: View {
    @Environment(AppModel.self) var model
    /// Settings › Account › Edit account: starts filled in, and saves instead of signing in.
    var editing: XtreamCredentials? = nil
    /// Settings › Account › Add account (2.91): saves another login, switched off.
    var adding = false
    var onDone: (() -> Void)? = nil
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    /// 2.96: an M3U playlist (playlist + optional XMLTV guide address) instead of an Xtream Codes login; 3.44: or a
    /// Stalker portal (portal address + MAC).
    @State private var kind = LoginKind.xtream
    private var m3u: Bool { kind == .m3u }
    private var portal: Bool { kind == .portal }
    @State private var playlist = ""
    @State private var guide = ""
    @State private var portalURL = ""
    @State private var mac = "00:1A:79:"
    @State private var error: String?
    @State private var working = false

    var body: some View {
        HStack(alignment: .center, spacing: 90) {
            form
            // Or from your phone (2.21, like Android TV): QR code, address and PIN.
            PhoneSetupPanel(scale: 1.6) { creds in await phoneLogin(creds) }
                .padding(40)
                .background(RoundedRectangle(cornerRadius: 30).fill(Theme.card))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            guard let editing else { return }
            kind = LoginKind.of(editing)
            if editing.isStalker {
                portalURL = editing.server; mac = editing.username
            } else if editing.isM3U {
                playlist = editing.server; guide = editing.guide ?? ""
            } else {
                server = editing.server; username = editing.username; password = editing.password
            }
        }
    }

    private var form: some View {
        VStack(spacing: 36) {
            Image("BrandMark")
                .resizable()
                .scaledToFit()
                .frame(height: 100)
            Text("Tipoff\(Text("TV").foregroundStyle(Theme.accent))")
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(tr(intro))
                .font(.system(size: 29))
                .foregroundStyle(Theme.muted)

            // Edit keeps the account's type, so the choice is only offered when signing in or adding.
            if editing == nil {
                Picker("Login type", selection: $kind) {
                    ForEach(LoginKind.allCases) { Text(tr($0.title)).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 900)
                .onChange(of: kind) { error = nil }
            }

            VStack(spacing: 20) {
                if portal {
                    TextField("Portal address, for example http://example.com:8080/c/", text: $portalURL)
                        .keyboardType(.URL)
                    TextField("MAC address, like 00:1A:79:AB:CD:EF", text: $mac)
                    Text("The portal and MAC address your provider gave you for a MAG box. Most portals allow one stream at a time.")
                        .font(.system(size: 25))
                        .foregroundStyle(Theme.muted)
                } else if m3u {
                    TextField("Playlist address (M3U)", text: $playlist)
                        .keyboardType(.URL)
                    TextField("Guide address (XMLTV, optional)", text: $guide)
                        .keyboardType(.URL)
                    Text("Leave the guide empty to use the one the playlist names, if any.")
                        .font(.system(size: 25))
                        .foregroundStyle(Theme.muted)
                } else {
                    TextField("Server, for example http://example.com:8080", text: $server)
                        .keyboardType(.URL)
                    TextField("Username", text: $username)
                    SecureField("Password", text: $password)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .frame(width: 820)

            if let error {
                Text(tr(error))
                    .font(.system(size: 29))
                    .foregroundStyle(Theme.danger)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 900)
            }

            Button {
                Task { await signIn() }
            } label: {
                HStack(spacing: 16) {
                    if working { ProgressView() }
                    Text(tr(working ? (editing == nil && !adding ? "Signing in…" : "Checking…") : (adding ? "Add account" : editing == nil ? "Sign in" : "Save")))
                }
                .frame(width: 360)
            }
            .disabled(working || !filledIn)

            if let onDone {
                Button("Cancel", action: onDone)
            }
        }
    }

    private var intro: String {
        if portal {
            return adding ? "Add a Stalker portal login. It's saved switched off."
                 : editing != nil ? "Change your Stalker portal login." : "Sign in with your provider's Stalker portal and MAC address."
        }
        if adding {
            return m3u ? "Add an M3U playlist. It's saved switched off." : "Add another Xtream Codes login. It's saved switched off."
        }
        if editing != nil { return m3u ? "Change your M3U playlist." : "Change your Xtream Codes login." }
        return m3u ? "Sign in with your IPTV provider's M3U playlist." : "Sign in with your IPTV provider's Xtream Codes login."
    }

    private var filledIn: Bool {
        portal ? !portalURL.trimmingCharacters(in: .whitespaces).isEmpty && Stalker.normalMac(mac) != nil
        : m3u ? !playlist.trimmingCharacters(in: .whitespaces).isEmpty
            : !server.isEmpty && !username.isEmpty && !password.isEmpty
    }

    /// Signs in, adds or saves (when editing). The login is passed whole, so an M3U one keeps its type and guide.
    private func submit(_ creds: XtreamCredentials) async -> String? {
        let error = adding ? await model.addAccount(creds)
                  : editing == nil ? await model.signIn(creds)
                                   : await model.updateAccount(creds)
        if error == nil { onDone?() }
        return error
    }

    /// Details sent from the phone (Xtream Codes or M3U): signs in (or saves, when editing) the same way the form does.
    private func phoneLogin(_ creds: XtreamCredentials) async -> String? {
        // Edit keeps the account's type.
        if let editing, LoginKind.of(editing) != LoginKind.of(creds) {
            switch LoginKind.of(editing) {
            case .m3u: return "This account is an M3U playlist. Send a playlist address instead."
            case .portal: return "This account is a Stalker portal. Send a portal address and MAC address instead."
            case .xtream: return "This account is an Xtream Codes login. Send a server, username and password instead."
            }
        }
        return await submit(creds)
    }

    private func signIn() async {
        working = true
        let creds = portal ? XtreamCredentials.stalker(portal: portalURL, mac: mac)
            : m3u
            ? XtreamCredentials.m3u(playlist: playlist, guide: guide)
            : XtreamCredentials(server: server.trimmingCharacters(in: .whitespaces),
                                username: username.trimmingCharacters(in: .whitespaces), password: password)
        error = await submit(creds)
        working = false
    }
}
