import SwiftUI

/// EPG, laid out like the Mac guide: categories down the left (grouped), the mini player and what's on at the
/// top, and the channels with what's on now and next below. Moving onto a channel previews it; clicking it
/// goes full screen, where up/down flips through the category.
struct TVLiveView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    /// The category you're on: kept in memory while you're on the EPG and saved when you leave it (2.28), so moving
    /// through the list doesn't write settings on every stop.
    @State private var selectedID = UserDefaults.standard.string(forKey: Prefs.guideCategory) ?? ""
    @Environment(\.scenePhase) private var scenePhase
    /// The selected category's channels (favourites first), worked out once when the category or the channels
    /// change, not on every press in the category list.
    @State private var guideChannels: [Channel] = []
    @AppStorage(Prefs.guideGrouped) private var grouped = true
    /// The groups you've opened in the category list (ids, outermost first); kept while you're on other tabs.
    private var path: [String] {
        get { nav.guidePath }
        nonmutating set { nav.guidePath = newValue }
    }
    /// The channel playing in the mini player: only one you clicked.
    @FocusState private var focusedCategory: String?
    /// A category waiting for you to stop on it (2.25): moving through the list only draws the one you end up on.
    @State private var pendingCategory: Task<Void, Never>?
    @State private var waitingCategory: String?
    @State private var search = ""
    /// The filter box, so clearing it leaves you on the box rather than wherever focus falls.
    @FocusState private var filterFocused: Bool
    /// 3.79: auto-submits when voice dictation drops a full phrase into the Filter box.
    @State private var voiceSubmitTask: Task<Void, Never>?
    @State private var hits: [EPGSearch.Hit] = []
    /// Result groups opened or closed by hand (otherwise they follow Hit.startsOpen).
    @State private var flipped: Set<String> = []
    @FocusState private var focusedChannel: Int?
    /// 3.76/3.87: non-@State reference box so recording focus move timestamps never triggers a SwiftUI redraw of the whole EPG.
    private final class FocusClock { var lastMove = Date.distantPast }
    @State private var clock = FocusClock()

    struct Entry: Identifiable, Hashable {
        let id: String
        let name: String
        let categories: [ChannelCategory]
    }


    /// Every provider category (or merged group of them) you can pick, at any depth.
    private var allEntries: [Entry] {
        guard grouped else {
            return model.categories
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map { Entry(id: $0.id, name: $0.name, categories: [$0]) }
        }
        func leaves(_ nodes: [CategoryGrouping.Node]) -> [Entry] {
            nodes.flatMap { $0.isGroup ? leaves($0.children) : [Entry(id: $0.id, name: $0.name, categories: $0.categories)] }
        }
        return leaves(model.categoryTree)
    }

    /// The groups you've opened, outermost first ("Country", then "Foreign").
    private var openNodes: [CategoryGrouping.Node] {
        var out: [CategoryGrouping.Node] = []
        var level = model.categoryTree
        for id in path {
            guard let node = level.first(where: { $0.id == id }) else { break }
            out.append(node)
            level = node.children
        }
        return out
    }

    /// What the left column lists right now: the top level, or the inside of the open group.
    private var levelNodes: [CategoryGrouping.Node] {
        openNodes.last?.children ?? model.categoryTree
    }

    /// "Favourites" at the top of the list: your favourite channels from every category.
    private static let favoritesID = "fav"

    private var selected: Entry? {
        if selectedID == Self.favoritesID, !model.favoriteChannels.isEmpty {
            return Entry(id: Self.favoritesID, name: "Favourites", categories: [])
        }
        if selectedID.hasPrefix("g:"), let node = CategoryGrouping.find(String(selectedID.dropFirst(2)), in: model.categoryTree) {
            return Entry(id: selectedID, name: node.name, categories: node.categories)
        }
        return allEntries.first { $0.id == selectedID } ?? allEntries.first
    }

    /// The row to land on when coming down from the tabs: the selected category if it's showing, otherwise the
    /// first row of the list.
    private var categoryTarget: String? {
        if path.isEmpty, let id = selected?.id,
           id == Self.favoritesID || favoriteEntries.contains(where: { $0.id == id }) { return id }
        guard grouped else { return selected?.id }
        if let id = selected?.id, levelNodes.contains(where: { ($0.isGroup ? "g:" + $0.id : $0.id) == id }) { return id }
        guard let first = levelNodes.first else { return nil }
        return first.isGroup ? "g:" + first.id : first.id
    }

    private func channelCount(_ categories: [ChannelCategory]) -> Int {
        categories.reduce(0) { $0 + (model.channelsByCategory[$1.id]?.count ?? 0) }
    }

    private var channels: [Channel] {
        guard let selected else { return [] }
        if selected.id == Self.favoritesID { return model.favoriteChannelList }
        return selected.categories.flatMap { model.channelsByCategory[$0.id] ?? [] }
    }

    /// Favourite categories and groups, shown first at the top of the list (a group shows all its channels).
    private var favoriteEntries: [Entry] {
        model.favoriteCategoryNodes.map { node in
            Entry(id: node.isGroup ? "g:" + node.id : node.id, name: node.name, categories: node.categories)
        }
    }

    /// What decides `guideChannels`: the category, the downloaded channels, favourites and grouping.
    private var channelsKey: String {
        "\(selectedID)|\(model.channelsVersion)|\(model.favoriteChannels.count)|\(model.favoriteChannels.last ?? 0)|\(grouped)"
    }

    private func saveSelection() { UserDefaults.standard.set(selectedID, forKey: Prefs.guideCategory) }

    /// What the mini player plays: the channel you clicked, or what's still playing from Home.
    private var playingChannel: Channel? { model.pinned?.channel }

    var body: some View {
        if model.channels.isEmpty {
            VStack(spacing: 20) {
                if model.isLoading || model.downloadingChannels { ProgressView() }
                Text(tr(model.downloadingChannels || model.guideDownloading ? "Refreshing EPG…" : (model.errorMessage ?? "No channels yet.")))
                    .font(.system(size: 29))
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Worked out once per redraw (the rows used to each look the selection up again).
            let current = selected
            HStack(alignment: .top, spacing: 50) {
                // Categories on top of the player in the bottom-left corner (what's playing is in the bar along the
                // bottom); the schedule starts at the top.
                categoryList(current?.id)
                    .focusSection()
                    // While the guide is scrubbed later, left steps back in time instead of coming here (2.91).
                    .disabled(nav.guideScrubbed)
                    .frame(width: TVLayout.sidebar)
                .padding(.bottom, model.pinned != nil && !model.backdropSession ? TVLayout.playerWidth * 9 / 16 + TVLayout.margin : TVLayout.margin)
                Group {
                    if searching {
                        channelList
                    } else {
                        // Its own view, redrawn only when what it shows changes (2.28): moving through the
                        // categories on the left no longer redraws the guide on every press.
                        TVGuideChannels(title: current?.name ?? "", channels: guideChannels,
                                        playingID: playingChannel?.id, nav: nav)
                            .equatable()
                    }
                }
                .focusSection()
            }
            .padding(.trailing, TVLayout.margin)
            // Pressing down from Home / EPG / Settings starts on the category list (unless returning from full screen to a channel, 3.88).
            .defaultFocus($focusedCategory, model.lastPlayedChannelID == nil ? categoryTarget : nil, priority: .userInitiated)
            // Back from the channels: to the category you're in on the left.
            .onChange(of: nav.sideRequest) { focusedCategory = categoryTarget }
            .onDisappear { pendingCategory?.cancel(); voiceSubmitTask?.cancel(); nav.sideFocused = false; saveSelection() }
            .onAppear { guideChannels = channels }
            .onChange(of: channelsKey) { guideChannels = channels }
            // 3.63: channels with nothing on now get their next programmes straight from the provider.
            .task(id: model.gapKey(guideChannels)) { await model.fillGuideGapsSoon(guideChannels) }
            .onChange(of: scenePhase) { if scenePhase != .active { saveSelection() } }
            .onChange(of: focusedCategory) {
                nav.sideFocused = focusedCategory != nil
                // Moving onto a category shows its channels once you stop on it (a quarter second), so passing several
                // categories doesn't draw each one's guide; moving right into the channels shows it straight away.
                // A group ("g:" ids) shows all of the group's channels, and clicking it opens it.
                pendingCategory?.cancel()
                guard let focusedCategory else {
                    if let waitingCategory {
                        if !search.isEmpty { search = "" }
                        selectedID = waitingCategory
                    }
                    waitingCategory = nil
                    return
                }
                guard focusedCategory != selectedID || !search.isEmpty else { waitingCategory = nil; return }
                waitingCategory = focusedCategory
                pendingCategory = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    waitingCategory = nil
                    if !search.isEmpty { search = "" }
                    selectedID = focusedCategory
                }
            }
            // Back from full screen: focus goes back to the channel you were watching, not up to the tabs.
            .onChange(of: model.nowPlaying == nil) {
                guard model.nowPlaying == nil, let id = model.lastPlayedChannelID else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    focusedChannel = id
                }
            }
            // The remote's keyboard hands the text over when you press Done, so search right away.
            // 3.79: if voice dictation inserts a whole phrase at once (2+ chars), dismiss the keyboard and jump to results automatically.
            .onChange(of: search) { old, new in
                runSearch()
                voiceSubmitTask?.cancel()
                guard new.trimmingCharacters(in: .whitespaces).count >= 2, new.count - old.count >= 2 else { return }
                voiceSubmitTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled, searching else { return }
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    runSearch()
                    if let first = hits.first?.channels.first?.id {
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !Task.isCancelled else { return }
                        focusedChannel = first
                    }
                }
            }
            .onChange(of: grouped) { runSearch() }
            .onAppear { runSearch() }
        }
    }

    // MARK: Categories

    private func categoryList(_ currentID: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // 3.86: Keep Filter in its own focusSection above the ScrollView so browsing/swapping categories
            // inside the ScrollView never bounces tvOS focus up to the Filter bar.
            HStack(spacing: 8) {
                TextField("Filter", text: $search)
                    .font(.system(size: 29))
                    // 3.124 (Sunny): a dark field that turns white when focused, like every other control (the system
                    // style was a bright white slab before it was even picked).
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 24)
                    .frame(height: 70)
                    .foregroundStyle(filterFocused ? Theme.bg : Theme.text)
                    .background(Capsule().fill(filterFocused ? Theme.text : Theme.card))
                    .overlay(Capsule().strokeBorder(filterFocused ? Color.clear : Theme.border, lineWidth: 2))
                    .tvFocusGlow(filterFocused, corner: 35)
                    // 3.125: tvOS also draws its own white focus platter on a text field, which showed up as a second
                    // white selector behind ours. Ours is the only one now.
                    .focusEffectDisabled()
                    // Done on the keyboard goes to the first result.
                    .onSubmit {
                        runSearch()
                        if let first = hits.first?.channels.first?.id {
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(150))
                                focusedChannel = first
                            }
                        }
                    }
                    .focused($filterFocused)
                if !search.isEmpty {
                    Button { clearFilter() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 29, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TVRowButtonStyle())
                    .frame(width: 84)
                }
            }
            .padding(.top, 20)
            .focusSection()

            ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    Button {
                        grouped.toggle()
                        path = []
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 25))
                            Text("Group Categories")
                                .font(.system(size: 25, weight: .medium))
                            Spacer()
                            Text(tr(grouped ? "On" : "Off"))
                                .font(.system(size: 23, weight: .semibold))
                                .opacity(0.75)
                        }
                    }
                    .buttonStyle(TVRowButtonStyle())
                    .id("catTop")
                    .padding(.bottom, 6)

                // Favourites first (hold the select button on a category or channel to add or remove one).
                if path.isEmpty {
                    if !model.favoriteChannels.isEmpty {
                        categoryRow(Entry(id: Self.favoritesID, name: "Favourites", categories: []), currentID: currentID,
                                    count: model.favoriteChannels.count, symbol: "heart.fill")
                    }
                    ForEach(favoriteEntries) { entry in
                        categoryRow(entry, currentID: currentID)
                    }
                    if !favoriteEntries.isEmpty || !model.favoriteChannels.isEmpty {
                        Rectangle().fill(Theme.raised).frame(height: 2).padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
                if grouped {
                    // Groups first: click one to open it, Back (or the top row) to go up a level.
                    if !path.isEmpty {
                        Button {
                            path.removeLast()
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 23, weight: .semibold))
                                Text(tr(openNodes.map(\.name).joined(separator: " › ")))
                                    .font(.system(size: 29, weight: .bold))
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                        .buttonStyle(TVRowButtonStyle())
                    }
                    // At the top, favourites are already listed above; inside a group they come first.
                    ForEach(path.isEmpty ? levelNodes.filter { !model.isFavorite(category: $0.id) }
                                         : model.favoritesFirst(levelNodes)) { node in
                        if node.isGroup {
                            Button {
                                if !search.isEmpty { search = "" }
                                path.append(node.id)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 23))
                                        .opacity(0.7)
                                    Text(tr(node.name))
                                        .font(.system(size: 29, weight: .semibold))
                                        .lineLimit(1)
                                    if model.isFavorite(category: node.id) {
                                        Image(systemName: "heart.fill").font(.system(size: 23)).foregroundStyle(Theme.accent)
                                    }
                                    Spacer(minLength: 8)
                                    Text("\(node.categories.count)")
                                        .font(.system(size: 23))
                                        .opacity(0.8)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 23, weight: .semibold))
                                        .opacity(0.8)
                                }
                            }
                            .buttonStyle(TVRowButtonStyle(selected: currentID == "g:" + node.id))
                            .focused($focusedCategory, equals: "g:" + node.id)
                            .id("g:" + node.id)
                            .contextMenu {
                                favoriteButton(category: node.id)
                                LockButton(locked: model.isLocked(category: node.id)) { model.setLocked(category: node.id, name: node.name, $0) }
                                hideButton(category: node.id, name: node.name)
                            }
                        } else {
                            categoryRow(Entry(id: node.id, name: node.name, categories: node.categories), currentID: currentID)
                        }
                    }
                } else {
                    ForEach(allEntries.filter { !model.isFavorite(category: $0.id) }) { entry in
                        categoryRow(entry, currentID: currentID)
                    }
                }
            }
            .padding(.bottom, 20)
        }
        // Use the full width: no Apple TV side insets on top of our own small margin.
        .ignoresSafeArea(.container, edges: .horizontal)
        .focusSection()
        // Back on the categories inside a group goes up a level; at the top, up to the tabs (TVShell).
        // A typed filter goes first: Back clears it, then works as before.
        .onExitCommand(perform: !search.isEmpty ? { clearFilter() } : path.isEmpty ? nil : { path.removeLast() })
        // Opening or leaving a group swaps the rows (2.46): focus the target immediately (3.86: no 60ms bounce to Filter).
        .onChange(of: nav.guidePath) { old, new in
            proxy.scrollTo("catTop", anchor: .top)
            let target: String?
            if new.count < old.count, let left = old.last {
                target = "g:" + left
            } else if let first = (new.isEmpty ? levelNodes.filter { !model.isFavorite(category: $0.id) }
                                               : model.favoritesFirst(levelNodes)).first {
                target = first.isGroup ? "g:" + first.id : first.id
            } else {
                target = nil
            }
            focusedCategory = target
            if let target {
                proxy.scrollTo(target, anchor: .center)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(30))
                    if focusedCategory == nil { focusedCategory = target }
                }
            }
        }
        }
        }
    }

    private func categoryRow(_ entry: Entry, currentID: String?, count: Int? = nil, symbol: String? = nil) -> some View {
        let key = entry.id.hasPrefix("g:") ? String(entry.id.dropFirst(2)) : entry.id
        let favorite = entry.id != Self.favoritesID && model.isFavorite(category: key)
        return Button {
            pendingCategory?.cancel()
            waitingCategory = nil
            if !search.isEmpty { search = "" }
            selectedID = entry.id
        } label: {
            HStack(spacing: 14) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 23)).foregroundStyle(Theme.accent)
                }
                Text(tr(entry.name))
                    .font(.system(size: 29, weight: .medium))
                    .lineLimit(1)
                if favorite {
                    Image(systemName: "heart.fill").font(.system(size: 23)).foregroundStyle(Theme.accent)
                }
                Spacer(minLength: 8)
                Text("\(count ?? channelCount(entry.categories))")
                    .font(.system(size: 23))
                    .opacity(0.8)
            }
        }
        .buttonStyle(TVRowButtonStyle(selected: entry.id == currentID))
        .focused($focusedCategory, equals: entry.id)
        .id(entry.id)
        .contextMenu {
            if entry.id != Self.favoritesID {
                favoriteButton(category: key)
                LockButton(locked: model.isLocked(category: key)) { model.setLocked(category: key, name: entry.name, $0) }
                hideButton(category: key, name: entry.name)
            }
        }
    }

    /// Hold the select button on a row: add it to favourites (listed first), or take it off.
    private func favoriteButton(category id: String) -> some View {
        let on = model.isFavorite(category: id)
        return Button(tr(on ? "Remove from Favourites" : "Add to Favourites"), systemImage: on ? "heart.slash" : "heart") {
            model.toggleFavorite(category: id)
        }
    }

    /// Hold the select button on a row: hide it (Settings › Hide & Lock shows it again).
    private func hideButton(category id: String, name: String) -> some View {
        Button("Hide", systemImage: "eye.slash") {
            if model.isFavorite(category: id) { model.toggleFavorite(category: id) }
            model.setCategoryHidden(id, true)
            model.notice = "\(name) is hidden. Settings › Hide & Lock brings it back."
        }
    }

    private func hideButton(channel: Channel) -> some View {
        Button("Hide", systemImage: "eye.slash") {
            if model.isFavorite(channel: channel.id) { model.toggleFavorite(channel: channel.id) }
            model.setChannelHidden(channel.id, true)
            model.notice = "\(channel.name) is hidden. Settings › Hide & Lock brings it back."
        }
    }

    private func favoriteButton(channel id: Int) -> some View {
        let on = model.isFavorite(channel: id)
        return Button(tr(on ? "Remove from Favourites" : "Add to Favourites"), systemImage: on ? "heart.slash" : "heart") {
            model.toggleFavorite(channel: id)
        }
    }

    // MARK: Channels

    private var channelList: some View {
        // Redrawn every minute so the time line and the guide's start move along.
        TimelineView(QuietSchedule(paused: model.behindFullScreen)) { context in
            let now = context.date
            let start = TVGuide.windowStart(now)
            VStack(alignment: .leading, spacing: 6) {
                // 3.93: Keep the time bar fixed at the top while search results scroll underneath.
                TVGuideHeader(title: "Results for \u{201C}\(search.trimmingCharacters(in: .whitespaces))\u{201D}",
                              start: start, now: now)
                    .padding(.top, 10)
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        searchResults(start: start, now: now)
                    }
                    .padding(.bottom, 10)
                }
                .contentMargins(.bottom, TVLayout.margin, for: .scrollContent)
            }
            // Use the full width: no Apple TV side insets on top of our own small margin.
            .ignoresSafeArea(.container, edges: .horizontal)
            // Ends level with the bottom of the corner player (2.21, like Android), not under the now-playing bar.
            .padding(.bottom, model.pinned != nil ? TVLayout.barHeight + TVLayout.margin : 0)
        }
    }

    /// A channel in the guide: see `AppModel.pick` (full screen, or the corner player while it plays).
    private func guideButton(_ channel: Channel, lineup: [Channel], start: Date, now: Date) -> some View {
        Button {
            model.pick(channel, lineup: lineup)
        } label: {
            TVGuideRow(channel: channel, playing: channel.id == playingChannel?.id, start: start, now: now)
        }
        .buttonStyle(TVGuideButtonStyle())
        .focused($focusedChannel, equals: channel.id)
        .contextMenu {
            WatchAlongsideButton(channel: channel)
            CatchupButton(channel: channel)
            favoriteButton(channel: channel.id)
            LockButton(locked: model.lock.locked(channel)) { model.setLocked(channel, $0) }
            hideButton(channel: channel)
        }
    }

    private var searching: Bool { search.trimmingCharacters(in: .whitespaces).count >= 2 }

    private func clearFilter() {
        search = ""
        filterFocused = true
    }

    private func runSearch() {
        hits = searching ? EPGSearch.run(search, model: model, grouped: grouped) : []
        flipped = []
    }

    private func isOpen(_ hit: EPGSearch.Hit) -> Bool {
        hit.startsOpen(totalHits: hits.count) != flipped.contains(hit.id)
    }

    /// Search results: a header per category (click to fold it), then its matching channels.
    @ViewBuilder
    private func searchResults(start: Date, now: Date) -> some View {
        if hits.isEmpty {
            Text("Nothing matches \"\(search)\".")
                .font(.system(size: 29))
                .foregroundStyle(Theme.muted)
                .padding(22)
        }
        ForEach(hits) { hit in
            Button {
                if flipped.contains(hit.id) { flipped.remove(hit.id) } else { flipped.insert(hit.id) }
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: isOpen(hit) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 23, weight: .bold))
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr(hit.category.name)).font(.system(size: 29, weight: .bold)).lineLimit(1)
                        if !hit.path.isEmpty {
                            Text(tr(hit.path)).font(.system(size: 23)).opacity(0.8).lineLimit(1)
                        }
                    }
                    Spacer()
                    Text("\(hit.channels.count)").font(.system(size: 23)).opacity(0.8)
                }
            }
            .buttonStyle(TVRowButtonStyle())
            if isOpen(hit) {
                ForEach(hit.channels) { channel in
                    guideButton(channel, lineup: hit.channels, start: start, now: now)
                }
            }
        }
    }
}

