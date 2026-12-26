import SwiftUI

struct DiscoverView: View {
    @Environment(Player.self) private var player
    @Environment(\.margin) private var margin
    @State private var picked = 0
    @State private var shelfID = 0   // the shelf on screen: it changes once its covers are ready
    @State private var focused: Int?
    @State private var palette = Palette.idle
    @State private var slow = false
    @State private var spread = 0.0   // the first covers open from a pile
    @State private var way = 0.0   // on which side the next shelf is
    @State private var names = NamesOpen.none
    @Environment(\.coverFlying) private var flying
    @Environment(\.docked) private var docked
    private static let foot: CGFloat = 138   // the space for the player

    private var shelf: CatalogSection? { player.shelves.first { $0.id == shelfID } ?? player.shelves.first }

    var body: some View {
        ZStack {
            Backdrop(palette: palette)
            if player.needsConsent || slow { trouble } else { content }
        }
        .onChange(of: player.opened) { if !player.opened { (picked, shelfID, focused, slow) = (0, 0, nil, false) } }
        .task(id: "\(player.shelves.isEmpty) \(slow)") {
            guard let s = player.shelves.first, !player.opened else { return }
            await covers(of: s, within: .seconds(2))
            withAnimation(.smooth(duration: 0.6)) { player.opened = true }
        }
        .task(id: "\(player.answered) \(slow)") {
            guard !player.answered else { return slow = false }
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { withAnimation { slow = true; player.opened = true } }   // the page with Try Again shows up
        }
        .task(id: player.fresh) {   // the new shelves come when their covers are ready, but not under your hand
            guard let s = player.fresh?.first, !held else { return }
            await covers(of: s, within: .seconds(1))
            if !Task.isCancelled, !held { renew() }
        }
        .onChange(of: player.place) { if player.place != .discover { renew() } }
        .task(id: player.opened) {   // after the covers have opened, and with enough names to fill the row
            names = .none
            guard player.opened else { return }
            let end = ContinuousClock.now + .seconds(0.9)
            try? await Task.sleep(for: .seconds(0.4))
            while player.moreShelves, player.shelves.count < 8, ContinuousClock.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
            if Task.isCancelled { return }
            names = .one
            try? await Task.sleep(for: .seconds(0.3))
            if !Task.isCancelled { names = .all }
        }
        .task(id: picked) {
            guard picked != shelfID, let s = player.shelves.first(where: { $0.id == picked }) else { return }
            way = picked > shelfID ? 1 : -1   // before the change, or the old covers would not know where to go
            try? await Task.sleep(for: .milliseconds(16))
            await covers(of: s, within: .seconds(1))
            if !Task.isCancelled { withAnimation(.smooth) { shelfID = picked; focused = nil; spread = 0.7 } }
        }
    }

    /// The shelf you use would change in front of you.
    private var held: Bool { player.place == .discover && (focused != nil || picked != 0) && covers(in: player.fresh) != covers(in: player.shelves) }
    private func covers(in shelves: [CatalogSection]?) -> [String]? { shelves?.first { $0.id == shelfID }?.items.map(\.art) }
    private func renew() {
        guard player.fresh != nil else { return }
        let before = covers(in: player.shelves)
        withAnimation(.smooth) {
            player.renew()
            if covers(in: player.shelves) != before { (picked, shelfID, focused, spread, way) = (0, 0, nil, 1, 0) }
        }
    }

    private func front(of shelf: CatalogSection) -> [String] { shelf.items.indices.filter { abs($0 - shelf.items.count / 2) <= 2 }.map { shelf.items[$0].art } }
    /// So the deck does not open on empty cards. It never waits long.
    private func covers(of shelf: CatalogSection, within limit: Duration) async {
        let front = front(of: shelf)
        for a in front { Task { await ImageLoader.load(a, .large) } }
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end, !Task.isCancelled, !front.allSatisfy({ ImageLoader.ready($0, .large) != nil }) { try? await Task.sleep(for: .milliseconds(40)) }
    }

