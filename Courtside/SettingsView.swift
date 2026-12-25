import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) var model
    @AppStorage(Prefs.bufferMs) private var bufferMs = 2000
    @AppStorage(Prefs.hideSD) private var hideSD = true
    @AppStorage(Prefs.hideScores) private var hideScores = false
    @AppStorage(Prefs.redGreenScores) private var redGreenScores = true
    @AppStorage(Prefs.futureDays) private var futureDays = true
    @AppStorage(Prefs.guideHours) private var guideHours = 6
    @AppStorage(Prefs.refreshHours) private var refreshHours = 6
    @AppStorage(Prefs.autoSwitch) private var autoSwitch = false
    @AppStorage(Prefs.clutchAlert) private var clutchAlert = true
    @AppStorage(Prefs.clutchLeagues) private var clutchLeaguesRaw = "nba,nfl"
    /// 3.64: the parental PIN question showing, if any.
    @State private var pinStep: PinStep?
    @AppStorage(Prefs.statsForNerds) private var statsForNerds = true
    @AppStorage(Prefs.guidePreview) private var guidePreview = true
    @AppStorage(Prefs.sportOrder) private var sportOrder = ""
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.hiddenLeagues) private var hiddenLeagues = ""
    @AppStorage(Prefs.multiview) private var multiview = true
    @AppStorage(Prefs.multiviewSelect) private var multiviewSelect = "big"
    /// (`-settingsTab "Sports"` at launch opens that one, for screenshots.)
    @State private var section = SettingsSection(rawValue: UserDefaults.standard.string(forKey: "settingsTab") ?? "") ?? .sports
    @State private var openSport: Sport?
    /// Long lists you unfolded (3.164, Sunny), by heading.
    @State private var unfolded: Set<String> = []
    /// 3.161: Clutch Alert's own list of leagues, folded away until asked for.
    @State private var choosingClutch = false
    @State private var editingAccount = false
    @State private var addingAccount = false
    /// The saved account whose Remove was clicked once (3.34): a second click removes it.
    @State private var removingAccount: String?
    @ObservedObject private var vod = VodStore.shared
    @AppStorage(Prefs.vodTab) private var vodTab = true
    @State private var clearedProgress = false

    enum SettingsSection: String, CaseIterable, Identifiable {
        // The same sections as on the TVs, in the same order (3.163, Sunny); the Mac's own follow Playback.
        /// 3.161 (Sunny): scores, the sports and leagues to show, and Clutch Alert (it had this tab to itself).
        case sports = "Sports"
        case account = "Account"
        case playback = "Playback"
        case general = "General"
        /// 3.35: the Movies and TV Shows tabs, Continue watching, the saved lists.
        case movies = "Movies & Shows"
        /// The parental PIN, and hidden categories and channels.
        case hidden = "Hide & Lock"
        /// Shortcuts that aren't obvious (right-click menus, keys, scrubbing the EPG…).
        case tips = "Tips"
        /// 3.99: tests ESPN and the official score feeds with the VPN off and on.
        case scores = "Score sources"
        case changelog = "Changelog"

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .account: return "person.crop.circle"
            case .playback: return "play.rectangle"
            case .sports: return "trophy.fill"
            case .general: return "slider.horizontal.3"
            case .hidden: return "eye.slash"
            case .movies: return "film"
            case .tips: return "lightbulb"
            case .scores: return "network"
            case .changelog: return "sparkles"
            }
        }
    }

    /// 3.156 (Sunny): "Live scores" is the old Hide scores switch turned round (the pref still says "hide").
    private var liveScores: Binding<Bool> { Binding(get: { !hideScores }, set: { hideScores = !$0 }) }

    var body: some View {
        HStack(spacing: 0) {
            // Sections down the left, like Home.
            VStack(spacing: 4) {
                ForEach(SettingsSection.allCases) { item in
                    SportRow(symbol: item.symbol, name: item.rawValue, detail: nil, live: 0,
                             selected: section == item, dimmed: false, favorite: nil) {
                        section = item
                    }
                }
                Spacer()
            }
            .padding(12)
            .frame(width: 230)
            .frame(maxHeight: .infinity)
            .background(Theme.sidebar)

            Rectangle().fill(Theme.raised).frame(width: 1)

            ScrollView {
                // The section is highlighted on the left, so its name isn't repeated here.
                VStack(alignment: .leading, spacing: 20) {
                    content
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, 40)
                .padding(.top, 24)
                .padding(.bottom, 48)
            }
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $editingAccount) {
            LoginView(editing: model.credentials) { editingAccount = false }
                .environment(model)
                .frame(width: 560, height: 480)
        }
        .sheet(isPresented: $addingAccount) {
            LoginView(adding: true) { addingAccount = false }
                .environment(model)
                .frame(width: 560, height: 480)
        }
        .parentalPin($pinStep) { model.lock.turn(false) }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .account:
            // 3.34 (as Android 3.7): each saved account in its own panel. The one that's on comes first with its
            // details, Edit and Sign out; the others (only one is on at a time, 2.91) with Switch and Remove.
            if let creds = model.credentials {
                accountPanel(creds, on: true) {
                    if creds.isStalker {
                        // 3.44: only part of the MAC shows (it's the login).
                        row("MAC address", Stalker.maskedMac(creds.username))
                        row("Status", model.account?.status ?? "–")
                        row("Expires", model.account?.expires?.formatted(date: .long, time: .omitted) ?? "No expiry date")
                        Text("Stalker portals don't report connections. Most allow one stream at a time.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if creds.isM3U {
                        // Only the host: playlist and guide addresses often contain a login.
                        row("Guide", guideState(creds))
                        row("Status", model.account?.status ?? "–")
                        Text("M3U playlists don't report connections or an expiry date.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        row("Status", model.account?.status ?? "–")
                        row("Expires", model.account?.expires?.formatted(date: .long, time: .omitted) ?? "No expiry date")
                        row("Connections", connections)
                    }
                    HStack {
                        Button("Edit account") { editingAccount = true }
                            .buttonStyle(GhostButtonStyle())
                        Spacer()
                        Button("Sign out") { model.signOut() }
                            .buttonStyle(GhostButtonStyle(tint: Theme.danger))
                    }
                }
            }
            ForEach(model.accounts.filter { !$0.sameAccount(as: model.credentials) }) { acct in
                accountPanel(acct, on: false) {
                    HStack {
                        Button("Switch to this account") { Task { await model.switchAccount(to: acct) } }
                            .buttonStyle(GhostButtonStyle())
                            .disabled(model.switchingAccount)
                        Spacer()
                        Button(tr(removingAccount == acct.id ? "Click again to remove" : "Remove")) {
                            if removingAccount == acct.id { removingAccount = nil; model.removeAccount(acct) } else { removingAccount = acct.id }
                        }
                        .buttonStyle(GhostButtonStyle(tint: Theme.danger))
                    }
                }
            }
            HStack {
                Button("Add account") { addingAccount = true }
                    .buttonStyle(GhostButtonStyle())
                Text("Save another Xtream Codes login, M3U playlist or Stalker portal. Only one account is on at a time.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }

        case .hidden:
            // 3.157 (Sunny): the PIN locks channels.
            panel("Parental PIN") {
                setting("Parental PIN", "Channels and categories you lock ask for a PIN to open. Right-click one in Live TV, Movies or TV Shows and choose Lock with PIN. Any with 18+ in the name start out locked.") {
                    Toggle("", isOn: pinLock).toggleStyle(.switch).tint(Theme.accent)
                }
                if model.lock.on {
                    setting("Change PIN", "It's 0000 until you change it.") {
                        Button("Change…") { pinStep = .checkOld }
                    }
                }
            }
            if !model.lockedList.isEmpty {
                panel("Locked with PIN", folded: SettingsFold.label(model.lockedList.count, "locked")) {
                    ForEach(model.lockedList, id: \.key) { item in
                        hiddenRow(item.name, icon: "lock", button: "Unlock") { model.unlockFromList(item.key, item.name) }
                    }
                }
            }

            // Categories and channels hidden in the EPG.
            panel("Categories and channels", folded: SettingsFold.label(model.hiddenCategoryNames.count + model.hiddenChannelNames.count, "hidden")) {
                let cats = model.hiddenCategoryNames
                let chans = model.hiddenChannelNames
                if cats.isEmpty && chans.isEmpty {
                    Text("Nothing hidden. Right-click a category or channel in Live TV to hide it.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                ForEach(cats, id: \.id) { item in
                    hiddenRow(item.name, icon: "folder") { model.setCategoryHidden(item.id, false) }
                }
                ForEach(chans, id: \.id) { item in
                    hiddenRow(item.name, icon: "tv") { model.setChannelHidden(item.id, false) }
                }
            }
            if !vod.hidden.isEmpty {
                panel("Movie and TV show categories", folded: SettingsFold.label(vod.hidden.count, "hidden")) {
                    ForEach(vod.hidden.sorted { NaturalOrder.less($0.value.lowercased(), $1.value.lowercased()) }, id: \.key) { item in
                        hiddenRow(item.value, icon: item.key.hasPrefix("SERIES:") ? "tv" : "film") { vod.unhide(item.key) }
                    }
                }
            }

        case .movies:
            panel("Movies & Shows") {
                setting("Show Movies and TV Shows", "Your provider's films and series, in two tabs of their own beside Live TV (only when your account has them).") {
                    Toggle("", isOn: $vodTab).toggleStyle(.switch).labelsHidden()
                }
                setting("Continue watching", "Forgets where you stopped in every film and episode on this Mac.") {
                    Button(tr(clearedProgress ? "Cleared" : "Clear")) { vod.clearProgress(); clearedProgress = true }
                        .buttonStyle(GhostButtonStyle())
                }
                setting("Movie and series lists", "They're kept for a day; this downloads them again now.") {
                    Button("Refresh") { vod.clearCache() }
                        .buttonStyle(GhostButtonStyle())
                }
            }

        case .playback:
            panel("Language") { LanguagePicker() }
            panel("Player") {
                setting("Buffer", "More buffer means fewer stalls but a longer delay behind live.") {
                    Picker("", selection: $bufferMs) {
                        Text("1 s").tag(1000)
                        Text("2 s").tag(2000)
                        Text("3 s").tag(3000)
                        Text("5 s").tag(5000)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }
                toggle("Switch to the next stream when one stalls (USA and Canada first)", $autoSwitch)
                toggle("Mini player previews (Live TV and game screens)", $guidePreview)
                toggle("Stats for nerds (speed, buffer, stalls and dropped frames on the player; resolution, Mbps, fps, HDR and sound beside each feed)", $statsForNerds)
                toggle("Hide SD streams", $hideSD)   // 3.162 (Sunny): moved here from Hidden
                engineNote
            }

            // 2.44, like the TVs: two streams side by side.
            panel("Multiview") {
                toggle("Watch alongside (right-click a stream, a game or a Live TV channel while something plays)", $multiview)
                if multiview {
                    setting("Clicking a tile", multiviewSelect == "sound"
                            ? "Moves the sound there; the tiles stay the same size."
                            : "Moves the sound there and makes it big; again goes back to side by side.") {
                        Picker("", selection: $multiviewSelect) {
                            Text("Make big").tag("big")
                            Text("Move sound only").tag("sound")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 260)
                    }
                }
            }

        case .sports:
            // 3.165 (Sunny).
            panel("Games") {
                setting("Future days", "Tabs for the next six days above the scores on Sports, with their start times. Off: only today's games.") {
                    Toggle("", isOn: $futureDays).toggleStyle(.switch).tint(Theme.accent)
                        .onChange(of: futureDays) { if !futureDays { model.showDay(0) } }
                }
            }
            // 3.118 (Sunny).
            panel("Scores") {
                setting("Live scores", "On: every game shows its score, updated each minute. Off: no scores anywhere, for watching later without spoilers. They aren't kept or saved: the app drops them as soon as the game list arrives. Clutch Alert still tells you a game is close, without the score.") {
                    Toggle("", isOn: liveScores).toggleStyle(.switch).tint(Theme.accent)
                        .onChange(of: hideScores) { model.hideScoresChanged() }
                }
                // 3.124 (Sunny).
                setting("Red and green scores", "On: the leading team's score is green and the trailing team's red. Off: the leader is white and the other team grey, easier for colour-blind eyes.") {
                    Toggle("", isOn: $redGreenScores).toggleStyle(.switch).tint(Theme.accent)
                }
            }

            // 3.162 (Sunny): above Clutch Alert.
            panel("Sports and leagues", folded: "\(Sport.allCases.count - Sport.hidden(hiddenSports).count) of \(Sport.allCases.count) on") {
                Text("Order of the sports on the Sports tab (you can also drag them there). Switch a sport or league off to hide it. Click a sport to see its leagues.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                let order = Sport.ordered(sportOrder)
                VStack(spacing: 6) {
                    ForEach(Array(order.enumerated()), id: \.element) { index, sport in
                        sportRow(sport, index: index, count: order.count)
                        if openSport == sport && sport.leagues.count > 1 {
                            ForEach(sport.leagues) { league in
                                leagueRow(league, sportHidden: Sport.hidden(hiddenSports).contains(sport))
                            }
                        }
                    }
                }
            }

            let selected = Clutch.selectedLeagues(from: clutchLeaguesRaw)
            panel("Clutch Alert") {
                toggle("Clutch Alert (a banner while you watch when another selected-league game is close near the end)", $clutchAlert)
                if clutchAlert {
                    setting("Leagues Clutch Alert watches", "\(selected.count) chosen. NBA and NFL are on to start with, and favourite sports don't change it.") {
                        Button(tr(choosingClutch ? "Close" : "Choose…")) { choosingClutch.toggle() }
                            .buttonStyle(GhostButtonStyle())
                    }
                }
            }
            if clutchAlert && choosingClutch {
                ForEach(Clutch.supportedSports) { sport in
                    let leagues = Clutch.leagues(for: sport)
                    if !leagues.isEmpty {
                        panel("Clutch Alert: \(sport.rawValue)") {
                            if leagues.count > 1 {
                                let ids = Set(leagues.map(\.id))
                                toggle("All \(sport.rawValue)", Binding(
                                    get: { ids.isSubset(of: selected) },
                                    set: { on in
                                        var next = selected
                                        if on { next.formUnion(ids) } else { next.subtract(ids) }
                                        clutchLeaguesRaw = Clutch.encode(next)
                                    }
                                ))
                            }
                            ForEach(leagues) { league in
                                toggle(league.name, Binding(
                                    get: { selected.contains(league.id) },
                                    set: { on in
                                        var next = selected
                                        if on { next.insert(league.id) } else { next.remove(league.id) }
                                        clutchLeaguesRaw = Clutch.encode(next)
                                    }
                                ))
                            }
                        }
                    }
                }
            }

        case .general:
            panel("Live TV") {
                setting("Hours to show", "How far ahead the guide goes. Takes effect on the next refresh.") {
                    Picker("", selection: $guideHours) {
                        Text("4").tag(4)
                        Text("6").tag(6)
                        Text("8").tag(8)
                        Text("12").tag(12)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }
            }

            panel("Updates") {
                setting("Channels and guide", "Download at 3 PM, 9 PM, 3 AM and 9 AM (after the stream, if one is playing). Scores always update every minute.") {
                    EmptyView()
                }
                HStack {
                    Text(tr(model.savedAt.map { "Last downloaded \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not downloaded yet"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    Button(tr(model.downloadingChannels ? "Downloading…" : "Refresh now")) {
                        Task { await model.refresh(force: true) }
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(model.downloadingChannels)
                }
            }
            ConnectionLogPanel()
            AppVersionPanel()

        case .scores:
            ScoreSourcesPanel()

        case .tips:
            ForEach(Tips.forThisApp) { group in
                panel(group.title) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(group.tips, id: \.self) { tip in
                            HStack(alignment: .firstTextBaseline, spacing: 16) {
                                Text(tr(tip.how))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                    .frame(width: 200, alignment: .leading)
                                Text(tr(tip.what))
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.soft)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }

        case .changelog:
            panel("Changelog") {
                WhatsNewList()
            }
        }
    }

    private func sportRow(_ sport: Sport, index: Int, count: Int) -> some View {
        let hidden = Sport.hidden(hiddenSports).contains(sport)
        return HStack(spacing: 12) {
            Button {
                openSport = openSport == sport ? nil : sport
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: sport.leagues.count > 1 ? (openSport == sport ? "chevron.down" : "chevron.right") : "circle.fill")
                        .font(.system(size: sport.leagues.count > 1 ? 11 : 4, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 14)
                    Image(systemName: sport.symbol)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 20)
                    Text(tr(sport.rawValue))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(hidden ? Theme.muted : Theme.text)
                    Spacer()
                }
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr(sport.leagues.count > 1 ? "Show its leagues" : ""))

            Toggle("", isOn: Binding(
                get: { !hidden },
                set: { show in setHidden(sport, !show) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.accent)
            .help("Show or hide this sport")
            Button { moveSport(index, by: -1) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(IconButtonStyle())
                .disabled(index == 0)
            Button { moveSport(index, by: 1) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(IconButtonStyle())
                .disabled(index == count - 1)
        }
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised.opacity(0.5)))
    }

    private func leagueRow(_ league: League, sportHidden: Bool) -> some View {
        let hidden = League.hidden(hiddenLeagues).contains(league.id)
        return HStack(spacing: 12) {
            LeagueLogo(league: league, size: 22)
            Text(tr(league.name))
                .font(.system(size: 13))
                .foregroundStyle(hidden || sportHidden ? Theme.muted : Theme.soft)
            Spacer()
            Toggle("", isOn: Binding(
                get: { !hidden },
                set: { show in setLeagueHidden(league, !show) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.accent)
            .disabled(sportHidden)
            .help(tr(sportHidden ? "Turn the sport on first" : "Show or hide this league"))
        }
        .padding(.leading, 64)
        .padding(.trailing, 12)
        .frame(height: 40)
    }

    private func setLeagueHidden(_ league: League, _ hide: Bool) {
        var set = League.hidden(hiddenLeagues)
        if hide { set.insert(league.id) } else { set.remove(league.id) }
        hiddenLeagues = League.all.map(\.id).filter { set.contains($0) }.joined(separator: ",")
        model.applyLeagueFilter()
    }

    private func setHidden(_ sport: Sport, _ hide: Bool) {
        var set = Sport.hidden(hiddenSports)
        if hide { set.insert(sport) } else { set.remove(sport) }
        hiddenSports = Sport.allCases.filter { set.contains($0) }.map(\.rawValue).joined(separator: ",")
    }

    private func moveSport(_ index: Int, by delta: Int) {
        var order = Sport.ordered(sportOrder)
        let target = index + delta
        guard order.indices.contains(index), order.indices.contains(target) else { return }
        order.swapAt(index, target)
        sportOrder = Sport.encode(order)
    }

    private var host: String {
        guard let server = model.credentials?.server else { return "" }
        let withScheme = server.contains("://") ? server : "http://" + server
        return URL(string: withScheme)?.host ?? server
    }

    /// An M3U account's guide: typed in, named by the playlist, or none.
    private func guideState(_ creds: XtreamCredentials) -> String {
        if creds.guide != nil { return "Set" }
        if let named = M3U.rememberedGuide(for: creds), !named.isEmpty { return "From the playlist" }
        return "None"
    }

    private var connections: String {
        guard let max = model.account?.maxConnections else { return "–" }
        let active = model.account?.activeConnections.map(String.init) ?? "?"
        return "\(active) of \(max) in use"
    }

    @ViewBuilder
    private var engineNote: some View {
        if PlaybackController.usesVLC {
            Text("Built-in player engine: VLC. Plays nearly every stream format.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
        } else {
            Banner(text: "Built-in player engine: Apple. Many Xtream streams won't play with it. Add the VLCKit package in Xcode to switch to VLC.",
                   icon: "info.circle.fill")
        }
    }

    // MARK: Pieces

    private func hiddenRow(_ name: String, icon: String, button: String = "Show", show: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.muted).frame(width: 18)
            Text(tr(name)).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer()
            Button(tr(button), action: show).buttonStyle(GhostButtonStyle())
        }
    }

    /// 3.157: Settings › Hide & Lock › Parental PIN; turning it off asks for the PIN.
    private var pinLock: Binding<Bool> {
        Binding(get: { model.lock.on }, set: { on in
            if on { model.lock.turn(true) } else { pinStep = .turnOff }
        })
    }

    /// One saved account's panel (3.34, as Android): its name, type and server, On/Off, then what goes with it.
    private func accountPanel<Content: View>(_ acct: XtreamCredentials, on: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr(acct.title)).font(Theme.display(18)).foregroundStyle(Theme.text)
                    Text("\(acct.kindName) · \(acct.host)").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Text(tr(on ? "On" : "Off")).font(.system(size: 13, weight: .bold)).foregroundStyle(on ? Theme.accent : Theme.muted)
            }
            content()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.accent.opacity(0.55) : Theme.border, lineWidth: 1))
    }

    /// `folded`: a short count beside the heading of a long list, which then starts folded (3.164).
    private func panel<Content: View>(_ title: String, folded: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let folded {
                let open = unfolded.contains(title)
                Button { unfolded.formSymmetricDifference([title]) } label: {
                    HStack(spacing: 10) {
                        Text(tr(title)).font(Theme.display(18)).foregroundStyle(Theme.text)
                        Spacer()
                        Text(tr(folded)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
                        Image(systemName: open ? "chevron.down" : "chevron.right")
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 14)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(open ? "Closes the list" : "Opens the list")
            } else {
                Text(tr(title))
                    .font(Theme.display(18))
                    .foregroundStyle(Theme.text)
            }
            if folded == nil || unfolded.contains(title) { content() }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(tr(label))
                .foregroundStyle(Theme.muted)
            Spacer()
            Text(tr(value))
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
        }
        .font(.system(size: 14))
    }

    private func setting<Control: View>(_ label: String, _ help: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr(label))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(tr(help))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            control()
                .labelsHidden()
        }
    }

    private func toggle(_ label: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            Text(tr(label))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text)
        }
        .toggleStyle(.switch)
        .tint(Theme.accent)
    }
}

/// Settings › Updates: which version this is, and checking for a newer one.
struct AppVersionPanel: View {
    @ObservedObject private var updater = AppUpdater.shared

    private var statusText: String {
        switch updater.state {
        case .idle, .checking:
            if case .checking = updater.state { return "Checking…" }
            if updater.isDevelopmentBuild { return "Built in Xcode, so it doesn't update itself" }
            return updater.lastChecked.map { "Checked \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        case .upToDate: return "Up to date"
        case .downloading(let v): return "Downloading version \(v)…"
        case .ready(let v): return "Version \(v) is ready"
        case .failed(let message): return message
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("App version")
                .font(Theme.display(18))
                .foregroundStyle(Theme.text)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TipoffTV (unlocked) \(updater.currentVersion)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(tr(statusText))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                if updater.isReady {
                    Button("Restart to update") { updater.restartToUpdate() }
                        .buttonStyle(AccentButtonStyle())
                } else {
                    Button("Check for updates") {
                        Task { await updater.check(userInitiated: true) }
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(updater.state == .checking)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }
}

/// What used a connection to the provider, newest first: to see what caused 2/2 when only one thing plays.
struct ConnectionLogPanel: View {
    @ObservedObject private var log = ConnLog.shared
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Connection log")
                        .font(Theme.display(18))
                        .foregroundStyle(Theme.text)
                    Text("Streams opened and closed, downloads, and what the provider said was in use.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Button(tr(open ? "Hide" : "Show")) { open.toggle() }
                    .buttonStyle(GhostButtonStyle())
            }
            if open {
                if log.entries.isEmpty {
                    Text("Nothing yet.").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
                ForEach(Array(log.entries.enumerated()), id: \.offset) { _, line in
                    Text(tr(line))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Theme.soft)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }
}

/// 3.99: tests each score source (ESPN, its backup address, official NHL / MLB, the saved schedule) with the
/// VPN off and on, to see what works and what doesn't.
struct ScoreSourcesPanel: View {
    @ObservedObject private var check = SourceCheck.shared

    private func cell(_ id: String, _ vpn: String) -> some View {
        let ok = check.isOK(id, vpn: vpn)
        return Text(tr(check.cell(id, vpn: vpn)))
            .font(.system(size: 13).monospacedDigit())
            .foregroundStyle(ok == nil ? Theme.muted : (ok! ? Theme.text : Theme.danger))
            .frame(width: 130, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Score sources")
                    .font(Theme.display(18))
                    .foregroundStyle(Theme.text)
                Text("Set your VPN, then run the matching test. No backup feed exists for NFL.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }
            HStack {
                Button(tr(check.running == "off" ? "Testing…" : "Test with VPN off")) { Task { await check.run(vpn: "off") } }
                    .buttonStyle(GhostButtonStyle())
                Button(tr(check.running == "on" ? "Testing…" : "Test with VPN on")) { Task { await check.run(vpn: "on") } }
                    .buttonStyle(GhostButtonStyle())
            }
            .disabled(check.running != nil)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    Text("").frame(width: 110, alignment: .leading)
                    Text("VPN off").frame(width: 130, alignment: .leading)
                    Text("VPN on").frame(width: 130, alignment: .leading)
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
                ForEach(SourceCheck.rows, id: \.id) { row in
                    HStack(spacing: 0) {
                        Text(tr(row.name)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                            .frame(width: 110, alignment: .leading)
                        cell(row.id, "off")
                        cell(row.id, "on")
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }
}