/// The guide for the selected category (2.28): its own view, compared by what it shows, so moving through the
/// category list on the left doesn't redraw it. The first click on a channel previews it in the corner, a second
/// goes full screen.
struct TVGuideChannels: View, Equatable {
    @Environment(AppModel.self) var model
    let title: String
    let channels: [Channel]
    let playingID: Int?
    /// Held, not watched: the guide mustn't redraw on every focus move elsewhere. Only told when scrubbing turns on/off.
    let nav: TVNav
    @FocusState private var focusedChannel: Int?
    /// 3.76/3.87: non-@State reference box so recording focus move timestamps never triggers a SwiftUI redraw of the whole EPG.
    private final class FocusClock { var lastMove = Date.distantPast }
    @State private var clock = FocusClock()
    /// 2.91: how far the timeline is scrubbed past now, in half hours (right +1, left -1, Back = 0).
    @State private var shift = 0
    /// 2.88: favouriting (or hiding) a channel moves it to the top of the list (or out of it), and focus used to go
    /// with it. The selector stays where it was instead: on that channel if it's still there, otherwise on the next
    /// one (the previous one at the end), at the same height on screen.
    private struct Held { let id: Int; let before: [Int]; let at: Date }
    @State private var held: Held?
    /// 3.75: measured once on the ScrollView instead of a GeometryReader in every EPG row.
    @State private var timelineWidth: CGFloat = 1000

