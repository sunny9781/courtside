import SwiftUI

/// Movies and TV Shows on the Mac (3.35, like Android's TV layout): categories down the left (Group Categories, Continue
/// watching, Search, then favourites, folders and categories A–Z), posters on the right, newest release first; a
/// film's or show's page in their place. Right-click a category: Favourites, Move to folder, Hide.
struct MacMoviesView: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var vod = VodStore.shared
    @AppStorage(Prefs.vodGrouped) private var grouped = true
    let kind: VodKind

    private var g: VodGrouping.Result { vod.groupedOf(kind) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 290)
                .background(Theme.card.opacity(0.5))
            Rectangle().fill(Theme.border).frame(width: 1)
            Group {
                if let item = vod.detail {
                    MacVodDetail(item: item)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear {
            vod.show(kind)
            if vod.categoriesLoaded { vod.loadEverything(kind) }
            if vod.selected == nil { vod.selected = vod.recentOf(kind).isEmpty ? nil : VodStore.continueKey }
        }
        .onChange(of: kind) { vod.show(kind) }
        .onChange(of: vod.categoriesLoaded) { if vod.categoriesLoaded { vod.loadEverything(kind) } }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                Toggle(isOn: Binding(get: { grouped }, set: { grouped = $0; vod.groupingChanged() })) {
                    Text("Group Categories").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.soft)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                if !vod.recentOf(kind).isEmpty {
                    row(symbol: "play.circle", name: "Continue watching", selected: vod.selected == VodStore.continueKey) {
                        pick(VodStore.continueKey)
                    }
                }
                row(symbol: "magnifyingglass", name: "Search", selected: vod.selected == VodStore.searchKey) {
                    pick(VodStore.searchKey)
                }
                Rectangle().fill(Theme.border).frame(height: 1).padding(.vertical, 6).padding(.horizontal, 12)
                if vod.categoriesLoading && !vod.categoriesLoaded {
                    HStack { ProgressView().controlSize(.small); Text("Loading…").foregroundStyle(Theme.muted) }.padding(12)
                } else if let error = vod.error, !vod.categoriesLoaded {
                    Text(tr(error)).font(.system(size: 12)).foregroundStyle(Theme.muted).padding(12)
                }
                ForEach(g.top) { categoryRow($0, depth: 0) }
                rows(g.rows, depth: 0)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
        }
    }

    private func rows(_ list: [VodGrouping.Row], depth: Int) -> AnyView {
        AnyView(ForEach(list) { r in
            switch r {
            case .cat(let c):
                categoryRow(c, depth: depth)
            case .folder(let key, let name, let inner):
                let open = vod.openFolders.contains(key)
                let cats = r.cats
                row(symbol: open ? "folder.fill" : "folder", name: name, selected: false, depth: depth,
                    trailing: "\(cats.count)") { vod.toggleFolder(key) }
                    .contextMenu {
                        LockButton(locked: cats.allSatisfy { model.lock.locked($0) }) { model.setLocked(name, vod: cats, $0) }
                        Button("Hide all \(cats.count) categories") {
                            vod.setHidden(cats, hide: true)
                            model.notice = "\(name) is hidden. Settings › Hide & Lock brings its categories back."
                        }
                    }
                if open { rows(inner, depth: depth + 1) }
            }
        })
    }

    private func pick(_ key: String) {
        vod.selected = key
        vod.detail = nil
        if let cat = vod.category(key) { vod.load(cat) }
    }

    private func row(symbol: String?, name: String, selected: Bool, depth: Int = 0, trailing: String? = nil,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).frame(width: 18).foregroundStyle(Theme.muted) }
                Text(tr(name)).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer()
                if let trailing { Text(tr(trailing)).font(.system(size: 11)).foregroundStyle(Theme.muted) }
            }
            .foregroundStyle(selected ? Theme.text : Theme.soft)
            .padding(.leading, 10 + CGFloat(depth) * 16)
            .padding(.trailing, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.selectedFill : AnyShapeStyle(Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func categoryRow(_ cat: VodCategory, depth: Int) -> some View {
        let fav = vod.isFavourite(cat)
        return row(symbol: fav ? "heart.fill" : nil, name: cat.label, selected: vod.selected == cat.key, depth: depth,
                   trailing: vod.listLoading.contains(cat.key) ? "…" : nil) { pick(cat.key) }
            .contextMenu {
                Button(tr(fav ? "Remove from Favourites" : "Add to Favourites")) { vod.toggleFavourite(cat) }
                Menu("Move to folder") {
                    ForEach(VodGrouping.moveTargets, id: \.self) { to in Button(tr(to)) { move(cat, to, to) } }
                    ForEach(countries, id: \.self) { c in
                        Button("Countries › \(c)") { move(cat, "\(VodGrouping.countriesFolder)/\(c)", "Countries › \(c)") }
                    }
                    Button("No folder") { move(cat, "", "no folder") }
                    if vod.moved[cat.key] != nil { Button("Sort automatically") { move(cat, nil, "") } }
                }
                LockButton(locked: model.lock.locked(cat)) { model.setLocked(cat.label, vod: [cat], $0) }
                Button("Hide") {
                    vod.setHidden([cat], hide: true)
                    model.notice = "\(cat.label) is hidden. Settings › Hide & Lock brings it back."
                }
            }
    }

    private func move(_ cat: VodCategory, _ to: String?, _ label: String) {
        vod.move(cat, to: to)
        model.notice = to == nil ? "\(cat.label) is sorted automatically again." : "\(cat.label) moved to \(label)."
    }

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

    // MARK: Posters

    private var items: [VodItem] {
        switch vod.selected {
        case VodStore.searchKey?: return vod.searchResults()
        case VodStore.continueKey?: return vod.recentOf(kind).map(\.item)
        case let key?: return vod.lists[key] ?? []
        case nil: return []
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            if vod.selected == VodStore.searchKey {
                Field(placeholder: kind == .movie ? "Search movies" : "Search TV shows", text: $vod.query, clearable: true)
                    .frame(maxWidth: 420)
            }
            if vod.selected == nil {
                Text("Pick a category on the left.").foregroundStyle(Theme.muted)
            } else if let key = vod.selected, key != VodStore.searchKey, key != VodStore.continueKey, vod.lists[key] == nil {
                HStack { ProgressView().controlSize(.small); Text("Loading…").foregroundStyle(Theme.muted) }
            } else if items.isEmpty && vod.selected != VodStore.searchKey {
                Text("Nothing here.").foregroundStyle(Theme.muted)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 18)], alignment: .leading, spacing: 22) {
                    ForEach(items) { item in
                        Button {
                            if vod.selected == VodStore.continueKey,
                               let r = vod.recentOf(kind).first(where: { $0.item.key == item.key }) {
                                vod.resume(r)
                            } else {
                                vod.open(item)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                VodPoster(item: item, progress: progress(item), corner: 8)
                                Text(tr(item.name)).font(.system(size: 12, weight: .semibold)).lineLimit(2).foregroundStyle(Theme.text)
                                Text(tr(caption(item))).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .padding(20)
    }

    private func progress(_ item: VodItem) -> Double? {
        if let r = vod.recent.first(where: { $0.item.key == item.key }) { return r.fraction }
        return vod.spot(item.key).map(\.fraction)
    }

    private func caption(_ item: VodItem) -> String {
        if vod.selected == VodStore.continueKey, let r = vod.recentOf(kind).first(where: { $0.item.key == item.key }),
           let label = r.episodeLabel { return label }
        return [item.year, item.rating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: "  ")
    }
}

/// A film's or show's page on the Mac.
struct MacVodDetail: View {
    @ObservedObject private var vod = VodStore.shared
    let item: VodItem
    @State private var season: Int?

    private var details: VodDetails? { vod.details[item.key] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { vod.closeDetail() } label: { Label("Back", systemImage: "chevron.left") }
                    .buttonStyle(GhostButtonStyle())
                    .keyboardShortcut(.escape, modifiers: [])
                HStack(alignment: .top, spacing: 24) {
                    VodPoster(item: item, corner: 10).frame(width: 200)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr(item.name)).font(Theme.display(26)).foregroundStyle(Theme.text)
                        Text(tr(facts)).font(.system(size: 13)).foregroundStyle(Theme.muted)
                        if let plot = details?.plot { Text(tr(plot)).font(.system(size: 14)).foregroundStyle(Theme.soft) }
                        if let cast = details?.cast { Text("Cast: \(cast)").font(.system(size: 12)).foregroundStyle(Theme.muted) }
                        if let d = details?.director { Text("Director: \(d)").font(.system(size: 12)).foregroundStyle(Theme.muted) }
                        if vod.detailLoading && details == nil { ProgressView().controlSize(.small) }
                        if let e = vod.detailError, details == nil { Text(tr(e)).foregroundStyle(Theme.muted) }
                        if item.kind == .movie { movieButtons.padding(.top, 6) }
                    }
                }
                if item.kind == .series, let d = details { seasons(d) }
            }
            .padding(24)
        }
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
        HStack(spacing: 10) {
            if let spot, !spot.finished, spot.position > 0 {
                Button { vod.playMovie(item) } label: { Label("Resume from \(vodClock(spot.position))", systemImage: "play.fill") }
                    .buttonStyle(AccentButtonStyle())
                Button { vod.playMovie(item, fromStart: true) } label: { Label("From the start", systemImage: "backward.end.fill") }
                    .buttonStyle(GhostButtonStyle())
            } else {
                Button { vod.playMovie(item) } label: { Label("Play", systemImage: "play.fill") }
                    .buttonStyle(AccentButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func seasons(_ d: VodDetails) -> some View {
        let current = vod.currentEpisode(item)
        let shown = season ?? current?.season ?? d.seasons.first?.number
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let current {
                    Button { vod.playEpisode(item, current) } label: { Label(tr(resumeLabel(current)), systemImage: "play.fill") }
                        .buttonStyle(AccentButtonStyle())
                }
                if d.seasons.count > 1 {
                    Picker("", selection: Binding(get: { shown ?? 1 }, set: { season = $0 })) {
                        ForEach(d.seasons, id: \.number) { s in Text(tr(s.name)).tag(s.number) }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }
            }
            if d.seasons.isEmpty { Text("No episodes listed.").foregroundStyle(Theme.muted) }
            ForEach(d.seasons.first { $0.number == shown }?.episodes ?? []) { e in
                Button { vod.playEpisode(item, e) } label: {
                    HStack(alignment: .top, spacing: 14) {
                        Text(tr(e.label)).font(.system(size: 13, weight: .bold)).frame(width: 64, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr(e.title)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            if let plot = e.plot { Text(tr(plot)).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(2) }
                        }
                        Spacer()
                        if let s = vod.spot(e.key) {
                            Text(tr(s.finished ? "Watched" : vodClock(s.position))).font(.system(size: 12)).foregroundStyle(Theme.muted)
                        } else if e.durationSecs > 0 {
                            Text(tr(vodDuration(e.durationSecs))).font(.system(size: 12)).foregroundStyle(Theme.muted)
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func resumeLabel(_ e: VodEpisode) -> String {
        if let s = vod.spot(e.key), !s.finished, s.position > 0 { return "Resume \(e.label) from \(vodClock(s.position))" }
        return "Play \(e.label)"
    }
}

/// The film player on the Mac, over the whole window: Space pauses, ← and → move back 10 s and forward 30 s, Esc
/// saves your place and closes. Sound and subtitles from the menu at the top right.
struct MacVodPlayerView: View {
    @ObservedObject private var player = VodPlayerController.shared
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var dragging: Double?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black
            VodVideoSurface(view: player.view)
            if player.buffering && player.failed == nil { ProgressView().controlSize(.large) }
            if let failed = player.failed {
                Text(tr(failed)).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .padding(20).background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.8)))
            }
            if showControls || !player.playing || player.failed != nil { controls.transition(.opacity) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 1) { player.togglePause(); poke() }
        .onContinuousHover { _ in poke() }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.space) { player.togglePause(); poke(); return .handled }
        .onKeyPress(.leftArrow) { player.skip(-10); poke(); return .handled }
        .onKeyPress(.rightArrow) { player.skip(30); poke(); return .handled }
        .onKeyPress(.escape) { player.close(); return .handled }
        .onAppear { focused = true; poke() }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr(player.play?.title ?? "")).font(.system(size: 18, weight: .bold))
                    if let e = player.episode { Text("\(e.label) · \(e.title)").font(.system(size: 13)).opacity(0.8) }
                    if !player.infoChips.isEmpty { Text(tr(player.infoChips.joined(separator: " · "))).font(.system(size: 11)).opacity(0.7) }
                }
                Spacer()
                Menu {
                    if player.audioTracks.count > 1 {
                        Section("Sound") {
                            ForEach(player.audioTracks) { t in
                                Toggle(tr(t.name), isOn: Binding(get: { player.audioTrack == t.id }, set: { if $0 { player.setAudio(t.id) } }))
                            }
                        }
                    }
                    Section("Subtitles") {
                        Toggle("Off", isOn: Binding(get: { player.subtitleTrack < 0 }, set: { if $0 { player.setSubtitle(-1) } }))
                        ForEach(player.subtitleTracks) { t in
                            Toggle(tr(t.name), isOn: Binding(get: { player.subtitleTrack == t.id }, set: { if $0 { player.setSubtitle(t.id) } }))
                        }
                    }
                } label: {
                    Image(systemName: "captions.bubble")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 44)
                Button("Done") { player.close() }
                    .buttonStyle(GhostButtonStyle(tint: .white))
            }
            .padding(18)
            .background(LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
            Spacer()
            VStack(spacing: 8) {
                Slider(value: Binding(get: { dragging ?? Double(player.position) }, set: { dragging = $0; poke() }),
                       in: 0...Double(max(1, player.duration))) { editing in
                    if !editing, let d = dragging { player.seek(to: Int(d)); dragging = nil }
                }
                .tint(Theme.accent)
                HStack(spacing: 20) {
                    Text(tr(vodClock(Int(dragging ?? Double(player.position))))).monospacedDigit()
                    Spacer()
                    Button { player.skip(-10) } label: { Image(systemName: "gobackward.10") }.buttonStyle(.plain)
                    Button { player.togglePause() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 22)) }
                        .buttonStyle(.plain)
                    Button { player.skip(30) } label: { Image(systemName: "goforward.30") }.buttonStyle(.plain)
                    if player.play?.next.isEmpty == false {
                        Button("Next episode") { player.nextEpisode() }.buttonStyle(GhostButtonStyle(tint: .white))
                    }
                    Spacer()
                    Text(tr(player.duration > 0 ? vodClock(player.duration) : "--:--")).monospacedDigit()
                }
                .font(.system(size: 13))
            }
            .padding(18)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
        }
        .foregroundStyle(.white)
    }

    private func poke() {
        if !showControls { withAnimation { showControls = true } }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled && player.playing && dragging == nil { withAnimation { showControls = false } }
        }
    }
}
