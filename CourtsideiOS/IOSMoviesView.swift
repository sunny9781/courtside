import SwiftUI

/// Movies and TV Shows on iPhone and iPad (3.35, like Android's phone screens): a list of categories (Continue
/// watching on top, then favourites, folders and categories A–Z; search at the top), then posters (newest release
/// first), then a film's or show's page. Press and hold a category: Favourites, Move to folder, Hide.
struct IOSMoviesView: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var vod = VodStore.shared
    @AppStorage(Prefs.vodGrouped) private var grouped = true
    let kind: VodKind
    @State private var path: [Route] = []

    enum Route: Hashable {
        case category(String)
        case item(VodItem)
    }

    private var g: VodGrouping.Result { vod.groupedOf(kind) }
    private var title: String { kind == .movie ? "Movies" : "TV Shows" }
    private var searching: Bool { vod.query.trimmingCharacters(in: .whitespaces).count >= 2 }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Group {
                if searching {
                    Section {
                        posterGrid(vod.searchResults())
                    } header: {
                        Text(tr(vod.everything[kind] == nil ? "In the categories opened so far" : "Results"))
                    }
                } else {
                    if !vod.recentOf(kind).isEmpty {
                        Section("Continue watching") { recentRow }
                    }
                    if vod.categoriesLoading && !vod.categoriesLoaded {
                        HStack { ProgressView(); Text("Loading…").foregroundStyle(Theme.muted) }
                    } else if let error = vod.error, !vod.categoriesLoaded {
                        Text(tr(error)).foregroundStyle(Theme.muted)
                    }
                    if !g.top.isEmpty {
                        Section("Favourites") { ForEach(g.top) { categoryRow($0) } }
                    }
                    Section(tr(g.top.isEmpty ? "" : "All")) {
                        ForEach(g.rows) { row in rowView(row) }
                    }
                }
                }
                .listRowBackground(Theme.card)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(PageBackground())
            .navigationTitle(tr(title))
            .searchable(text: $vod.query, prompt: kind == .movie ? "Search movies" : "Search TV shows")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        grouped.toggle()
                        vod.groupingChanged()
                    } label: {
                        Label("Group Categories", systemImage: grouped ? "folder.fill" : "folder")
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .category(let key):
                    IOSVodCategoryView(categoryKey: key)
                case .item(let item):
                    IOSVodDetail(item: item)
                }
            }
        }
        .onAppear { vod.show(kind); if vod.categoriesLoaded { vod.loadEverything(kind) } }
        .onChange(of: vod.categoriesLoaded) { if vod.categoriesLoaded { vod.loadEverything(kind) } }
    }

    private var recentRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(vod.recentOf(kind)) { r in
                    Button { vod.resume(r); if r.item.kind == .series { path.append(.item(r.item)) } } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            VodPoster(item: r.item, progress: r.fraction, corner: 8).frame(width: 104)
                            Text(tr(r.episodeLabel ?? r.item.name)).font(.caption).lineLimit(1).frame(width: 104, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func posterGrid(_ items: [VodItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 16) {
            ForEach(items) { item in
                NavigationLink(value: Route.item(item)) {
                    VStack(alignment: .leading, spacing: 4) {
                        VodPoster(item: item, progress: vod.spot(item.key)?.fraction, corner: 8)
                        Text(tr(item.name)).font(.caption.weight(.semibold)).lineLimit(2).foregroundStyle(Theme.text)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
    }

    private func rowView(_ row: VodGrouping.Row) -> AnyView {
        switch row {
        case .cat(let c):
            return AnyView(categoryRow(c))
        case .folder(let key, let name, let rows):
            let cats = row.cats
            return AnyView(DisclosureGroup(isExpanded: Binding(get: { vod.openFolders.contains(key) },
                                                               set: { _ in vod.toggleFolder(key) })) {
                ForEach(rows) { inner in rowView(inner) }
            } label: {
                HStack {
                    Label(tr(name), systemImage: "folder")
                    Spacer()
                    Text("\(cats.count)").foregroundStyle(Theme.muted)
                }
                .contextMenu {
                    LockButton(locked: cats.allSatisfy { model.lock.locked($0) }) { model.setLocked(name, vod: cats, $0) }
                    Button("Hide all \(cats.count) categories", systemImage: "eye.slash", role: .destructive) {
                        vod.setHidden(cats, hide: true)
                        model.notice = "\(name) is hidden. Settings › Hide & Lock brings its categories back."
                    }
                }
            })
        }
    }

    private func categoryRow(_ cat: VodCategory) -> some View {
        let fav = vod.isFavourite(cat)
        return NavigationLink(value: Route.category(cat.key)) {
            HStack {
                if fav { Image(systemName: "heart.fill").foregroundStyle(Theme.accent).font(.caption) }
                Text(tr(cat.label))
            }
        }
        .contextMenu {
            Button(tr(fav ? "Remove from Favourites" : "Add to Favourites"), systemImage: fav ? "heart.slash" : "heart") {
                vod.toggleFavourite(cat)
            }
            Menu("Move to folder", systemImage: "folder") {
                ForEach(VodGrouping.moveTargets, id: \.self) { to in Button(tr(to)) { move(cat, to, to) } }
                ForEach(countries, id: \.self) { c in
                    Button("Countries › \(c)") { move(cat, "\(VodGrouping.countriesFolder)/\(c)", "Countries › \(c)") }
                }
                Button("No folder") { move(cat, "", "no folder") }
                if vod.moved[cat.key] != nil { Button("Sort automatically") { move(cat, nil, "") } }
            }
            LockButton(locked: model.lock.locked(cat)) { model.setLocked(cat.label, vod: [cat], $0) }
            Button("Hide", systemImage: "eye.slash", role: .destructive) {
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
}

/// One category's posters, newest release first.
struct IOSVodCategoryView: View {
    @ObservedObject private var vod = VodStore.shared
    let categoryKey: String

    var body: some View {
        let cat = vod.category(categoryKey)
        ScrollView {
            if vod.lists[categoryKey] == nil {
                ProgressView().padding(40)
            } else if vod.lists[categoryKey]?.isEmpty == true {
                Text("Nothing here.").foregroundStyle(Theme.muted).padding(40)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 18) {
                ForEach(vod.lists[categoryKey] ?? []) { item in
                    NavigationLink(value: IOSMoviesView.Route.item(item)) {
                        VStack(alignment: .leading, spacing: 4) {
                            VodPoster(item: item, progress: vod.spot(item.key)?.fraction, corner: 8)
                            Text(tr(item.name)).font(.caption.weight(.semibold)).lineLimit(2).foregroundStyle(Theme.text)
                            if let y = item.year { Text(tr(y)).font(.caption2).foregroundStyle(Theme.muted) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .background(PageBackground())
        .navigationTitle(tr(cat?.label ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let cat { vod.load(cat) } }
    }
}

/// A film's or show's page.
struct IOSVodDetail: View {
    @ObservedObject private var vod = VodStore.shared
    let item: VodItem
    @State private var season: Int?

    private var details: VodDetails? { vod.details[item.key] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    VodPoster(item: item, corner: 10).frame(width: 130)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr(item.name)).font(.title2.bold()).foregroundStyle(Theme.text)
                        Text(tr(facts)).font(.subheadline).foregroundStyle(Theme.muted)
                        if vod.detailLoading && details == nil { ProgressView() }
                        if let e = vod.detailError, details == nil { Text(tr(e)).font(.footnote).foregroundStyle(Theme.muted) }
                    }
                }
                if item.kind == .movie { movieButtons }
                if let plot = details?.plot { Text(tr(plot)).font(.body).foregroundStyle(Theme.soft) }
                if let cast = details?.cast { Text("Cast: \(cast)").font(.footnote).foregroundStyle(Theme.muted) }
                if let d = details?.director { Text("Director: \(d)").font(.footnote).foregroundStyle(Theme.muted) }
                if item.kind == .series, let d = details { seasons(d) }
            }
            .padding(16)
        }
        .background(PageBackground())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { vod.open(item) }
    }

    private var facts: String {
        var parts: [String] = []
        if let y = details?.year ?? item.year { parts.append(y) }
        if let d = details?.durationSecs, d > 0 { parts.append(vodDuration(d)) }
        if let r = details?.rating ?? item.rating { parts.append("★ \(r)") }
        if let g = details?.genre { parts.append(g) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var movieButtons: some View {
        let spot = vod.spot(item.key)
        HStack(spacing: 12) {
            if let spot, !spot.finished, spot.position > 0 {
                Button { vod.playMovie(item) } label: {
                    Label("Resume \(vodClock(spot.position))", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { vod.playMovie(item, fromStart: true) } label: {
                    Label("From the start", systemImage: "backward.end.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else {
                Button { vod.playMovie(item) } label: {
                    Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private func seasons(_ d: VodDetails) -> some View {
        let current = vod.currentEpisode(item)
        let shown = season ?? current?.season ?? d.seasons.first?.number
        if let current {
            Button { vod.playEpisode(item, current) } label: {
                Label(tr(resumeLabel(current)), systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        if d.seasons.count > 1 {
            Picker("Season", selection: Binding(get: { shown ?? 1 }, set: { season = $0 })) {
                ForEach(d.seasons, id: \.number) { s in Text(tr(s.name)).tag(s.number) }
            }
            .pickerStyle(.menu)
        }
        if d.seasons.isEmpty { Text("No episodes listed.").foregroundStyle(Theme.muted) }
        ForEach(d.seasons.first { $0.number == shown }?.episodes ?? []) { e in
            Button { vod.playEpisode(item, e) } label: {
                HStack(alignment: .top, spacing: 12) {
                    Text(tr(e.label)).font(.subheadline.bold()).frame(width: 64, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr(e.title)).font(.subheadline.weight(.semibold)).lineLimit(2)
                        if let plot = e.plot { Text(tr(plot)).font(.caption).foregroundStyle(Theme.muted).lineLimit(2) }
                    }
                    Spacer()
                    if let s = vod.spot(e.key) {
                        Text(tr(s.finished ? "Watched" : vodClock(s.position))).font(.caption).foregroundStyle(Theme.muted)
                    } else if e.durationSecs > 0 {
                        Text(tr(vodDuration(e.durationSecs))).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .foregroundStyle(Theme.text)
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            Divider()
        }
    }

    private func resumeLabel(_ e: VodEpisode) -> String {
        if let s = vod.spot(e.key), !s.finished, s.position > 0 { return "Resume \(e.label) from \(vodClock(s.position))" }
        return "Play \(e.label)"
    }
}

/// The film player on iPhone and iPad: tap to show or hide the controls; drag along the line to move; back 10 s,
/// play/pause, forward 30 s; sound and subtitles; next episode; Done saves your place and closes. 3.62: Chromecast
/// (the film moves to the TV) and Picture in Picture (films Apple's player reads: mp4, m4v, mov).
struct IOSVodPlayerView: View {
    @ObservedObject private var player = VodPlayerController.shared
    @ObservedObject private var cast = CastManager.shared
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var dragging: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VodVideoSurface(view: player.view).ignoresSafeArea()
            if let tv = player.castingTo {
                // 3.62: the film plays on the Chromecast; these controls drive it there.
                VStack(spacing: 12) {
                    Image(systemName: "tv").font(.system(size: 54))
                    Text("Playing on \(tv)").font(.title3.weight(.semibold))
                }
                .foregroundStyle(.white.opacity(0.85))
            }
            Color.clear.contentShape(Rectangle()).onTapGesture { toggleControls() }
            if player.buffering && player.failed == nil { ProgressView().tint(.white).scaleEffect(1.4) }
            if let failed = player.failed {
                Text(tr(failed)).font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(20).background(RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.8))).padding(30)
            }
            if showControls || !player.playing || player.failed != nil { controls.transition(.opacity) }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear { poke() }
        // 3.62: connecting a Chromecast moves the film to the TV where you were; disconnecting brings it back here.
        .onChange(of: cast.deviceName) {
            if cast.deviceName != nil, player.castingTo == nil, player.play != nil { player.sendToCast() }
            else if cast.deviceName == nil, player.castingTo != nil { player.backFromCast() }
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr(player.play?.title ?? "")).font(.headline)
                    if let e = player.episode { Text("\(e.label) · \(e.title)").font(.subheadline).opacity(0.8) }
                    if !player.infoChips.isEmpty { Text(tr(player.infoChips.joined(separator: " · "))).font(.caption).opacity(0.7) }
                }
                Spacer()
                CastButton().frame(width: 28, height: 28).padding(10)
                if player.usingAV && player.pipPossible && player.castingTo == nil {
                    Button { player.startPictureInPicture() } label: {
                        Image(systemName: "pip.enter").font(.title3).padding(10)
                    }
                    .accessibilityLabel("Picture in Picture")
                }
                if player.castingTo == nil {
                Menu {
                    if player.audioTracks.count > 1 {
                        Section("Sound") {
                            ForEach(player.audioTracks) { t in
                                Button { player.setAudio(t.id) } label: {
                                    if t.id == player.audioTrack { Label(tr(t.name), systemImage: "checkmark") } else { Text(tr(t.name)) }
                                }
                            }
                        }
                    }
                    Section("Subtitles") {
                        Button { player.setSubtitle(-1) } label: {
                            if player.subtitleTrack < 0 { Label("Off", systemImage: "checkmark") } else { Text("Off") }
                        }
                        ForEach(player.subtitleTracks) { t in
                            Button { player.setSubtitle(t.id) } label: {
                                if t.id == player.subtitleTrack { Label(tr(t.name), systemImage: "checkmark") } else { Text(tr(t.name)) }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "captions.bubble").font(.title3).padding(10)
                }
                }
                Button { player.close() } label: {
                    Text("Done").font(.headline).padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(.white.opacity(0.2)))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            Spacer()
            HStack(spacing: 50) {
                Button { player.skip(-10); poke() } label: { Image(systemName: "gobackward.10").font(.system(size: 30)) }
                Button { player.togglePause(); poke() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 44))
                }
                Button { player.skip(30); poke() } label: { Image(systemName: "goforward.30").font(.system(size: 30)) }
            }
            Spacer()
            VStack(spacing: 8) {
                Slider(value: Binding(get: { dragging ?? Double(player.position) },
                                      set: { dragging = $0; poke() }),
                       in: 0...Double(max(1, player.duration))) { editing in
                    if !editing, let d = dragging { player.seek(to: Int(d)); dragging = nil }
                }
                .tint(Theme.accent)
                HStack {
                    Text(tr(vodClock(Int(dragging ?? Double(player.position))))).monospacedDigit()
                    Spacer()
                    if player.play?.next.isEmpty == false {
                        Button("Next episode") { player.nextEpisode() }.font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    Text(tr(player.duration > 0 ? vodClock(player.duration) : "--:--")).monospacedDigit()
                }
                .font(.caption)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .background(Color.black.opacity(0.45).ignoresSafeArea().allowsHitTesting(false))
    }

    private func toggleControls() {
        if showControls { withAnimation { showControls = false } } else { poke() }
    }

    private func poke() {
        withAnimation { showControls = true }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && player.playing && dragging == nil { withAnimation { showControls = false } }
        }
    }
}