    private func hold(_ id: Int) {
        held = Held(id: id, before: channels.map(\.id), at: .now)
    }

    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.playingID == b.playingID && a.channels.map(\.id) == b.channels.map(\.id)
    }

    /// Moves the timeline (no animation, so each press shows at once). Tells the shell only when it turns on or off.
    private func setShift(_ value: Int) {
        if shift != value { shift = value }
        let on = value > 0
        if nav.guideScrubbed != on { nav.guideScrubbed = on }
    }

    /// The furthest it goes: the window's end stays within the last programme of the channels shown (half hours).
    /// A few hundred dictionary lookups, only when right is pressed.
    private func maxShift(_ now: Date) -> Int {
        let last = channels.compactMap { model.guide[$0.epgID]?.last?.end }.max() ?? now
        let end = TVGuide.windowStart(last)
        let halves = Int(end.timeIntervalSince(TVGuide.windowStart(now)) / 1800) - Int(TVGuide.span / 1800)
        return max(halves, 0)
    }

    var body: some View {
        // Redrawn every minute so the time line and the guide's start move along.
        TimelineView(QuietSchedule(paused: model.behindFullScreen)) { context in
            let now = context.date
            let start = TVGuide.windowStart(now).addingTimeInterval(Double(shift) * 1800)
            ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 6) {
                // 3.93: Keep the time bar fixed at the top while channels scroll underneath.
                TVGuideHeader(title: title, start: start, now: now, scrubbed: shift > 0)
                    .padding(.top, 10)
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(channels) { channel in
                            channelRow(channel, start: start, now: now)
                        }
                    }
                    .padding(.bottom, 10)
                }
                .contentMargins(.bottom, TVLayout.margin, for: .scrollContent)
                .onGeometryChange(for: CGFloat.self) { max(0, $0.size.width - TVGuide.channelWidth - TVGuide.gap) } action: { timelineWidth = $0 }
            }
            // Use the full width: no Apple TV side insets on top of our own small margin.
            .ignoresSafeArea(.container, edges: .horizontal)
            // Ends level with the bottom of the corner player (2.21, like Android), not under the now-playing bar.
            .padding(.bottom, model.pinned != nil ? TVLayout.barHeight + TVLayout.margin : 0)
            // 2.88: after favouriting or hiding a channel, stay on it or its neighbour.
            .onChange(of: channels.map(\.id)) { _, ids in
                guard let k = held, ids != k.before else { return }
                held = nil
                guard Date.now.timeIntervalSince(k.at) < 3,
                      let target = AppModel.stayOn(k.id, before: k.before, after: ids) else { return }
                let anchor: UnitPoint = .center
                proxy.scrollTo(target, anchor: anchor)
                focusedChannel = target
                // The menu closing hands focus back to the row you held, now somewhere else: take it back.
                Task { @MainActor in
                    for _ in 0..<4 {
                        try? await Task.sleep(for: .milliseconds(120))
                        if focusedChannel != target {
                            proxy.scrollTo(target, anchor: anchor)
                            focusedChannel = target
                        }
                    }
                }
            }
            // 2.66: up on the first channel goes to the last, down on the last to the first.
            .onMoveCommand { direction in
                // 2.91: right scrubs the timeline later, left back towards now (nothing is focusable to the right,
                // and while scrubbed nothing to the left, so these arrive here). Held, the remote repeats them.
                if direction == .right, focusedChannel != nil {
                    let limit = maxShift(Date())
                    if shift < limit { setShift(shift + 1) }
                    return
                }
                if direction == .left, shift > 0 {
                    setShift(shift - 1)
                    return
                }
                // 3.76: ignore wrap-around if tvOS just moved focus onto first/last from this very press.
                guard Date().timeIntervalSince(clock.lastMove) >= 0.15 else { return }
                guard channels.count > 1, let first = channels.first?.id, let last = channels.last?.id else { return }
                let target: Int?
                switch direction {
                case .up where focusedChannel == first: target = last
                case .down where focusedChannel == last: target = first
                default: target = nil
                }
                guard let target else { return }
                proxy.scrollTo(target, anchor: direction == .up ? .bottom : .top)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    focusedChannel = target
                }
            }
            // Back from full screen: focus goes back to the channel you were watching immediately (3.88: no 250ms jump from category).
            .onChange(of: model.nowPlaying == nil) {
                guard model.nowPlaying == nil, let id = model.lastPlayedChannelID, channels.contains(where: { $0.id == id }) else { return }
                proxy.scrollTo(id, anchor: .center)
                focusedChannel = id
                Task { @MainActor in
                    for _ in 0..<3 {
                        try? await Task.sleep(for: .milliseconds(80))
                        if focusedChannel != id { proxy.scrollTo(id, anchor: .center); focusedChannel = id }
                    }
                }
            }
            }
        }
        // Back on a scrubbed guide: back to now, on the same channel.
        .onChange(of: focusedChannel) { clock.lastMove = Date() }
        .onReceive(NotificationCenter.default.publisher(for: .tvGuideNow)) { _ in setShift(0) }
        // Another category starts at now; leaving the EPG lets the rail and the categories take focus again.
        .onChange(of: title) { setShift(0) }
        .onDisappear { setShift(0) }
    }

    private func channelRow(_ channel: Channel, start: Date, now: Date) -> some View {
        Button {
            model.pick(channel, lineup: channels)
        } label: {
            TVGuideRow(channel: channel, playing: channel.id == playingID, start: start, now: now,
                       timelineWidth: timelineWidth,
                       guideCount: model.guide[channel.epgID]?.count ?? 0,
                       favorite: model.isFavorite(channel: channel.id))
                .equatable()
        }
        .buttonStyle(TVGuideButtonStyle())
        .focused($focusedChannel, equals: channel.id)
        .id(channel.id)
        .contextMenu {
            WatchAlongsideButton(channel: channel)
            CatchupButton(channel: channel)
            let on = model.isFavorite(channel: channel.id)
            Button(tr(on ? "Remove from Favourites" : "Add to Favourites"), systemImage: on ? "heart.slash" : "heart") {
                hold(channel.id)
                model.toggleFavorite(channel: channel.id)
            }
            LockButton(locked: model.lock.locked(channel)) { model.setLocked(channel, $0) }
            Button("Hide", systemImage: "eye.slash") {
                hold(channel.id)
                if model.isFavorite(channel: channel.id) { model.toggleFavorite(channel: channel.id) }
                model.setChannelHidden(channel.id, true)
                model.notice = "\(channel.name) is hidden. Settings › Hide & Lock brings it back."
            }
        }
    }
}

