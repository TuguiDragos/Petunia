import SwiftUI

@MainActor struct Place: Identifiable {
    let id: String, title: String, symbol: String, go: () -> Void

    static func all(_ player: Player) -> [Place] {
        let tabs = player.signedIn == true ? LibraryTab.bar : [.all]
        return [Place(id: Mode.discover.rawValue, title: "Discover", symbol: "sparkles") { player.go(.discover) }, Place(id: Mode.search.rawValue, title: "Search", symbol: "magnifyingglass") { player.go(.search) }]
            + tabs.map { tab in Place(id: tab.rawValue, title: tab.title, symbol: tab.symbol) { player.show(player.libraryTab.place == tab ? player.libraryTab : tab) } }
            + [Place(id: Mode.settings.rawValue, title: "Settings", symbol: "gearshape") { player.go(.settings) }]
    }
    /// The place on the screen, or nil while a song is open.
    static func now(_ player: Player) -> String? {
        switch player.mode {
        case .discover, .search, .settings: player.mode.rawValue
        case .library: player.libraryTab.place.rawValue
        default: nil
        }
    }
    static func profile(_ player: Player) -> String { player.signedIn == true ? Mode.profile.rawValue : "Sign in with Google" }
    static func openProfile(_ player: Player) { player.signedIn == true ? player.go(.profile) : player.signIn() }
}

struct NavigationBar: View {
    @Environment(Player.self) private var player
    @Namespace private var spots
    @State private var lit = Mode.discover.rawValue   // the last place that had the light
    /// Shows up after the flower opens, or right away when a question waits for an answer.
    private var here: Bool { player.opened || player.needsConsent }

    var body: some View {
        let places = Place.all(player), now = Place.now(player)
        HStack(spacing: 0) {
            Button { Place.openProfile(player) } label: { ProfilePicture(side: 28).ringed(player.mode == .profile).contentShape(.circle) }
                .buttonStyle(PressStyle(depth: 0.92)).help(Place.profile(player)).accessibilityLabel(Place.profile(player)).accessibilityAddTraits(player.mode == .profile ? .isSelected : []).padding(.trailing, 5)
            ForEach(places) { p in
                Item(place: p, on: now == p.id).matchedGeometryEffect(id: p.id, in: spots)
            }
        }
        .lit(lit, in: spots, shown: now != nil).padding(.horizontal, 4).frame(height: 36).fixedSize()
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .enters(here, y: -30, after: 0.3)
        .onChange(of: now, initial: true) { if let now { lit = now } }
    }

    private struct Item: View {
        let place: Place, on: Bool
        @State private var hover = false
        var body: some View {
            let named = place.id != Mode.settings.rawValue
            Button(action: place.go) {
                Group { if named { Text(place.title).font(.system(size: 13, weight: .semibold)) } else { Image(systemName: place.symbol).font(.system(size: 14, weight: .medium)) } }
                    .foregroundStyle(.white.opacity(on ? 1 : hover ? 0.9 : 0.62)).padding(.horizontal, named ? 13 : 8).frame(height: 28).contentShape(.capsule)
            }
            .buttonStyle(PressStyle(depth: 0.94)).animation(.smooth(duration: 0.2), value: on).animation(.smooth(duration: 0.15), value: hover).onHover { hover = $0 }
            .help(named ? "" : place.title).accessibilityLabel(place.title).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// The menu at the left edge in full screen, where there is no toolbar.
struct SideMenu: View {
    @Environment(Player.self) private var player
    @Namespace private var spots
    @State private var lit = Mode.discover.rawValue
    private static let symbol: CGFloat = 36, name: CGFloat = 78
    static func width(_ open: Bool) -> CGFloat { symbol + (open ? name : 0) + 12 }

    var body: some View {
        let open = player.preferences.menuOpen, now = Place.now(player)
        VStack(alignment: .leading, spacing: 2) {
            Row(title: Place.profile(player), name: player.signedIn == true ? "Profile" : "Sign In", on: player.mode == .profile, open: open) { Place.openProfile(player) } icon: { ProfilePicture(side: 26).ringed(player.mode == .profile) }
                .padding(.bottom, 4)
            ForEach(Place.all(player)) { p in
                Row(title: p.title, name: p.title, on: now == p.id, open: open, action: p.go) { Image(systemName: p.symbol) }.matchedGeometryEffect(id: p.id, in: spots)
            }
            Row(title: open ? "Collapse" : "Expand", name: "Collapse", on: false, open: open) { withAnimation(.spring(duration: 0.45, bounce: 0.12)) { player.preferences.menuOpen.toggle() } } icon: { Image(systemName: "sidebar.left") }
        }
        .lit(lit, in: spots, shown: now != nil).padding(6).glassEffect(.regular, in: .rect(cornerRadius: 24))
        .onChange(of: now, initial: true) { if let now { lit = now } }
    }

    private struct Row<Icon: View>: View {
        let title: String, name: String, on: Bool, open: Bool, action: () -> Void
        @ViewBuilder let icon: () -> Icon
        @State private var hover = false
        var body: some View {
            Button(action: action) {
                HStack(spacing: 0) {
                    icon().font(.system(size: 15, weight: .medium)).frame(width: SideMenu.symbol)
                    Text(name).font(.system(size: 13, weight: .semibold)).fixedSize().opacity(open ? 1 : 0)
                }
                .foregroundStyle(.white.opacity(on ? 1 : hover ? 0.9 : 0.62)).frame(width: SideMenu.symbol + (open ? SideMenu.name : 0), height: 34, alignment: .leading).clipped().contentShape(.capsule)
            }
            .buttonStyle(PressStyle(depth: 0.94)).animation(.smooth(duration: 0.2), value: on).animation(.smooth(duration: 0.15), value: hover).onHover { hover = $0 }
            .help(open ? "" : title).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

private extension View {
    func lit(_ id: String, in spots: Namespace.ID, shown: Bool) -> some View {
        background { Capsule().fill(.white.opacity(0.17)).matchedGeometryEffect(id: id, in: spots, isSource: false).opacity(shown ? 1 : 0) }
            .animation(.spring(duration: 0.42, bounce: 0.16), value: id).animation(.smooth(duration: 0.25), value: shown)
    }
    func ringed(_ on: Bool) -> some View { overlay { Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1).opacity(on ? 1 : 0) } }
}

struct ProfilePicture: View {
    @Environment(Player.self) private var player
    let side: CGFloat
    var body: some View {
        Group {
            if let picture = player.avatar { Image(nsImage: picture).resizable().interpolation(.high).scaledToFill() }
            else { Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.white.opacity(0.6)) }
        }
        .frame(width: side, height: side).clipShape(.circle)
    }
}
