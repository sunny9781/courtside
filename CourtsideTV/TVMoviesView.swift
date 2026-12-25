import SwiftUI

/// Movies and TV Shows on Apple TV (3.35, like Android TV 3.1–3.27): categories down the left (Continue watching,
/// Search, a line, then favourites, folders and categories A–Z), posters on the right, newest release first.
/// Moving onto a category shows its posters; a poster opens its page in their place (Back closes it). Hold select on a
/// category: Favourites, Move to folder, Hide; on a folder: Hide all.
struct TVMoviesView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @ObservedObject private var vod = VodStore.shared
    @AppStorage(Prefs.vodGrouped) private var grouped = true
    let kind: VodKind

    enum SideItem: Hashable { case grouping, refresh, recent, search, row(String) }
    @FocusState private var side: SideItem?
    @State private var lastPoster: String?
    /// 3.87: poster @FocusState isolated in TVVodPosterGrid so swiping posters never redraws TVMoviesView or sidePanel.
    @State private var posterFocusTarget: String?
    @State private var posterFocusNonce = 0
    /// 3.77: 250ms settle delay so fast scrolling through movie/show categories doesn't reload posters on every row.
    @State private var pendingSide: Task<Void, Never>?
    @State private var waitingSide: SideItem?

    private var g: VodGrouping.Result { vod.groupedOf(kind) }

    var body: some View {
        HStack(alignment: .top, spacing: TVLayout.playerGap - 24) {
            sidePanel
                .frame(width: TVLayout.sidebar)
                .padding(.bottom, model.pinned != nil && !model.backdropSession ? TVLayout.playerWidth * 9 / 16 + TVLayout.margin : TVLayout.margin)
                .focusSection()
                .defaultFocus($side, sideTarget, priority: .userInitiated)
            Group {
                if let item = vod.detail {
                    TVVodDetail(item: item)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .focusSection()
        }
        .padding(.trailing, TVLayout.margin)
        .ignoresSafeArea(.container, edges: .horizontal)
        .onAppear {
            vod.show(kind)
            if vod.categoriesLoaded { vod.loadEverything(kind) }
        }
        .onChange(of: kind) { vod.show(kind) }
        .onChange(of: vod.categoriesLoaded) { if vod.categoriesLoaded { vod.loadEverything(kind) } }
        .onChange(of: side) {
            nav.sideFocused = side != nil
            pendingSide?.cancel()
            guard let side else {
                if let waitingSide { applySide(waitingSide) }
                waitingSide = nil
                return
            }
            waitingSide = side
            pendingSide = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                waitingSide = nil
                applySide(side)
            }
        }
        // Back from the page: a film's page closes back to its poster; otherwise to the selected row on the left.
        .onChange(of: nav.sideRequest) {
            if vod.detail != nil {
                vod.closeDetail()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(80))
                    posterFocusTarget = lastPoster
                    posterFocusNonce += 1
                }
            } else {
                side = sideTarget
            }
        }
        .onDisappear { pendingSide?.cancel(); nav.sideFocused = false }
    }

    private func applySide(_ item: SideItem) {
        if case .row(let key) = item, let cat = vod.category(key) {
            if vod.selected != key || vod.detail != nil {
                vod.selected = key
                vod.detail = nil
                vod.load(cat)
            }
        } else if item == .recent {
            if vod.selected != VodStore.continueKey || vod.detail != nil {
                vod.selected = VodStore.continueKey; vod.detail = nil
            }
        } else if item == .search {
            if vod.selected != VodStore.searchKey || vod.detail != nil {
                vod.selected = VodStore.searchKey; vod.detail = nil
            }
        }
    }

    private var sideTarget: SideItem {
        switch vod.selected {
        case VodStore.continueKey?: return vod.recentOf(kind).isEmpty ? .search : .recent
        case VodStore.searchKey?: return .search
        case let key?: return .row(key)
        case nil:
            if !vod.recentOf(kind).isEmpty { return .recent }
            if let first = entries.first(where: { if case .category = $0 { return true }; return false }) {
                return .row(first.id)
            }
            return .search
        }
    }

    // MARK: Left panel

    private enum Entry: Identifiable {
        case category(VodCategory, depth: Int)
        case folder(key: String, name: String, cats: [VodCategory], open: Bool, depth: Int)
        var id: String {
            switch self {
            case .category(let c, _): return c.key
            case .folder(let key, _, _, _, _): return key
            }
        }
    }

    private var entries: [Entry] {
        var out: [Entry] = g.top.map { .category($0, depth: 0) }
        func add(_ rows: [VodGrouping.Row], _ depth: Int) {
            for r in rows {
                switch r {
                case .folder(let key, let name, let inner):
                    let open = vod.openFolders.contains(key)
                    out.append(.folder(key: key, name: name, cats: r.cats, open: open, depth: depth))
                    if open { add(inner, depth + 1) }
                case .cat(let c): out.append(.category(c, depth: depth))
                }
            }
        }
        add(g.rows, 0)
        return out
    }

    private var sidePanel: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 6) {
                Text(tr(kind == .movie ? "MOVIES" : "TV SHOWS"))
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, 22)
                    .padding(.bottom, 4)
                // Group Categories (like the EPG's): off lists every category A–Z (favourites still first).
                Button {
                    grouped.toggle()
                    vod.groupingChanged()
                } label: {
                    HStack {
                        Image(systemName: "folder").frame(width: 34)
                        Text("Group Categories").font(.system(size: 29, weight: .semibold))
                        Spacer()
                        Text(tr(grouped ? "On" : "Off")).font(.system(size: 25, weight: .bold))
                            .foregroundStyle(grouped ? Theme.accent : Theme.muted)
                    }
                }
                .buttonStyle(TVRowButtonStyle())
                .focused($side, equals: .grouping)
                Button {
                    vod.clearCache()
                    model.notice = kind == .movie ? "Refreshing movies…" : "Refreshing TV shows…"
                } label: {
                    HStack {
                        Image(systemName: "arrow.clockwise").frame(width: 34)
                        Text("Refresh list").font(.system(size: 29, weight: .semibold))
                        Spacer()
                    }
                }
                .buttonStyle(TVRowButtonStyle())
                .focused($side, equals: .refresh)
                if !vod.recentOf(kind).isEmpty {
                    sideRow(.recent, symbol: "play.circle", name: "Continue watching", selected: vod.selected == VodStore.continueKey)
                }
                sideRow(.search, symbol: "magnifyingglass", name: "Search", selected: vod.selected == VodStore.searchKey)
                Rectangle().fill(Theme.border).frame(height: 1).padding(.horizontal, 22).padding(.vertical, 6)
                if vod.categoriesLoading && !vod.categoriesLoaded {
                    HStack(spacing: 14) { ProgressView(); Text("Loading…").foregroundStyle(Theme.muted) }.padding(22)
                } else if let error = vod.error, !vod.categoriesLoaded {
                    Text(tr(error)).font(.system(size: 23)).foregroundStyle(Theme.muted).padding(22)
                }
                ForEach(entries) { entry in
                    switch entry {
                    case .category(let cat, let depth):
                        categoryRow(cat, depth: depth)
                    case .folder(let key, let name, let cats, let open, let depth):
                        folderRow(key: key, name: name, cats: cats, open: open, depth: depth)
                    }
                }
            }
            .padding(.vertical, 20)
            .padding(.leading, 8)
        }
        // 3.54 (Sunny): Back closes the folder you're in (or on) and lands on it, like the Live TV categories; with
        // no folder to close it goes on to the tabs as before (TVShell).
        .onExitCommand(perform: folderToClose.map { key in {
            vod.toggleFolder(key)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                side = .row(key)
            }
        } })
    }

    /// The folder Back closes: the focused row itself when it's an open folder, else the folder that row sits in.
    private var folderToClose: String? {
        guard case .row(let focused) = side else { return nil }
        func find(_ rows: [VodGrouping.Row], parent: String?) -> String?? {
            for r in rows {
                switch r {
                case .folder(let key, _, let inner):
                    let open = vod.openFolders.contains(key)
                    if key == focused { return .some(open ? key : parent) }
                    if open, let hit = find(inner, parent: key) { return hit }
                case .cat(let c):
                    if c.key == focused { return .some(parent) }
                }
            }
            return nil
        }
        return find(g.rows, parent: nil) ?? nil
    }

    private func sideRow(_ item: SideItem, symbol: String, name: String, selected: Bool) -> some View {
        Button {
            pendingSide?.cancel(); waitingSide = nil; applySide(item)
            posterFocusTarget = firstPosterKey
            posterFocusNonce += 1
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).frame(width: 34)
                Text(tr(name)).font(.system(size: 29, weight: .semibold)).lineLimit(1)
                Spacer()
            }
        }
        .buttonStyle(TVRowButtonStyle(selected: selected))
        .focused($side, equals: item)
    }

    private func categoryRow(_ cat: VodCategory, depth: Int) -> some View {
        let fav = vod.isFavourite(cat)
        return Button {
            pendingSide?.cancel(); waitingSide = nil; applySide(.row(cat.key))
            posterFocusTarget = firstPosterKey
            posterFocusNonce += 1
        } label: {
            HStack(spacing: 12) {
                if fav { Image(systemName: "heart.fill").font(.system(size: 23)).foregroundStyle(Theme.accent) }
                Text(tr(cat.label)).font(.system(size: 29, weight: .semibold)).lineLimit(1)
                Spacer()
                if vod.listLoading.contains(cat.key) { ProgressView().scaleEffect(0.7) }
            }
            .padding(.leading, CGFloat(depth) * 26)
        }
        .buttonStyle(TVRowButtonStyle(selected: vod.selected == cat.key))
        .focused($side, equals: .row(cat.key))
        .contextMenu {
            Button(tr(fav ? "Remove from Favourites" : "Add to Favourites"), systemImage: fav ? "heart.slash" : "heart") {
                vod.toggleFavourite(cat)
            }
            Menu("Move to folder…", systemImage: "folder") { moveMenu(cat) }
            LockButton(locked: model.lock.locked(cat)) { model.setLocked(cat.label, vod: [cat], $0) }
            Button("Hide", systemImage: "eye.slash") {
                vod.setHidden([cat], hide: true)
                model.notice = "\(cat.label) is hidden. Settings › Hide & Lock brings it back."
            }
        }
    }

    @ViewBuilder
    private func moveMenu(_ cat: VodCategory) -> some View {
        ForEach(VodGrouping.moveTargets, id: \.self) { to in
            Button(tr(to)) { move(cat, to, label: to) }
        }
        ForEach(countries, id: \.self) { c in
            Button("Countries › \(c)") { move(cat, "\(VodGrouping.countriesFolder)/\(c)", label: "Countries › \(c)") }
        }
        Button("No folder") { move(cat, "", label: "no folder") }
        if vod.moved[cat.key] != nil {
            Button("Sort automatically") { move(cat, nil, label: "") }
        }
    }

    private func move(_ cat: VodCategory, _ to: String?, label: String) {
        vod.move(cat, to: to)
        model.notice = to == nil ? "\(cat.label) is sorted automatically again." : "\(cat.label) moved to \(label)."
    }

    /// The countries already in this tab's Countries folder (for Move to folder).
    private var countries: [String] {
        guard let folder = g.rows.first(where: { $0.label == VodGrouping.countriesFolder }),
              case .folder(_, _, let rows) = folder else { return [] }
        var names: [String] = []
        for r in rows {
            switch r {
            case .folder(_, let name, _): names.append(name)
            case .cat(let c): if let p = VodGrouping.place(c.name) { names.append(p.country) }
            }
        }
        return Array(Set(names)).sorted { NaturalOrder.less($0.lowercased(), $1.lowercased()) }
    }

    private func folderRow(key: String, name: String, cats: [VodCategory], open: Bool, depth: Int) -> some View {
        Button {
            vod.toggleFolder(key)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: open ? "folder.fill" : "folder").frame(width: 34)
                Text(tr(name)).font(.system(size: 29, weight: .semibold)).lineLimit(1)
                Spacer()
                Text("\(cats.count)").font(.system(size: 23)).opacity(0.8)
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 23))
            }
            .padding(.leading, CGFloat(depth) * 26)
        }
        .buttonStyle(TVRowButtonStyle())
        .focused($side, equals: .row(key))
        .contextMenu {
            LockButton(locked: cats.allSatisfy { model.lock.locked($0) }) { model.setLocked(name, vod: cats, $0) }
            Button("Hide all \(cats.count) categories", systemImage: "eye.slash") {
                vod.setHidden(cats, hide: true)
                model.notice = "\(name) is hidden. Settings › Hide & Lock brings its categories back."
            }
        }
    }

    // MARK: Right side

    private var items: [VodItem] {
        switch vod.selected {
        case VodStore.searchKey?: return vod.searchResults()
        case VodStore.continueKey?: return vod.recentOf(kind).map(\.item)
        case let key?: return vod.lists[key] ?? []
        case nil: return []
        }
    }

    private var firstPosterKey: String? { items.first?.key }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            if vod.selected == VodStore.searchKey {
                TextField(kind == .movie ? "Search movies" : "Search TV shows", text: $vod.query)
                    .font(.system(size: 29))
                    .padding(.horizontal, 8)
                if vod.query.trimmingCharacters(in: .whitespaces).count < 2 {
                    Text(tr(vod.everything[kind] == nil && vod.everythingLoading.contains(kind)
                         ? "Type at least two letters. The full list is still downloading, so only the categories you've opened are searched."
                         : "Type at least two letters."))
                        .font(.system(size: 25)).foregroundStyle(Theme.muted).padding(.horizontal, 8)
                }
            }
            if vod.selected == VodStore.continueKey && !items.isEmpty {
                HStack {
                    Text("Hold select on a title to reset its watch history.")
                        .font(.system(size: 23)).foregroundStyle(Theme.muted)
                    Spacer()
                    Button {
                        vod.clearProgress(for: kind)
                        model.notice = kind == .movie ? "Cleared movie watch history." : "Cleared TV show watch history."
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "trash").font(.system(size: 23))
                            Text("Clear Continue watching").font(.system(size: 25, weight: .semibold))
                        }
                        .padding(.horizontal, 18).padding(.vertical, 10)
                    }
                    .buttonStyle(TVRowButtonStyle())
                }
                .padding(.horizontal, 20)
            }
            if let key = vod.selected, key != VodStore.searchKey, key != VodStore.continueKey,
               vod.lists[key] == nil {
                HStack(spacing: 14) { ProgressView(); Text("Loading…").font(.system(size: 29)).foregroundStyle(Theme.muted) }
                    .padding(22)
            } else if items.isEmpty && vod.selected != VodStore.searchKey && vod.selected != nil {
                Text("Nothing here.").font(.system(size: 29)).foregroundStyle(Theme.muted).padding(22)
            }
            TVVodPosterGrid(kind: kind, items: items, isContinue: vod.selected == VodStore.continueKey,
                            bottomMargin: model.pinned != nil ? TVLayout.barHeight + TVLayout.margin : TVLayout.margin,
                            focusTarget: posterFocusTarget, focusNonce: posterFocusNonce,
                            onPick: { item in
                                lastPoster = item.key
                                if vod.selected == VodStore.continueKey, let r = vod.recentOf(kind).first(where: { $0.item.key == item.key }) {
                                    vod.resume(r)
                                } else {
                                    vod.open(item)
                                }
                            })
        }
        .padding(.top, 20)
    }
}