/// A channel row in the EPG: logo and name, what's on now (with progress), and what's next.
struct TVChannelRow: View {
    @Environment(AppModel.self) var model
    @Environment(\.isFocused) private var focused
    let channel: Channel
    var playing = false
    /// The stream's quality (4K, 1080p…), on the game screen.
    var badge: String? = nil
    /// A set width for the name keeps it on one line (the game screen); otherwise it can wrap onto two.
    var nameWidth: CGFloat? = nil
    /// The EPG shows what's next; the game screen and channel sports show the stream's tags there instead.
    var showNext = true

    var body: some View {
        let now = model.currentProgramme(channel)
        let next = showNext ? now.flatMap { n in model.guide[channel.epgID]?.first { $0.start >= n.end } } : nil
        let quality = (badge?.isEmpty == false ? badge : nil) ?? model.measuredQuality[channel.id]
        let fps = model.measuredFrameRate[channel.id] ?? 0
        let sound = model.measuredAudio[channel.id]
        let range = model.measuredHDR[channel.id]
        // Fixed columns on every screen (channel, now, next), one line each; on the row you're on, text that doesn't
        // fit scrolls inside its column.
        HStack(spacing: 0) {
            // 3.69: on the game screen, if a channel has no guide info, let its name take the full width.
            let expandName = !showNext && now == nil
            HStack(spacing: 16) {
                TVChannelIcon(url: channel.icon, size: 48)
                if showNext {
                    TVScrollingText(text: channel.name, font: .system(size: 25, weight: .semibold), active: focused)
                        .foregroundStyle(playing && !focused ? Theme.accent : (focused ? Theme.bg : Theme.text))
                    ReliabilityDot(channelID: channel.id, size: 12, bare: true)
                } else {
                    // Game screen and channel sports (2.21): long names wrap onto a second line.
                    Text(channel.name)
                        .font(.system(size: 25, weight: .semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(playing && !focused ? Theme.accent : (focused ? Theme.bg : Theme.text))
                }
                if playing {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 23))
                        .foregroundStyle(focused ? Theme.bg : Theme.accent)
                }
                if model.isFavorite(channel: channel.id) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 23))
                        .foregroundStyle(Theme.accent)
                }
            }
            .frame(maxWidth: expandName ? .infinity : Self.channelWidth, alignment: .leading)
            .frame(width: expandName ? nil : Self.channelWidth, alignment: .leading)
            .clipped()

            if !expandName {
                VStack(alignment: .leading, spacing: 6) {
                    if showNext {
                        TVScrollingText(text: now?.title ?? "–", font: .system(size: 25, weight: .medium), active: focused)
                    } else {
                        Text(tr(now?.title ?? "–"))
                            .font(.system(size: 25, weight: .medium))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let now {
                        // Its own clock: the row no longer redraws with every score update.
                        TimelineView(.periodic(from: .now, by: 60)) { _ in ProgressView(value: progress(now)) }
                    }
                }
                .padding(.horizontal, 24)
                // Up to its full width, narrower where the screen has less room (the game screen), so a row never runs
                // off the screen.
                .frame(minWidth: 0, maxWidth: Self.nowWidth, alignment: .leading)
            }

            if showNext {
                TVScrollingText(text: next.map { "\($0.start.formatted(date: .omitted, time: .shortened))  \($0.title)" } ?? "",
                                font: .system(size: 23), active: focused)
                    .opacity(0.65)
                    .padding(.trailing, 24)
                    .frame(width: Self.nextWidth, alignment: .leading)
            }
            // What it really played at, once it has (resolution, frame rate, sound): on the game screen and
            // channel sports only (the EPG leaves it to the now-playing bar).
            HStack(spacing: 8) {
                if !showNext, let quality, !quality.isEmpty {
                    TVBadge(text: quality, fill: quality == "4K" ? Theme.accent : Theme.raised,
                            color: quality == "4K" ? Theme.onAccent : Theme.soft)
                }
                if !showNext, let range { TVBadge(text: range) }
                if !showNext, fps > 0 { TVBadge(text: PlaybackController.fpsLabel(fps)) }
                if !showNext, let sound { TVBadge(text: sound) }
                if !showNext { ReliabilityDot(channelID: channel.id, size: 14, padding: 9) }
            }
            .fixedSize()
            // Game screen (2.47): the tags in a fixed slot, so what's on and its progress bar are as wide on every
            // stream whatever tags it has, and the rows line up.
            .frame(width: showNext ? nil : 330, alignment: .trailing)
            Spacer(minLength: 0)
        }
    }

    /// The same column widths on every screen: channel (with its logo), what's on now, what's next.
    static let channelWidth: CGFloat = 420
    static let nowWidth: CGFloat = 580
    static let nextWidth: CGFloat = 420

    private func progress(_ p: Programme) -> Double {
        let total = p.end.timeIntervalSince(p.start)
        guard total > 0 else { return 0 }
        return min(max(Date().timeIntervalSince(p.start) / total, 0), 1)
    }
}