    @ViewBuilder private var trouble: some View {
        if player.needsConsent { Welcome() } else {
            VStack(spacing: 14) {
                Text("YouTube Music is not responding").font(.system(size: 28, weight: .bold)).fontWidth(.expanded)
                Text("Check your connection and try again.").foregroundStyle(.white.opacity(0.7))
                Button("Try Again") { slow = false; player.opened = false; player.engine?.start() }.buttonStyle(QuietStyle(height: 40))
            }
        }
    }

    private var content: some View {
        let shelf = player.opened ? shelf : nil, items = shelf?.items ?? []
        let item = items.first { $0.id == focused } ?? (items.isEmpty ? nil : items[items.count / 2])
        return VStack(spacing: 0) {
            ShelfNames(shelves: player.shelves, picked: picked, names: names, more: player.moreShelves, taken: player.queueOpen ? Dock.queue : 0, margin: margin) { id in
                if let s = player.shelves.first(where: { $0.id == id }) { for a in front(of: s) { Task { await ImageLoader.load(a, .large) } } }
            } pick: { picked = $0 }
                .padding(.top, 72).allowsHitTesting(names == .all)
            Spacer(minLength: 10)
            VStack(spacing: 0) {
                ZStack {
                    if let shelf {
                        // A cover that is flying is hidden here, so it is seen only once.
                        Deck(items: items, start: items.count / 2, spread: spread, lifted: flying && (player.carded || !player.mode.isStage) && item?.art == player.artURL, lands: player.carded, beside: player.queueOpen) { i in if items.indices.contains(i) { focused = items[i].id } } onChosen: { i in
                            let item = items[i]   // songs have no page of their own
                            item.open.isEmpty ? player.launch(item, palette) : player.open(item)
                        }
                        .id(shelf.items.map(\.art)).transition(.shelf(way))
                        GeometryReader { g in
                            let side = DeckView.side(g.size.height)
                            Color.clear.frame(width: side, height: side).coverSpot(.deck, radius: DeckView.corner(side)).position(x: g.size.width / 2, y: g.size.height / 2)
                        }
                        .allowsHitTesting(false)
                    } else {
                        Bloom().padding(.vertical, 40).transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
                .frame(minHeight: 200, maxHeight: 400)
                VStack(spacing: 4) {
                    // Always the same height, so the covers never change size.
                    ZStack { Glide(Text(item?.title ?? " ").font(.system(size: 34, weight: .bold)).fontWidth(.expanded)).id(item?.title).transition(.after) }.frame(maxWidth: 660).frame(height: 42)
                    ZStack { Glide(Text(item?.subtitle ?? " ").font(.title3).foregroundStyle(.white.opacity(0.75))).id(item?.subtitle).transition(.after) }.frame(maxWidth: 660).frame(height: 24)
                }
                .animation(.smooth(duration: 0.28), value: item?.id).padding(.horizontal, 60).padding(.top, 24)
            }
            .offset(y: docked ? 0 : Self.foot / 2).animation(.rise, value: docked)   // in the middle until the player comes
            .offset(x: player.queueOpen ? -Dock.queue / 2 : 0)
            Spacer(minLength: 10)
            Color.clear.frame(height: Self.foot)   // always there, so the covers never change size
        }
        .onChange(of: item?.art) { if item?.art != player.artURL { player.leaveCard() } }
        .task(id: item?.art) {
            guard let a = item?.art, let i = await ImageLoader.load(a, .large) else { return }
            let p = await Palette.of(i)
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.8)) { palette = p } }
        }
    }
}

private extension AnyTransition {
    /// The covers of another shelf come from its side while the old ones leave to the other, so there is no empty moment between them.
    static func shelf(_ way: Double) -> AnyTransition {
        let far = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 90 * way
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: far)).animation(.smooth(duration: 0.42)), removal: .opacity.combined(with: .offset(x: -far)).animation(.smooth(duration: 0.26)))
    }
}