/// 3.87: Isolated poster grid so poster @FocusState changes never redraw TVMoviesView or recompute category folders.
private struct TVVodPosterGrid: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var vod = VodStore.shared
    let kind: VodKind
    let items: [VodItem]
    let isContinue: Bool
    let bottomMargin: CGFloat
    let focusTarget: String?
    let focusNonce: Int
    let onPick: (VodItem) -> Void
    @FocusState private var poster: String?

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 32, alignment: .top), count: 5)

    var body: some View {
        ScrollView(.vertical) {
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 40) {
                ForEach(items) { item in
                    let p = progress(item)
                    Button { onPick(item) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            VodPoster(item: item, progress: p, corner: 12)
                            Text(tr(item.name)).font(.system(size: 23, weight: .semibold)).lineLimit(2)
                                .foregroundStyle(Theme.text)
                            Text(tr(caption(item))).font(.system(size: 23)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                    .buttonStyle(.borderless)
                    .focused($poster, equals: item.key)
                    .contextMenu {
                        if isContinue || p != nil {
                            Button("Reset watch history", systemImage: "arrow.counterclockwise", role: .destructive) {
                                vod.removeProgress(for: item)
                                model.notice = "Reset watch history for \(item.name)."
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
        }
        .contentMargins(.bottom, bottomMargin, for: .scrollContent)
        .onChange(of: focusNonce) {
            if let focusTarget { poster = focusTarget }
        }
    }

    private func progress(_ item: VodItem) -> Double? {
        if let r = vod.recent.first(where: { $0.item.key == item.key }) { return r.fraction }
        return vod.spot(item.key).map(\.fraction)
    }

    private func caption(_ item: VodItem) -> String {
        if isContinue, let r = vod.recentOf(kind).first(where: { $0.item.key == item.key }),
           let label = r.episodeLabel { return label }
        return [item.year, item.rating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: "  ")
    }
}

/// A film's or show's page: picture, title, details, plot, Play (Resume / From the start); a show's seasons and
/// episodes. Replaces the posters; Back closes it.
struct TVVodDetail: View {
    @ObservedObject private var vod = VodStore.shared
    let item: VodItem
    @State private var season: Int?
    @FocusState private var focus: String?

    private var details: VodDetails? { vod.details[item.key] }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .top, spacing: 40) {
                    VodPoster(item: item, corner: 14)
                        .frame(width: 280)
                    VStack(alignment: .leading, spacing: 14) {
                        Text(tr(item.name)).font(.system(size: 44, weight: .bold)).foregroundStyle(Theme.text).lineLimit(2)
                        Text(tr(facts)).font(.system(size: 25)).foregroundStyle(Theme.muted)
                        if let plot = details?.plot {
                            Text(tr(plot)).font(.system(size: 25)).foregroundStyle(Theme.soft).lineLimit(6)
                        }
                        if let cast = details?.cast {
                            Text("Cast: \(cast)").font(.system(size: 23)).foregroundStyle(Theme.muted).lineLimit(2)
                        }
                        if let d = details?.director {
                            Text("Director: \(d)").font(.system(size: 23)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                        if vod.detailLoading && details == nil { ProgressView() }
                        if let e = vod.detailError, details == nil {
                            Text(tr(e)).font(.system(size: 23)).foregroundStyle(Theme.muted)
                        }
                        if item.kind == .movie { movieButtons }
                    }
                }
                if item.kind == .series, let d = details { seasons(d) }
            }
            .padding(.top, 30)
            .padding(.horizontal, 20)
        }
        .onAppear { focus = "play" }
    }

    private var facts: String {
        var parts: [String] = []
        if let y = details?.year ?? item.year { parts.append(y) }
        if let d = details?.durationSecs, d > 0 { parts.append(vodDuration(d)) }
        if let r = details?.rating ?? item.rating { parts.append("★ \(r)") }
        if let g = details?.genre { parts.append(g) }
        return parts.joined(separator: "  ·  ")
    }

    @ViewBuilder
    private var movieButtons: some View {
        let spot = vod.spot(item.key)
        HStack(spacing: 20) {
            if let spot, !spot.finished, spot.position > 0 {
                Button { vod.playMovie(item) } label: {
                    Label("Resume from \(vodClock(spot.position))", systemImage: "play.fill").font(.system(size: 29, weight: .semibold))
                }
                .focused($focus, equals: "play")
                Button { vod.playMovie(item, fromStart: true) } label: {
                    Label("From the start", systemImage: "backward.end.fill").font(.system(size: 29, weight: .semibold))
                }
            } else {
                Button { vod.playMovie(item) } label: {
                    Label("Play", systemImage: "play.fill").font(.system(size: 29, weight: .semibold))
                }
                .focused($focus, equals: "play")
            }
        }
        .padding(.top, 10)
    }

    @ViewBuilder
    private func seasons(_ d: VodDetails) -> some View {
        let current = vod.currentEpisode(item)
        let shown = season ?? current?.season ?? d.seasons.first?.number
        VStack(alignment: .leading, spacing: 18) {
            if let current {
                Button { vod.playEpisode(item, current) } label: {
                    Label(tr(resumeLabel(current)), systemImage: "play.fill").font(.system(size: 29, weight: .semibold))
                }
                .focused($focus, equals: "play")
            }
            if d.seasons.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(d.seasons, id: \.number) { s in
                            Button { season = s.number } label: {
                                Text(tr(s.name)).font(.system(size: 25, weight: .semibold))
                                    .foregroundStyle(s.number == shown ? Theme.accent : Theme.text)
                            }
                        }
                    }
                    .padding(.vertical, 10)
                }
            }
            if d.seasons.isEmpty {
                Text("No episodes listed.").font(.system(size: 25)).foregroundStyle(Theme.muted)
            }
            ForEach(d.seasons.first { $0.number == shown }?.episodes ?? []) { e in
                Button { vod.playEpisode(item, e) } label: {
                    HStack(spacing: 18) {
                        Text(tr(e.label)).font(.system(size: 25, weight: .bold)).frame(width: 110, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr(e.title)).font(.system(size: 25, weight: .semibold)).lineLimit(1)
                            if let plot = e.plot { Text(tr(plot)).font(.system(size: 23)).opacity(0.7).lineLimit(2) }
                        }
                        Spacer()
                        if let s = vod.spot(e.key) {
                            Text(tr(s.finished ? "Watched" : vodClock(s.position))).font(.system(size: 23)).opacity(0.7)
                        } else if e.durationSecs > 0 {
                            Text(tr(vodDuration(e.durationSecs))).font(.system(size: 23)).opacity(0.7)
                        }
                    }
                }
                .buttonStyle(TVRowButtonStyle())
            }
        }
    }

    private func resumeLabel(_ e: VodEpisode) -> String {
        if let s = vod.spot(e.key), !s.finished, s.position > 0 { return "Resume \(e.label) from \(vodClock(s.position))" }
        return "Play \(e.label)"
    }
}