// MARK: Timeline guide

/// The EPG's timeline: a channel column on the left, then two and a half hours of programmes laid out by time,
/// coloured by sport, with a line at the current time. The row you're on opens up to two lines.
enum TVGuide {
    /// Half as wide again since 2.21 (was 220), with a bigger logo and name, like Android.
    static let channelWidth: CGFloat = 330
    /// 3.103: room at the end of a game-screen row for the resolution / fps / sound chips.
    static let chipsWidth: CGFloat = 200
    static let span: TimeInterval = 150 * 60
    static let rowHeight: CGFloat = 92
    static let gap: CGFloat = 8
    /// 3.174: the game screen's grid: its header, categories and feed rows are all this tall (a TVRowButtonStyle row).
    static let gridHeight: CGFloat = 72

    /// The guide starts at the last half hour, so up to 30 minutes of what's on is behind the line.
    static func windowStart(_ now: Date) -> Date {
        let t = now.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / 1800).rounded(.down) * 1800)
    }

    static func fill(_ sport: Sport) -> Color { GuideColour.fill(sport) }
    @MainActor static func fill(title: String, channel: Channel, games: [Game]) -> Color {
        GuideColour.fill(title: title, channel: channel, games: games)
    }
    @MainActor static func sport(title: String, channel: Channel, games: [Game]) -> Sport? {
        GuideColour.sport(title: title, channel: channel, games: games)
    }

    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened).replacingOccurrences(of: "\u{202F}", with: " ") }

    static func left(_ seconds: TimeInterval) -> String {
        let m = max(Int(seconds / 60), 0)
        return m >= 60 ? "\(m / 60)h \(m % 60)m left" : "\(m)m left"
    }

    /// How long until a later programme starts: "in 2h 10m" (2.91, scrubbed guide).
    static func until(_ seconds: TimeInterval) -> String {
        let m = max(Int(seconds / 60), 0)
        return m >= 60 ? "in \(m / 60)h \(m % 60)m" : "in \(m)m"
    }
}

/// Times along the top of the guide, with the current time in a pill over the line.
struct TVGuideHeader: View {
    let title: String
    let start: Date
    let now: Date
    /// Scrubbed later than now (2.91): a "◀ Now" hint (Back), and the day before the first time when it's not today.
    var scrubbed = false
    /// 3.97: the game screen's mini guide shades the time bar from tip-off on.
    var tipOff: Date? = nil
    /// 3.103: keeps the time bar clear of the chips column at the end of the game screen's rows.
    var trailing: CGFloat = 0
    /// 3.109: room for the game rows' quality bar, left of the channel.
    var leading: CGFloat = 0
    /// 3.119: Stats for nerds on the game screen: the column names over the rows' columns (in the trailing space).
    var columns: FeedColumns.Spec? = nil
    /// 3.174: the game screen's header: category-sized type in a row as tall as a category.
    var large = false

    private var textSize: CGFloat { large ? 29 : 23 }

    var body: some View {
        HStack(spacing: TVGuide.gap) {
            if leading > 0 { Color.clear.frame(width: leading) }
            HStack(spacing: 8) {
                Text(tr(title))
                    .lineLimit(1)
                if scrubbed {
                    Spacer(minLength: 0)
                    Text("◀ Now").fixedSize()
                }
            }
            .font(.system(size: textSize, weight: .bold))
            .foregroundStyle(Theme.muted)
            .frame(width: TVGuide.channelWidth, alignment: .leading)
            GeometryReader { geo in
                let perSecond = geo.size.width / TVGuide.span
                let otherDay = !Calendar.current.isDate(start, inSameDayAs: now)
                ZStack(alignment: .topLeading) {
                    if let tipOff, tipOff < start.addingTimeInterval(TVGuide.span) {
                        let from = max(tipOff, start)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Theme.matchBG)
                            .frame(width: start.addingTimeInterval(TVGuide.span).timeIntervalSince(from) * perSecond, height: large ? 40 : 30)
                            .offset(x: from.timeIntervalSince(start) * perSecond, y: -2)
                    }
                    // 3.124 (Sunny): a half-hour label the "now" pill would touch is left out, so they never overlap.
                    let nowX = now.timeIntervalSince(start) * perSecond
                    let showNow = now >= start && now <= start.addingTimeInterval(TVGuide.span)
                    ForEach(0..<5, id: \.self) { i in
                        let t = start.addingTimeInterval(Double(i) * 1800)
                        let x = CGFloat(i) * 1800 * perSecond
                        // On a narrow guide (the game screen with Stats for nerds) only every other half hour.
                        let every = 1800 * perSecond < (large ? 126 : 100) ? 2 : 1
                        let covered = (showNow && x < nowX + (large ? 62 : 50) + 14 && x + (large ? 112 : 88) > nowX - (large ? 36 : 28) - 14) || i % every != 0
                        Text(tr(i == 0 && otherDay ? "\(t.formatted(.dateTime.weekday(.abbreviated))) \(TVGuide.time(t))" : TVGuide.time(t)))
                            .font(.system(size: large ? 27 : 23, weight: i == 0 && otherDay ? .bold : .medium))
                            .foregroundStyle(Theme.muted)
                            .fixedSize()
                            .offset(x: x)
                            .opacity(covered ? 0 : 1)
                    }
                    if now >= start && now <= start.addingTimeInterval(TVGuide.span) {
                        Text(tr(now.formatted(date: .omitted, time: .shortened).replacingOccurrences(of: " AM", with: "")
                            .replacingOccurrences(of: " PM", with: "")))
                            .font(.system(size: large ? 27 : 23, weight: .bold))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.accent))
                            .fixedSize()
                            .offset(x: now.timeIntervalSince(start) * perSecond - (large ? 36 : 28), y: -2)
                    }
                }
            }
            .offset(y: large ? 3 : 0)
            .padding(.trailing, trailing)
        }
        .overlay(alignment: .trailing) {
            if let columns { FeedColumnsHeader(spec: columns) }
        }
        // The large header's labels sit in the middle of its row (they are laid out from the top of a 40-point band).
        .frame(height: large ? 40 : 30)
        .frame(height: large ? TVGuide.gridHeight : 30)
        .padding(.bottom, large ? 0 : 4)
    }
}