/// The film player on Apple TV: the picture full screen; the centre button or Play/Pause pauses; left and right move
/// back 10 seconds and forward 30; down shows audio, subtitles and next episode; Back saves your place and closes.
struct TVVodPlayerView: View {
    @ObservedObject private var player = VodPlayerController.shared
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var choosing: Choice?
    @FocusState private var focused: Bool

    enum Choice: Identifiable { case audio, subtitles; var id: Self { self } }

    var body: some View {
        Button { player.togglePause(); poke() } label: {
            ZStack {
                Color.black.ignoresSafeArea()
                VodVideoSurface(view: player.view).ignoresSafeArea()
                if player.buffering && player.failed == nil {
                    ProgressView().scaleEffect(1.6)
                }
                if let failed = player.failed {
                    Text(tr(failed)).font(.system(size: 34, weight: .semibold)).foregroundStyle(Theme.text)
                        .padding(30).background(RoundedRectangle(cornerRadius: 20).fill(.black.opacity(0.8)))
                }
                if showControls || !player.playing { controls.transition(.opacity) }
            }
        }
        .buttonStyle(TVBareButtonStyle())
        .focused($focused)
        .onMoveCommand { d in
            switch d {
            case .left: player.skip(-10)
            case .right: player.skip(30)
            case .down:
                let hasMenu = !player.subtitleTracks.isEmpty || player.audioTracks.count >= 2 || player.play?.next.isEmpty == false
                choosing = hasMenu ? .audio : nil
            default: break
            }
            poke()
        }
        .onPlayPauseCommand { player.togglePause(); poke() }
        .onExitCommand { player.close() }
        .onAppear { focused = true; poke() }
        .confirmationDialog(choosing == .subtitles ? "Subtitles" : "Sound", isPresented: Binding(
            get: { choosing != nil }, set: { if !$0 { choosing = nil } })) {
            if choosing == .audio {
                ForEach(player.audioTracks) { t in Button(tr(t.name)) { player.setAudio(t.id) } }
                if !player.subtitleTracks.isEmpty { Button("Subtitles…") { Task { choosing = .subtitles } } }
                if player.play?.next.isEmpty == false { Button("Next episode") { player.nextEpisode() } }
            } else {
                Button("Off") { player.setSubtitle(-1) }
                ForEach(player.subtitleTracks) { t in Button(tr(t.name)) { player.setSubtitle(t.id) } }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(tr(player.play?.title ?? "")).font(.system(size: 38, weight: .bold))
                if let e = player.episode {
                    Text("\(e.label) · \(e.title)").font(.system(size: 29)).opacity(0.8)
                }
                ForEach(player.infoChips, id: \.self) { chip in
                    Text(tr(chip)).font(.system(size: 23, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().stroke(Color.white.opacity(0.6)))
                }
                Spacer()
                Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 34))
            }
            VodProgressLine(position: player.position, duration: player.duration, height: 8,
                            font: .system(size: 25, weight: .semibold))
            Text("Left: back 10 s   ·   Right: forward 30 s   ·   Down: sound, subtitles\(player.play?.next.isEmpty == false ? ", next episode" : "")   ·   Back: close")
                .font(.system(size: 23)).opacity(0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 80)
        .padding(.bottom, 60)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom).ignoresSafeArea())
    }

    private func poke() {
        withAnimation { showControls = true }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && player.playing { withAnimation { showControls = false } }
        }
    }
}