/// One channel in the timeline guide. The row you're on opens up: two lines per programme, time left on what's
/// on now, and the stream's tags under the channel's name.
struct TVGuideRow: View, Equatable {
    @Environment(AppModel.self) var model
    @Environment(\.isFocused) private var focused
    @Environment(\.backdropActive) private var backdrop   // 3.96: redraw when the transparent player turns on/off
    @ObservedObject private var stats = StreamStats.shared
    let channel: Channel
    var playing = false
    let start: Date
    let now: Date
    /// 3.75: measured once by the parent ScrollView to avoid a GeometryReader in every row.
    var timelineWidth: CGFloat = 1000
    /// 3.77: included in Equatable so swiping through channels skips re-evaluating unfocused rows.
    var guideCount: Int = 0
    var favorite: Bool = false
    /// 3.97 (game screen mini guide): the stream's quality, shown with its other measured tags under its name.
    var tags: String? = nil
    /// 3.97: which programmes are this game; the rest are dulled and marked "not this game".
    var gameKey: Matcher.GameKey? = nil
    /// 3.119: Stats for nerds on: plain RES / MBPS / FPS / HDR / AUDIO columns instead of the chips.
    var columns = false
    /// 3.119: the resolution the stream's name says (the columns grey it until the stream has played).
    var nameQuality = ""
    /// 3.174: the game screen's rows are one grid row (as tall as a category): one title line, no "Next".
    var height: CGFloat = TVGuide.rowHeight

    private var compact: Bool { height < TVGuide.rowHeight }

    static func == (a: Self, b: Self) -> Bool {
        a.channel.id == b.channel.id && a.playing == b.playing && a.start == b.start && a.now == b.now
            && a.timelineWidth == b.timelineWidth && a.guideCount == b.guideCount && a.favorite == b.favorite
            && a.tags == b.tags && a.gameKey?.game.id == b.gameKey?.game.id
            && a.columns == b.columns && a.nameQuality == b.nameQuality && a.height == b.height
    }

    var body: some View {
        let _ = backdrop
        let end = start.addingTimeInterval(TVGuide.span)
        let programmes = Array((model.guide[channel.epgID] ?? []).overlapping(start, end))
        // 3.89: channels packed with tiny short clips (e.g. 24/7 music videos, 3–15 min each) collapse into one clean
        // full-width Now/Next card instead of dozens of unreadable 15-pixel slivers.
        let dense = programmes.count >= 8 &&
            (programmes.reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) } / Double(programmes.count)) < 1200
        let perSecond = timelineWidth / TVGuide.span
        HStack(spacing: TVGuide.gap) {
            // 3.109: the quality bar sits in the gutter just left of the channel (kept without a rating so rows line up).
            if tags != nil {
                RoundedRectangle(cornerRadius: 3).fill(qualityBar ?? Color.clear).frame(width: Self.barWidth)
            }
            tile
            ZStack(alignment: .topLeading) {
                if programmes.isEmpty {
                    Text("No guide information")
                        .font(.system(size: 23))
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 16)
                        .frame(width: timelineWidth, height: height, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                } else if dense {
                    denseCell(programmes: programmes, height: height)
                } else {
                    // The current time, when it's in view (not once scrubbed later, 2.91). 3.124 (Sunny): drawn behind
                    // the programmes, so it shows in the gaps but never cuts through a title; the live programme shows
                    // how far it has got with a bar along its bottom instead.
                    if now >= start && now <= end {
                        Rectangle()
                            .fill(Theme.accent)
                            .frame(width: 3, height: height)
                            .offset(x: now.timeIntervalSince(start) * perSecond - 1)
                    }
                    ForEach(programmes, id: \.self) { p in
                        cell(p, perSecond: perSecond, height: height)
                    }
                }
            }
            .frame(width: timelineWidth, height: height, alignment: .topLeading)
            .clipped()
            // 3.103: on the game screen the stream's tags sit at the end of the row, not on the channel name.
            if columns {
                FeedColumnsRow(channelID: channel.id, nameQuality: nameQuality,
                               live: playing ? PlaybackController.shared.live : nil, spec: FeedColumns.tv)
            } else if let tags {
                streamTags(tags).frame(width: TVGuide.chipsWidth, alignment: .leading)
            }
        }
        // The row you're on stays the same height (no growing as you move).
        .frame(height: height)
    }

    private var tile: some View {
        // 3.124 (Sunny): the name without the provider's "CA |" prefix or trailing "HD"; those become small tags.
        let shown = ChannelName.split(channel.name)
        return HStack(spacing: 12) {
            TVChannelIcon(url: channel.icon, size: 56)
            VStack(alignment: .leading, spacing: compact ? 3 : 6) {
                HStack(spacing: 8) {
                    Text(tr(shown.name))
                        .font(.system(size: 25, weight: .semibold))
                        .lineLimit(compact ? (shown.tags.isEmpty ? 2 : 1) : (shown.tags.isEmpty ? 3 : 2))
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(playing && !focused ? Theme.accent : (focused ? Theme.bg : Theme.text))
                    // 3.103: on the game screen the quality shows as the outline round the channel, not a dot.
                    if tags == nil { ReliabilityDot(channelID: channel.id, size: 12, bare: true) }
                    if favorite {
                        Image(systemName: "heart.fill").font(.system(size: 23)).foregroundStyle(Theme.accent)
                    }
                }
                if !shown.tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(shown.tags, id: \.self) { t in
                            Text(tr(t))
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(focused ? Theme.text : Theme.soft)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 6).fill(focused ? Theme.bg : Theme.raised))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(width: TVGuide.channelWidth, alignment: .leading)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(focused ? Theme.text : Theme.card))

        // What's playing: an orange outline on its channel and the show on now (2.21, like Android; no speaker icon).
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(playing ? Theme.accent : Color.clear, lineWidth: 3))
    }

    /// 3.109: the game screen's feed quality (green / amber / red, like the old dots) as a bar outside the channel, left of it.
    static let barWidth: CGFloat = 6
    private var qualityBar: Color? {
        guard tags != nil, let rating = stats.ratings[channel.id] else { return nil }
        return ReliabilityDot.colour(rating)
    }

    private func streamTags(_ badge: String) -> some View {
        let quality = badge.isEmpty ? model.measuredQuality[channel.id] : badge
        let fps = model.measuredFrameRate[channel.id] ?? 0
        let plain = focused ? Theme.soft : Theme.raised
        let plainText = focused ? Theme.bg : Theme.soft
        // 3.107: stacked 2 x 2 (quality, HDR, fps, sound) so up to four fit at the end of the row.
        var chips: [(String, Bool)] = []
        if let quality, !quality.isEmpty { chips.append((quality, quality == "4K")) }
        if let range = model.measuredHDR[channel.id] { chips.append((range, false)) }
        if fps > 0 { chips.append((PlaybackController.fpsLabel(fps), false)) }
        if let sound = model.measuredAudio[channel.id] { chips.append((sound, false)) }
        return VStack(alignment: .leading, spacing: compact ? 1 : 6) {
            ForEach(Array(stride(from: 0, to: chips.count, by: 2)), id: \.self) { i in
                HStack(spacing: 6) {
                    ForEach(Array(chips[i..<min(i + 2, chips.count)].enumerated()), id: \.offset) { _, c in
                        TVBadge(text: c.0, fill: c.1 ? Theme.accent : plain, color: c.1 ? Theme.onAccent : plainText)
                    }
                }
            }
        }
        .fixedSize()
    }

    /// 3.89: One full-width readable card for short-clip channels (e.g. 24/7 music videos) showing Now + Next.
    @ViewBuilder
    private func denseCell(programmes: [Programme], height: CGFloat) -> some View {
        let at = max(now, start)
        let idx = programmes.firstIndex { $0.start <= at && $0.end > at } ?? 0
        let p = programmes[idx]
        let upNext = idx + 1 < programmes.count ? programmes[idx + 1] : nil
        let isNow = p.start <= now && p.end > now
        let lit = false  // 3.125: only the channel turns white; this card gets the ring
        let ring = focused
        let colourHex = GuideColour.fillHex(title: p.title, channel: channel, games: model.games)
        let timing = GuideColour.Timing(p, now: now)
        let sub = lit ? Color(hex: 0x4A4F5C) : timing.detail
        let frac = isNow ? min(max(now.timeIntervalSince(p.start) / max(p.end.timeIntervalSince(p.start), 1), 0), 1) : 0
        ZStack(alignment: .leading) {
            if lit { RoundedRectangle(cornerRadius: 12).fill(Theme.text) } else { GuideColour.shadedHex(colourHex, timing) }
            if isNow { Rectangle().fill(Color.black.opacity(lit ? 0.07 : 0.22)).frame(width: timelineWidth * frac) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 12) {
                    Text("\(TVGuide.time(p.start)) – \(TVGuide.time(p.end))")
                    if isNow { Text(tr(TVGuide.left(p.end.timeIntervalSince(now)))) }
                }
                .font(.system(size: 23))
                .foregroundStyle(sub)
                .lineLimit(1)
                Text(p.title)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(lit ? Theme.bg : timing.title)
                    .lineLimit(1)
                if let upNext, !compact {
                    Text("Next: \(upNext.title)")
                        .font(.system(size: 23))
                        .foregroundStyle(sub)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(width: timelineWidth, height: height, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ring || (playing && isNow) ? Theme.accent : timing.edge,
                                                                 lineWidth: ring ? 4 : (playing && isNow) ? 3 : 1.5))
    }

    @ViewBuilder
    private func cell(_ p: Programme, perSecond: CGFloat, height: CGFloat) -> some View {
        let s = max(p.start, start)
        let e = min(p.end, start.addingTimeInterval(TVGuide.span))
        let width = max(e.timeIntervalSince(s) * perSecond - TVGuide.gap / 2, 0)
        let onNow = p.start <= now && p.end > now
        // 3.97: on the game screen, shows that aren't this game never pop out as live.
        let other = gameKey.map { !Matcher.isGame(p.title, $0) } ?? false
        let isNow = onNow && !other
        // The row you're on lights what's on at the left edge of the window (now, or later once scrubbed, 2.91).
        let at = max(now, start)
        let isAt = p.start <= at && p.end > at
        // 3.124 (Sunny): on the game screen only the channel turns white on the row you're on; its show keeps its
        // colour with an orange ring, so two things don't look focused at once.
        let ringed = focused && isAt
        // 3.125 (Sunny): same on Live TV: only the channel turns white, the show gets the ring.
        let lit = false
        let colourHex = GuideColour.fillHex(title: p.title, channel: channel, games: model.games)
        let timing: GuideColour.Timing = other && onNow ? .upcoming : GuideColour.Timing(p, now: now)
        let sub = lit ? Color(hex: 0x4A4F5C) : timing.detail
        let elapsed = min(max(now.timeIntervalSince(s) * perSecond, 0), width)
        ZStack(alignment: .leading) {
            if lit { RoundedRectangle(cornerRadius: 12).fill(Theme.text) } else { GuideColour.shadedHex(colourHex, timing) }
            // 3.151 (Sunny): just a thin line where "now" is, no shading or bar.
            if isNow {
                Rectangle().fill(Theme.accent).frame(width: 3).frame(maxHeight: .infinity).offset(x: max(elapsed - 1.5, 0))
            }
            // Times on top, then the title over up to two lines (three on the row you're on).
            VStack(alignment: .leading, spacing: 3) {
                // 3.174: a grid row gives both lines to the title; its times show on the row you're on.
                if !compact || ringed {
                    HStack(spacing: 12) {
                        Text(tr(ringed ? "\(TVGuide.time(p.start)) – \(TVGuide.time(p.end))" : other ? "\(TVGuide.time(p.start)) · not this game" : TVGuide.time(p.start)))
                        if ringed {
                            Text(tr(onNow ? TVGuide.left(p.end.timeIntervalSince(now)) : p.end <= now ? "ended" : TVGuide.until(p.start.timeIntervalSince(now))))
                        }
                    }
                    .font(.system(size: 23))
                    .foregroundStyle(sub)
                    .lineLimit(1)
                }
                Text(p.title)
                    .font(.system(size: 23, weight: focused || isNow ? .bold : .medium))
                    .foregroundStyle(lit ? Theme.bg : timing.title)
                    .lineLimit(compact && ringed ? 1 : 2)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(width: width, height: height, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ringed || (playing && isNow) ? Theme.accent : timing.edge,
                                                                 lineWidth: ringed ? 4 : (playing && isNow) ? 3 : 1.5))
        .offset(x: s.timeIntervalSince(start) * perSecond)
    }
}

/// The timeline guide's rows: no fill or zoom of their own (the row draws its own focus).
struct TVGuideButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
