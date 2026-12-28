import SwiftUI

struct ItemArt: View {
    let item: CatalogItem
    var radius: CGFloat = 16
    var size = ArtSize.card
    /// The cover stays here, because macOS may empty the memory of the covers at any time.
    @State private var loaded: (art: String, image: NSImage)?
    @State private var found = Found()
    private final class Found { var cover: (art: String, image: NSImage)? }   // one that was there already, so it is not drawn twice
    var body: some View {
        let mine = loaded?.art == item.art ? loaded : found.cover?.art == item.art ? found.cover : nil, image = mine?.image ?? ImageLoader.nearest(item.art, size)
        ArtworkView(art: image.map(Artwork.image) ?? .empty, radius: radius, ratio: item.wide ? 16 / 9 : 1)
            .clipShape(item.round ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: radius, style: .continuous)))
            .task(id: item.art) {
                guard !item.art.isEmpty, loaded?.art != item.art else { return }
                if let i = ImageLoader.ready(item.art, size) { return found.cover = (item.art, i) }
                guard let i = await ImageLoader.load(item.art, size), !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.25)) { loaded = (item.art, i) }
            }
    }
}

struct SolidButton: View {
    @Environment(Player.self) private var player
    let title: String, symbol: String, color: Color
    let action: () -> Void
    @State private var pressed = false   // and the music has not started yet
    var body: some View {
        let waits = pressed && player.starting
        // A solid color, because tinted glass loses its color when the window is not active.
        Button { action(); withAnimation(.smooth(duration: 0.25)) { pressed = true } } label: {
            Label { Text(title) } icon: {
                Image(systemName: symbol).opacity(waits ? 0 : 1).scaleEffect(waits ? 0.5 : 1)
                    .overlay { if waits { ProgressView().controlSize(.small).environment(\.colorScheme, .light).transition(.scale(scale: 0.5).combined(with: .opacity)) } }
            }
            .fontWeight(.semibold).foregroundStyle(.black.opacity(0.88))
            .padding(.horizontal, 22).frame(height: 40).background(color, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(PressStyle(depth: 0.93)).animation(.smooth(duration: 0.3), value: waits)
        .onChange(of: player.starting) { if !player.starting { pressed = false } }
    }
}

struct QuietStyle: ButtonStyle {
    var height: CGFloat = 36
    func makeBody(configuration: Configuration) -> some View { Quiet(configuration: configuration, height: height) }
    private struct Quiet: View {
        let configuration: Configuration, height: CGFloat
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label.labelStyle(.titleAndIcon).fontWeight(.medium).foregroundStyle(.white).lineLimit(1).fixedSize()
                .padding(.horizontal, height * 0.47).frame(height: height).background(.white.opacity(hover && enabled ? 0.17 : 0.1), in: .capsule).contentShape(.capsule).opacity(enabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(configuration.isPressed ? .smooth(duration: 0.09) : .spring(duration: 0.42, bounce: 0.42), value: configuration.isPressed)
                .onHover { h in withAnimation(.smooth(duration: 0.18)) { hover = h } }
        }
    }
}

struct Switcher<T: Hashable>: View {
    let options: [(value: T, title: String)], picked: T
    let pick: (T) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { o in
                Button { pick(o.value) } label: { name(o.title).foregroundStyle(.white).contentShape(.capsule) }
                    .buttonStyle(PressStyle()).placed(o.value).accessibilityAddTraits(o.value == picked ? .isSelected : [])
            }
        }
        .lit(picked) { HStack(spacing: 0) { ForEach(options, id: \.value) { name($0.title).foregroundStyle(.black) } } }
        .padding(2).background(.white.opacity(0.1), in: .capsule)
    }
    private func name(_ title: String) -> some View { Text(title).fontWeight(.medium).padding(.horizontal, 15).frame(height: 32) }
}

private struct NamePlaces: PreferenceKey {
    static var defaultValue: [AnyHashable: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [AnyHashable: Anchor<CGRect>], nextValue: () -> [AnyHashable: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}
private extension View {
    func placed(_ id: some Hashable) -> some View { anchorPreference(key: NamePlaces.self, value: .bounds) { [AnyHashable(id): $0] } }
    /// A light that slides to the picked name. `dark` is the same row in dark letters, seen only under the light.
    func lit(_ picked: (some Hashable)?, names: NamesOpen = .all, first: CGRect = .zero, way: CGFloat = 0, shows: Bool = true, @ViewBuilder dark: @escaping () -> some View) -> some View {
        overlayPreferenceValue(NamePlaces.self) { places in
            GeometryReader { g in
                if let picked, let r = places[AnyHashable(picked)].map({ g[$0] }) {
                    dark().frame(width: g.size.width, height: g.size.height).background(Color(white: 0.93))
                        .mask(alignment: .topLeading) { Capsule().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).animation(.turn, value: picked).animation(.fits) { $0.opacity(shows ? 1 : 0) } }.modifier(Fan(names: names, first: first, way: way, place: r, light: true)).geometryGroup()
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

private struct Glow: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content.background(.white.opacity(hover ? 0.2 : 0.1), in: .capsule).contentShape(.capsule)
            .onHover { h in withAnimation(.smooth(duration: h ? 0.15 : 0.4)) { hover = h } }
    }
}

/// How far the row of names has opened: not yet, one name in the middle, or all of them.
enum NamesOpen { case none, one, all }

/// The names open like the covers: one shows up in the middle and the others come out from its edges.
private struct Fan: ViewModifier {
    let names: NamesOpen, first: CGRect, way: CGFloat   // how far the first name is from the middle
    let place: CGRect
    var light = false   // the light on the picked name. It lights up after that name has stopped
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let up = names != .none, out = names == .all, first = first, place = place, light = light, way = way, still = reduceMotion
        // Changes further down also move what is above them, so the order of these matters.
        content
            .scaleEffect(up || still ? 1 : 0.6)
            .animation(.spring(duration: 0.5, bounce: 0.22), value: up)
            .visualEffect { c, g in
                let n = Side(g, first, place, light, way), at = out || still
                return c.scaleEffect(n.side == 0 || at ? 1 : 0.04, anchor: n.edge).offset(x: at ? 0 : n.way)
            }
            .animation(.smooth(duration: 0.84), value: out)
            .visualEffect { c, g in c.opacity((!light && Side(g, first, place, light, way).side == 0 ? up : out) ? 1 : 0) }
            .animation(.smooth(duration: 0.25), value: up).animation(.smooth(duration: 0.35).delay(light ? 0.55 : 0.03), value: out)
    }
    private struct Side {
        let side: Int, way: CGFloat, edge: UnitPoint
        nonisolated init(_ g: GeometryProxy, _ first: CGRect, _ r: CGRect, _ light: Bool, _ middle: CGFloat) {
            side = r.minX > first.minX + 1 ? 1 : r.minX < first.minX - 1 ? -1 : 0
            way = middle + (side > 0 ? first.maxX - r.minX : side < 0 ? first.minX - r.maxX : 0)
            let x = side > 0 ? r.minX : side < 0 ? r.maxX : r.midX
            edge = UnitPoint(x: (light ? x : x - r.minX) / max(g.size.width, 1), y: 0.5)
        }
    }
}

extension NSScroller {
    /// The width of a scroll bar that is always visible, or 0 when it floats.
    static var lane: CGFloat { preferredScrollerStyle == .legacy ? scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0 }
}

struct Chips<T: Identifiable>: View where T.ID: Sendable {
    let items: [T]
    let title: (T) -> String, selected: (T) -> Bool
    var centered = false
    let tap: (T) -> Void
    @State private var position = ScrollPosition(edge: .leading)
    @State private var room = 0.0
    @State private var row = SideRow()
    private var overflows: Bool { row.width > room + 1 }

    var body: some View {
        HStack(spacing: 6) {
            if overflows { ArrowButton(title: "Previous", symbol: "chevron.left") { move(-1) }.leaves(row.x < 1) }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(items) { i in
                        Button { tap(i); withAnimation(.turn) { position.scrollTo(id: i.id, anchor: .center) } } label: { Name(title: title(i)).foregroundStyle(.white).modifier(Glow()) }
                            .buttonStyle(PressStyle()).accessibilityAddTraits(selected(i) ? .isSelected : []).placed(i.id).transition(.opacity)
                    }
                }
                .scrollTargetLayout()
                .lit(items.first(where: selected)?.id) { HStack(spacing: 8) { ForEach(items) { Name(title: title($0)).foregroundStyle(.black) } } }
                .frame(minWidth: centered && !overflows ? room : 0)
            }
            .pulled($position, $row)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(1 - row.x / 28), .black], startPoint: .leading, endPoint: .trailing).frame(width: 28)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(1 - (row.end - row.x) / 28)], startPoint: .leading, endPoint: .trailing).frame(width: 28)
                }
            }
            .overlay { if overflows { Wheel { position.scrollTo(x: min(max(row.x - $0, 0), row.end)) } } }
            if overflows { ArrowButton(title: "Next", symbol: "chevron.right") { move(1) }.leaves(row.x > row.end - 1) }
        }
        .frame(height: 32).frame(maxWidth: .infinity)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { room = $0 }
    }
    private func move(_ way: Double) { withAnimation(.smooth) { position.scrollTo(x: min(max(row.x + way * row.window * 0.7, 0), row.end)) } }
}

private struct Name: View {
    let title: String
    var body: some View {
        // The old name leaves before the new one comes, or you would see both at once.
        Text(title).hidden().overlay { ZStack { Text(title).fixedSize().transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.2).delay(0.22)), removal: .opacity.animation(.smooth(duration: 0.15)))).id(title) } }
            .fontWeight(.medium).lineLimit(1).padding(.horizontal, 14).frame(height: 32)
    }
}

/// The names above the covers in Discover. You only see whole names, in the middle, with an arrow on each side.
struct ShelfNames: View {
    let shelves: [CatalogSection], picked: Int, names: NamesOpen
    let more: Bool   // more names are coming
    let taken: CGFloat, margin: CGFloat   // the space for Up Next, and the space at the sides
    let near: (Int) -> Void   // the mouse rests on a name
    let pick: (Int) -> Void
    @State private var room = 0.0
    @State private var widths: [Int: CGFloat] = [:]
    @State private var start = 0
    @State private var held = false
    @State private var pulled = 0.0   // how far the hand has moved the row
    @State private var dragged = 0.0
    @State private var now = Slide.Now()
    @State private var mouse = Mouse()
    private final class Mouse { var name: Int?, rest: Task<Void, Never>? }
    private static let arrow: CGFloat = 34, gap: CGFloat = 8

    private var center: Double { (room - taken) / 2 }
    private var most: Double { max(min(room - taken - 2 * margin, 1040) - 2 * Self.arrow, 0) }

    var body: some View {
        let here = group(from: start), home = rest(here), at = home + pulled, shown = held ? whole(at: at) : here
        let middle = center - home, first: CGRect = shown.map(place).first { $0.minX - 4 <= middle && middle <= $0.maxX + 4 } ?? .zero
        let half = held ? most / 2 : (place(here.upperBound).maxX - place(here.lowerBound).minX) / 2, out = names == .all
        let chosen = shelves.firstIndex { $0.id == picked }
        HStack(spacing: Self.gap) {
            ForEach(Array(shelves.enumerated()), id: \.element.id) { n, s in
                let fits = shown.contains(n)
                Button { pick(s.id); bring(n) } label: { Name(title: s.title).foregroundStyle(.white).modifier(Glow()) }
                    .buttonStyle(PressStyle()).accessibilityAddTraits(s.id == picked ? .isSelected : []).onHover { hover(s.id, $0) }
                    .modifier(Fan(names: names, first: first, way: middle - first.midX, place: place(n))).placed(s.id)
                    .animation(.fits) { $0.opacity(fits ? 1 : 0) }.allowsHitTesting(fits).accessibilityHidden(!fits)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in withAnimation(names == .all && widths[n] != nil ? .smooth : nil) { widths[n] = w } }   // another name, and the row finds its middle again
                    .geometryGroup()   // without this, a name that fades or is pressed would move on its own
            }
        }
        .fixedSize()
        .lit(picked, names: names, first: first, way: middle - first.midX, shows: chosen.map(shown.contains) == true) { HStack(spacing: Self.gap) { ForEach(shelves) { Name(title: $0.title).foregroundStyle(.black) } } }
        .modifier(Slide(x: at, now: now))
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).frame(height: 32)
        // The names stay between the arrows, even when you scroll fast.
        .mask(alignment: .leading) {
            let width = most + 12, edge = 6 / width
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: edge), .init(color: .black, location: 1 - edge), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: width).offset(x: center - width / 2)
        }
        .overlay(alignment: .leading) {
            // The arrows move together with the names.
            ZStack(alignment: .leading) {
                ArrowButton(title: "Previous", symbol: "chevron.left") { turn(-1) }.leaves(shown.lowerBound == 0).geometryGroup().offset(x: out ? center - half - Self.arrow : center - 14)
                ArrowButton(title: "Next", symbol: "chevron.right") { turn(1) }.leaves(shown.upperBound >= shelves.count - 1 && !more).geometryGroup().offset(x: out ? center + half + Self.arrow - 28 : center - 14)
            }
            .animation(.smooth(duration: 0.84), value: out).animation(.smooth(duration: 0.35)) { $0.opacity(out ? 1 : 0) }
        }
        .overlay { Hand(moved: pull, left: letGo, notch: step) }
        .highPriorityGesture(DragGesture(minimumDistance: 4)
            .onChanged { pull($0.translation.width - dragged); dragged = $0.translation.width }
            .onEnded { dragged = 0; letGo($0.velocity.width) })
        .onGeometryChange(for: Double.self) { $0.size.width } action: { room = $0 }
    }

    /// A mouse that only passes over the row would load the covers of every shelf.
    private func hover(_ id: Int, _ over: Bool) {
        guard over || mouse.name == id else { return }
        mouse.rest?.cancel(); mouse.name = over ? id : nil
        if over, id != picked { mouse.rest = Task { try? await Task.sleep(for: .seconds(0.09)); if !Task.isCancelled { near(id) } } }
    }
    /// Worked out from the widths. A row that leaves the screen no longer knows its place, and asking for it would never end.
    private func place(_ n: Int) -> CGRect { CGRect(x: (0..<n).reduce(0) { $0 + (widths[$1] ?? 0) + Self.gap }, y: 0, width: widths[n] ?? 0, height: 32) }
    private func fit(_ a: Int, _ b: Int) -> Bool { place(b).maxX - place(a).minX <= most }
    /// As many whole names as fit, starting with this one. If there is space left, it adds names from before it.
    private func group(from: Int) -> ClosedRange<Int> {
        let last = shelves.count - 1
        guard last >= 0 else { return 0...0 }
        var a = min(max(from, 0), last), b = a
        while b < last, fit(a, b + 1) { b += 1 }
        while a > 0, fit(a - 1, b) { a -= 1 }
        return a...b
    }
    private func rest(_ g: ClosedRange<Int>) -> Double { center - (place(g.lowerBound).minX + place(g.upperBound).maxX) / 2 }
    private var groups: [ClosedRange<Int>] { shelves.indices.map(group).reduce(into: []) { if $0.last != $1 { $0.append($1) } } }
    /// The names you see whole while you drag the row.
    private func whole(at x: Double) -> ClosedRange<Int> {
        let fit = shelves.indices.filter { place($0).minX + x > center - most / 2 - 1 && place($0).maxX + x < center + most / 2 + 1 }
        return fit.first.map { $0...(fit.last ?? $0) } ?? group(from: start)
    }

    private func go(to g: ClosedRange<Int>?, _ animation: Animation = .turn) {
        guard let g else { return }
        withAnimation(animation) { (start, pulled, held) = (g.lowerBound, 0, false) }
    }
    private func turn(_ way: Int) {
        let here = group(from: start), all = groups
        go(to: way > 0 ? all.first { $0.lowerBound > here.upperBound } ?? all.last : all.first { $0.upperBound >= here.lowerBound - 1 })
    }
    private func step(_ way: Int) {
        let here = group(from: start), all = groups
        go(to: way > 0 ? all.first { $0.lowerBound > here.lowerBound } : all.last { $0.lowerBound < here.lowerBound })
    }
    /// The name you click comes close to the middle.
    private func bring(_ n: Int) { go(to: groups.filter { $0.contains(n) }.min { abs(rest($0) + place(n).midX - center) < abs(rest($1) + place(n).midX - center) }) }

    private func pull(_ way: Double) {
        if !held { withAnimation(.fits) { held = true } }
        // Starts from where you see the row now, even if it is still moving. Past the ends it moves less.
        let past = groups.first.map { now.x > rest($0) && way > 0 } == true || groups.last.map { now.x < rest($0) && way < 0 } == true
        now.x += past ? way * 0.35 : way
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { pulled = now.x - rest(group(from: start)) }
    }
    /// The row keeps the speed of your hand and stops with whole names in the middle.
    private func letGo(_ speed: Double) {
        guard held else { return }
        let x = now.x, there = x + speed * 0.2
        guard let g = groups.min(by: { abs(rest($0) - there) < abs(rest($1) - there) }) else { return }
        let way = rest(g) - x
        go(to: g, .interpolatingSpring(duration: 0.45, bounce: 0, initialVelocity: abs(way) < 1 ? 0 : min(max(speed / way, -6), 12)))
    }
}

/// Remembers where the row is now, so you can catch it while it moves.
@Animatable private struct Slide: ViewModifier {
    final class Now { var x = 0.0 }
    var x: Double
    @AnimatableIgnored let now: Now
    func body(content: Content) -> some View {
        now.x = x
        return content.offset(x: x)
    }
}

/// Listens to the trackpad and the mouse wheel. Clicks pass through.
private struct Hand: NSViewRepresentable {
    let moved: (Double) -> Void, left: (Double) -> Void, notch: (Int) -> Void
    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.hand = self }
    final class Catcher: NSView {
        var hand: Hand?
        private var speed = 0.0, last = 0.0, end: Task<Void, Never>?
        override func hitTest(_ point: NSPoint) -> NSView? { NSApp.currentEvent?.type == .scrollWheel ? super.hitTest(point) : nil }
        override func scrollWheel(with e: NSEvent) {
            guard e.momentumPhase.isEmpty else { return }   // the row slows down by itself
            let way = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
            guard e.hasPreciseScrollingDeltas else { if way != 0 { hand?.notch(way > 0 ? -1 : 1) }; return }
            if e.phase.contains(.mayBegin) { speed = 0; hand?.moved(0) }
            if way != 0 {
                let time = e.timestamp - last
                speed = time > 0.1 ? 0 : speed * 0.4 + way / max(time, 0.004) * 0.6
                last = e.timestamp
                hand?.moved(way)
            }
            end?.cancel()
            if !e.phase.isDisjoint(with: [.ended, .cancelled]) { leave(e.timestamp - last > 0.08 ? 0 : speed) }
            else if e.phase.isEmpty { end = Task { try? await Task.sleep(for: .milliseconds(120)); if !Task.isCancelled { leave(0) } } }   // some mice do not say when you stop
        }
        private func leave(_ speed: Double) { hand?.left(speed); self.speed = 0 }
    }
}
private extension View {
    /// Hides an arrow when there is nothing more on its side.
    func leaves(_ atEnd: Bool) -> some View { disabled(atEnd).animation(.fits) { $0.scaleEffect(atEnd ? 0.5 : 1).opacity(atEnd ? 0 : 1) } }
}

struct SideRow: Equatable { var x = 0.0, width = 0.0, window = 0.0; var end: Double { max(width - window, 0) } }

private struct Pull: ViewModifier {
    @Binding var position: ScrollPosition
    @Binding var row: SideRow
    @State private var from: Double?
    func body(content: Content) -> some View {
        content.scrollIndicators(.never).scrollPosition($position)
            .onScrollGeometryChange(for: SideRow.self) { SideRow(x: $0.contentOffset.x, width: $0.contentSize.width, window: $0.containerSize.width) } action: { before, now in
                row = now
                if now.x > 0, now.x < 4, now.x == before.x || now.window != before.window { position.scrollTo(edge: .leading) }   // SwiftUI leaves it 2 px off when the width changes
            }
            .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .onChanged { d in
                    let start = from ?? row.x
                    from = start
                    position.scrollTo(x: min(max(start - d.translation.width, 0), row.end))
                }
                .onEnded { d in
                    let start = from ?? row.x
                    from = nil
                    withAnimation(.smooth(duration: 0.5)) { position.scrollTo(x: min(max(start - d.predictedEndTranslation.width, 0), row.end)) }
                }, isEnabled: row.end > 0)
    }
}
private extension View {
    func pulled(_ position: Binding<ScrollPosition>, _ row: Binding<SideRow>) -> some View { modifier(Pull(position: position, row: row)) }
}

struct ArrowButton: View {
    let title: String, symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var on
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20).modifier(Glow()).opacity(on ? 1 : 0.35) }
            .buttonStyle(IconStyle(reach: 28)).accessibilityLabel(title)
    }
}

/// Catches the mouse wheel. Clicks pass through.
struct Wheel: NSViewRepresentable {
    let turned: (Double) -> Void
    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.turned = turned }
    final class Catcher: NSView {
        var turned: ((Double) -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? { NSApp.currentEvent?.type == .scrollWheel ? super.hitTest(point) : nil }
        override func scrollWheel(with e: NSEvent) {
            let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
            turned?(e.hasPreciseScrollingDeltas ? d : d * 30)
        }
    }
}

extension AnyTransition {
    /// For what is around the song: it leaves before the song grows, and returns after the song has stopped.
    static var around: AnyTransition { .asymmetric(insertion: .opacity.animation(.around(true)), removal: .opacity.animation(.around(false))) }
    static var after: AnyTransition { .asymmetric(insertion: .opacity.animation(.smooth(duration: 0.26).delay(0.06)), removal: .opacity.animation(.smooth(duration: 0.08))) }
    static func page(from x: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : x)).animation(.smooth(duration: 0.34).delay(0.07)), removal: .opacity.animation(.smooth(duration: 0.09)))
    }
}

extension Animation {
    /// The player comes up from below, and the page moves up with it.
    static let rise = Animation.smooth(duration: 0.7)
    /// A row of names and the light on it both use this, so they arrive together.
    static let turn = Animation.smooth(duration: 0.45)
    static let fits = Animation.smooth(duration: 0.25)
    static func around(_ comes: Bool) -> Animation { comes ? .smooth(duration: 0.3).delay(0.22) : .smooth(duration: 0.14) }
}

struct SearchView: View {
    @Environment(Player.self) private var player
    @Environment(\.margin) private var margin
    @FocusState private var typing: Bool
    var body: some View {
        @Bindable var player = player
        VStack(spacing: 0) {
            // When Up Next opens, only the right edge moves. The text field changes at once, so it stays smooth.
            Column(margin: margin, most: 640, taken: player.queueOpen ? Dock.queue : 0) { Capsule().fill(.white.opacity(0.1)).frame(height: 56).overlay(alignment: .trailing) { clear } }
                .overlay {
                    Column(margin: margin, most: 640, taken: player.queueTakesRoom ? Dock.queue : 0) {
                        HStack(spacing: 12) {
                            // The wheel shows up only when the answer takes long.
                            Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.white.opacity(0.6)).opacity(player.searching == nil ? 1 : 0)
                                .overlay { if player.searching != nil { ProgressView().controlSize(.small) } }
                                .animation(.smooth(duration: 0.2).delay(player.searching == nil ? 0 : 0.3), value: player.searching == nil)
                            TextField("Songs, albums, artists", text: $player.query).textFieldStyle(.plain).font(.system(size: 24, weight: .semibold)).focused($typing)
                                .onSubmit { player.runSearch() }
                        }
                        .padding(.leading, 22).padding(.trailing, 56).frame(height: 56)
                    }
                    .transaction(value: player.queueTakesRoom) { $0.animation = nil }
                }
                .padding(.top, 68)
            ZStack {
                if let e = player.results { PageBody(entry: e, top: 18, paired: true, empty: .init("No results", "Try another spelling, or fewer words.")).transition(.opacity) }
                else if let g = player.genres { PageBody(entry: g, top: 18).transition(.opacity) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).animation(.smooth(duration: 0.2), value: player.results == nil)
        }
        .onAppear { typing = true; player.loadGenres() }
        .onChange(of: player.searchFocus) { typing = true }
        .onChange(of: player.mode.isStage) { if player.mode.isStage { typing = false } }   // while a song is open, the field must not take the keys
        .task(id: player.query) {
            if !player.query.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
            if !Task.isCancelled { player.runSearch() }
        }
    }
    @ViewBuilder private var clear: some View {
        if !player.query.isEmpty {
            Button("Clear", systemImage: "xmark.circle.fill") { player.query = "" }.buttonStyle(IconStyle(reach: 36)).foregroundStyle(.white.opacity(0.5)).padding(.trailing, 10)
        }
    }
}

struct LibraryView: View {
    @Environment(Player.self) private var player
    @Environment(\.margin) private var margin
    var body: some View {
        if player.signedIn == true {
            let tab = player.libraryTab, entry = player.libraryPages[tab], sort = entry?.page?.sort
            ZStack { VStack(spacing: 0) {   // without the stack around it, the old page would vanish at once
                Column(margin: margin + NSScroller.lane / 2, taken: player.queueOpen ? Dock.queue : 0) {
                    HStack {
                        Text(tab.place.title).font(.system(size: 30, weight: .bold)).fontWidth(.expanded).accessibilityAddTraits(.isHeader)
                        if tab.place == .artists {
                            Switcher(options: [(LibraryTab.artists, "From Your Songs"), (.subscriptions, "Subscriptions")], picked: tab) { player.show($0) }.padding(.leading, 14)
                        }
                        Spacer()
                        if tab == .playlists { Button("New Playlist", systemImage: "plus") { player.saving = Saving() }.buttonStyle(QuietStyle()) }
                        if let entry, let sort, !sort.options.isEmpty {
                            Menu(sort.title, systemImage: "arrow.up.arrow.down") {
                                Picker("Sort by", selection: Binding { sort.title } set: { player.sort(entry, by: $0) }) { ForEach(sort.options, id: \.title) { Text($0.title) } }.pickerStyle(.inline)
                            }
                            .menuStyle(.button).buttonStyle(QuietStyle()).menuIndicator(.hidden).fixedSize()
                        }
                    }
                    .frame(height: 40)
                }
                .padding(.top, 68)
                if let entry { PageBody(entry: entry, top: 20, filters: false, empty: tab.empty).id("\(entry.id) \(sort?.title ?? "")").transition(.page(from: player.forward ? 32 : -32)) } else { Spacer() }
            }
            .id(tab.place).transition(.page(from: player.forward ? 32 : -32)) }
            .onAppear { if player.top == nil { player.loadLibrary() } }
        } else {
            VStack(spacing: 12) {
                Text("Your library").font(.system(size: 34, weight: .bold)).fontWidth(.expanded)
                Text("Sign in to see your playlists, albums and liked songs.").foregroundStyle(.white.opacity(0.75))
                SolidButton(title: "Sign in with Google", symbol: "person.crop.circle", color: .white) { player.signIn() }.padding(.top, 12)
            }
        }
    }
}

struct PageScreen: View {
    let entry: CatalogEntry
    var empty: EmptyNote?
    @State private var palette: Palette?
    @Environment(Player.self) private var player
    var body: some View {
        ZStack {
            Backdrop(palette: palette ?? player.palette)
            PageBody(entry: entry, top: 84, palette: palette, empty: empty ?? (entry.header?.own.isEmpty == false ? .init("No songs in this playlist yet", "Use Save to Playlist on any song to add it here.") : .init("Nothing here yet")))
        }
        .task(id: entry.header?.art) {
            if let a = entry.header?.art, !a.isEmpty, let i = await ImageLoader.load(a, .large) { let p = await Palette.of(i); withAnimation(.smooth(duration: 0.7)) { palette = p } }
        }
    }
}

struct ProfileView: View {
    @Environment(Player.self) private var player
    var body: some View {
        ZStack {
            if let e = player.profile { PageScreen(entry: e, empty: .init("Nothing on your profile yet", "The playlists you make public show up here.")) } else { Backdrop(palette: player.palette) }
        }
        .onAppear { if player.top == nil { player.loadProfile() } }
    }
}

struct PageBody: View {
    @Environment(Player.self) private var player
    @Environment(\.margin) private var margin
    @Environment(\.docked) private var docked
    let entry: CatalogEntry
    var top: CGFloat
    var palette: Palette?
    var filters = true
    /// Search results have two columns. Lists of songs have one, so they read in the order they play.
    var paired = false
    var empty = EmptyNote("Nothing here yet")
    @State private var ending = false
    @State private var width = 0.0
    @State private var position = ScrollPosition()
    @State private var down = Down()
    private final class Down { var y = 0.0 }   // a class, so nothing is drawn again while you scroll
    private var bottom: CGFloat { docked ? 200 : 50 }

    var body: some View {
        let palette = palette ?? player.palette, spot = entry.spot
        // The cover and the name are already known from what was clicked, so they show before the rest.
        if let page = entry.page ?? (entry.loading && entry.header?.art.isEmpty == false ? CatalogPage() : nil) {
            let list = isList(page), side = margin + NSScroller.lane / 2, taken = list && player.queueTakesRoom ? Dock.queue : 0
            // The list gets its new width at once, and only its right edge slides. Otherwise every title would be drawn again for each frame.
            let way = list && player.queueTakesRoom != player.queueOpen ? Column(margin: side, taken: Dock.queue).loss(width) * (player.queueOpen ? -1 : 1) : 0
            ScrollView {
                // A scroll bar that is always visible takes room on one side. This keeps the content in the middle.
                Column(margin: side, taken: taken, room: width > 0 ? width : nil) {
                    // These cards all have the same size, so the exact height of the page is known from the start.
                    if page.sections.first?.style == .buttons { VStack(alignment: .leading, spacing: 34) { rows(page, palette) } }
                    else { LazyVStack(alignment: .leading, spacing: 34) { rows(page, palette) } }
                }
                .padding(.top, top).padding(.bottom, bottom).transaction(value: taken) { $0.animation = nil }.environment(\.toEdge, way)
            }
            // A long list loads more two screens before its end.
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY < $0.containerSize.height * 2 } action: { ending = $1 }
            .onChange(of: ending && !entry.loading ? page.next.first : nil, initial: true) { if $1 != nil { player.loadMore(entry) } }
            .animation(.smooth(duration: 0.25), value: entry.page == nil)
            // A page is made again when you come back to it. It goes on from where you were.
            .scrollPosition($position)
            .onScrollGeometryChange(for: Double.self) { $0.visibleRect.minY } action: { down.y = $1 }
            .onAppear { position.scrollTo(y: entry.places[spot] ?? 0) }
            .onDisappear { entry.places[spot] = down.y }
            .id(entry.address)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .mask {
                VStack(spacing: 0) {
                    if top > 40 { Color.clear.frame(height: 44); LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 36) }
                    else { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16) }
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 60)
                    Color.clear.frame(height: player.hasTrack ? 132 : 0)
                }
            }
            // Cards on the right fade out before Up Next. The scroll bar stays visible.
            .mask {
                let open = list && player.queueOpen
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: open ? 28 : 0)
                    Color.clear.frame(width: open ? SongLayout.queue - NSScroller.lane : 0)
                    Color.black.frame(width: open ? NSScroller.lane : 0)
                }
            }
        } else if entry.loading {
            Ring().frame(maxWidth: .infinity, maxHeight: .infinity).besideQueue(player.queueOpen)
        } else {
            VStack(spacing: 12) {
                Text("YouTube Music is not responding").font(.title2.bold())
                Text("Check your connection and try again.").foregroundStyle(.white.opacity(0.7))
                Button("Try Again") { player.reload(entry) }.buttonStyle(QuietStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).besideQueue(player.queueOpen)
        }
    }

    /// A list of songs makes room for Up Next. A page full of cards stays as it is, and Up Next comes over it.
    private func isList(_ page: CatalogPage) -> Bool {
        let all = page.sections.filter { !$0.items.isEmpty }
        return all.isEmpty || !paired && all[0].style != .cards && all.allSatisfy { !$0.people && [.tracks, .episodes, .cards].contains($0.style) }
    }

    @ViewBuilder private func rows(_ page: CatalogPage, _ palette: Palette) -> some View {
        let titled = entry.header?.title.isEmpty == false, sections = page.sections.filter { !$0.items.isEmpty }
        if titled, let h = entry.header { PageHeader(header: h, shuffle: page.shuffle ?? "", accent: palette.accent, waiting: entry.page == nil) }
        if filters, !page.filters.isEmpty { Chips(items: page.filters, title: \.title, selected: \.selected, centered: !titled) { player.refine(entry, $0) } }
        if !titled, let s = page.shuffle, !s.isEmpty { SolidButton(title: "Shuffle All", symbol: "shuffle", color: palette.accent) { player.start(s) } }
        if sections.isEmpty, !entry.loading { empty.containerRelativeFrame(.vertical) { height, _ in max(110, height - top - (titled ? 274 : 0) - (filters && !page.filters.isEmpty ? 70 : 0) - bottom) }.animation(.rise, value: bottom) }
        ForEach(sections) { SectionView(section: $0, palette: palette, paired: paired, numbered: page.header != nil && page.header?.artist == false && $0.id == 0) }
    }
}

/// What you see on a page that has nothing to show yet.
struct EmptyNote: View {
    let title, hint: String
    nonisolated init(_ title: String, _ hint: String = "") { (self.title, self.hint) = (title, hint) }
    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.title2.bold())
            if !hint.isEmpty { Text(hint).foregroundStyle(.white.opacity(0.7)) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).transition(.opacity)
    }
}

struct PageHeader: View {
    @Environment(Player.self) private var player
    let header: CatalogPage.Header
    let shuffle: String
    let accent: Color
    var waiting = false
    private var shuffles: Bool { header.play.isEmpty && !shuffle.isEmpty }
    private var cover: CatalogItem { CatalogItem(id: 0, title: header.title, art: header.art, round: header.artist) }
    var body: some View {
        HStack(alignment: header.artist ? .center : .bottom, spacing: 32) {
            if !header.art.isEmpty {
                ItemArt(item: cover, size: .large).frame(width: 220).shadow(color: .black.opacity(0.4), radius: 30, y: 16)
            }
            VStack(alignment: .leading, spacing: 8) {
                Glide(Text(header.title).font(.system(size: 44, weight: .bold)).fontWidth(.expanded))
                // New words fade in once the name has made room for them. If they grew, they would be drawn again for every frame.
                if !header.subtitle.isEmpty, !shuffles { Text(header.subtitle).font(.title3).foregroundStyle(.white.opacity(0.75)).lineLimit(2).id(header.subtitle).transition(.after) }
                if !header.about.isEmpty { Text(header.about).foregroundStyle(.white.opacity(0.65)).lineLimit(2).frame(maxWidth: 520, alignment: .leading).id(header.about).transition(.after) }
                HStack(spacing: 10) {
                    if !header.play.isEmpty { SolidButton(title: "Play", symbol: "play.fill", color: accent) { player.start(header.play) } }
                    else if shuffles {
                        HStack(spacing: 16) {
                            SolidButton(title: "Shuffle All", symbol: "shuffle", color: accent) { player.start(shuffle) }
                            Text(header.subtitle).font(.title3).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    else if waiting { Color.clear.frame(width: 0, height: 40) }
                    if !header.own.isEmpty {
                        Button("Delete Playlist", systemImage: "trash") { player.deletion = .init(id: header.own, title: header.title) }
                            .buttonStyle(IconStyle(reach: 40)).background(.white.opacity(0.1), in: .circle).help("Delete Playlist")
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(.top, 10)
    }
}

struct SectionView: View {
    @Environment(Player.self) private var player
    let section: CatalogSection
    let palette: Palette
    var paired = false
    var numbered = false
    @Namespace private var list
    @State private var position = ScrollPosition(edge: .leading)
    @State private var row = SideRow()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !section.title.isEmpty || section.style == .cards {
                HStack {
                    Text(section.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if section.style == .cards, row.end > 0 {
                        HStack(spacing: 0) {
                            ArrowButton(title: "Previous", symbol: "chevron.left") { move(-1) }.disabled(row.x < 1)
                            ArrowButton(title: "Next", symbol: "chevron.right") { move(1) }.disabled(row.x > row.end - 1)
                        }
                        .padding(-4).atEdge()
                    }
                }
            }
            switch section.style {
            case .top: if let i = section.items.first { TopResult(item: i, accent: palette.accent) }
            case .tracks where section.people, .grid:
                let least: CGFloat = section.people ? 124 : section.items.contains(where: \.wide) ? 240 : 160
                LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: 22, alignment: .top)], alignment: .leading, spacing: 26) {
                    ForEach(section.items) { Card(item: $0, fills: true) }
                }
            case .tracks:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: paired ? 2 : 1), spacing: 2) {
                    ForEach(Array(section.items.enumerated()), id: \.offset) { n, i in TrackRow(item: i, number: numbered && i.art.isEmpty ? n + 1 : nil, light: palette.lit, list: list) }
                }
                    .padding(.horizontal, -12)
            case .episodes:
                LazyVStack(spacing: 4) { ForEach(section.items) { EpisodeRow(item: $0, light: palette.lit, list: list) } }.padding(.horizontal, -12)
            case .cards:
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 20) { ForEach(section.items) { Card(item: $0) } }
                }
                .pulled($position, $row).scrollClipDisabled()
            case .buttons:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                    ForEach(section.items) { GenreTile(item: $0) }
                }
            }
        }
    }
    private func move(_ way: Double) { withAnimation(.smooth) { position.scrollTo(x: min(max(row.x + way * row.window * 0.8, 0), row.end)) } }
}

struct GenreTile: View {
    @Environment(Player.self) private var player
    let item: CatalogItem
    @State private var hover = false

    var body: some View {
        let art = player.genreCovers[item.title], covers = art?.covers ?? [], color = art?.color ?? item.tint ?? .gray
        Button { player.open(item) } label: {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [color.mix(with: .black, by: 0.42), color.mix(with: .black, by: 0.68)], startPoint: .topLeading, endPoint: .bottomTrailing)
                ZStack {
                    if covers.count > 1 { cover(covers[1], 92).rotationEffect(.degrees(hover ? -12 : -8)).offset(x: hover ? -56 : -48, y: 8) }
                    if let front = covers.first { cover(front, 112).rotationEffect(.degrees(hover ? 5 : 8)) }
                }
                .offset(x: 12, y: 18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                Text(item.title).font(.system(size: 14.5, weight: .bold)).fontWidth(.expanded).lineLimit(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: 132, alignment: .leading).padding(14)   // the longest word fits on one line
            }
            .frame(height: 112).clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(hover ? 0.28 : 0.08)) }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(depth: 0.97))
        .onHover { h in withAnimation(.smooth(duration: 0.3)) { hover = h } }
    }
    private func cover(_ image: NSImage, _ side: CGFloat) -> some View {
        ArtworkView(art: .image(image), radius: 9).frame(width: side, height: side).castsShadow(radius: 9, 0.35, blur: 8, y: 3)
    }
}

struct TopResult: View {
    @Environment(Player.self) private var player
    let item: CatalogItem
    let accent: Color
    var body: some View {
        HStack(spacing: 24) {
            ItemArt(item: item).frame(width: item.wide ? 235 : 132, height: 132)
            VStack(alignment: .leading, spacing: 5) {
                Glide(Text(item.title).font(.system(size: 28, weight: .bold)).fontWidth(.expanded))
                Glide(Text(item.subtitle).font(.title3).foregroundStyle(.white.opacity(0.7)))
                HStack(spacing: 10) {
                    if !item.play.isEmpty { SolidButton(title: "Play", symbol: "play.fill", color: accent) { player.start(item) } }
                    if !item.open.isEmpty { Button("View Details") { player.open(item) }.buttonStyle(QuietStyle(height: 40)) }
                }
                .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct RowArt: View {
    let item: CatalogItem, size: CGSize, radius: CGFloat, now: Bool, playing: Bool, hover: Bool, light: Color
    var body: some View {
        ItemArt(item: item, radius: radius, size: size.width > 80 ? .tile : .row).frame(width: size.width, height: size.height).clipped()
            .overlay {
                if hover || now, !item.play.isEmpty || now {
                    RoundedRectangle(cornerRadius: radius).fill(.black.opacity(0.55))
                        .overlay { if now { PlayingBars(color: light, playing: playing) } else { Image(systemName: "play.fill").imageScale(size.width > 80 ? .large : .medium) } }.transition(.opacity)
                }
            }
    }
}
private extension View {
    func row(now: Bool, hover: Bool, in list: Namespace.ID, radius: CGFloat = 12) -> some View { modifier(RowLight(now: now, hover: hover, list: list, radius: radius)) }
    func atEdge() -> some View { modifier(AtEdge()) }
}
/// Stays at the right edge of the list while Up Next opens or closes.
private struct AtEdge: ViewModifier {
    @Environment(\.toEdge) private var toEdge
    func body(content: Content) -> some View { content.offset(x: toEdge) }
}
private struct RowLight: ViewModifier {
    let now: Bool, hover: Bool, list: Namespace.ID, radius: CGFloat
    @Environment(\.toEdge) private var toEdge
    func body(content: Content) -> some View {
        content.background {
            ZStack {
                if now { RoundedRectangle(cornerRadius: radius).fill(.white.opacity(0.13)).matchedGeometryEffect(id: "now", in: list) }
                RoundedRectangle(cornerRadius: radius).fill(.white.opacity(hover ? 0.05 : 0))
            }
            .padding(.trailing, -toEdge)
        }
        .contentShape(.rect)
    }
}

struct TrackRow: View {
    @Environment(Player.self) private var player
    let item: CatalogItem
    /// Songs of an album have numbers, because they share one cover.
    var number: Int?
    let light: Color
    let list: Namespace.ID
    @State private var hover = false
    var body: some View {
        let now = player.plays(item), playing = player.isPlaying && player.picked.isEmpty
        Button { item.play.isEmpty ? player.open(item) : player.press(item) } label: {
            HStack(spacing: 14) {
                ZStack {
                    if let number {
                        if now { PlayingBars(color: light, playing: playing).transition(.scale(scale: 0.4).combined(with: .opacity)) }
                        else if hover { Image(systemName: "play.fill") } else { Text("\(number)").monospacedDigit().foregroundStyle(.white.opacity(0.55)) }
                    } else {
                        RowArt(item: item, size: CGSize(width: 46, height: 46), radius: 7, now: now, playing: playing, hover: hover, light: light)
                    }
                }
                .frame(width: 46)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Glide(Text(item.title).fontWeight(now ? .bold : .medium).foregroundStyle(now ? light : .white), pointed: hover)
                        if item.play.isEmpty { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(hover ? 0.8 : 0.45)).offset(x: hover ? 2 : 0) }
                    }
                    if !item.subtitle.isEmpty { Glide(Text(item.subtitle).font(.callout).foregroundStyle(.white.opacity(now ? 0.8 : 0.62)), pointed: hover) }
                }
                Spacer(minLength: 12)
                Group {
                    if hover, player.canSave(item) {
                        Button("Save to Playlist", systemImage: "plus") { player.save(item) }.buttonStyle(IconStyle(reach: 32)).foregroundStyle(.white.opacity(0.8)).help("Save to Playlist").transition(.opacity)
                    }
                    Text(item.length).monospacedDigit().foregroundStyle(.white.opacity(now ? 0.8 : 0.55))
                }
                .atEdge()
            }
            .padding(.horizontal, 12).frame(height: 58).row(now: now, hover: hover, in: list)
        }
        .buttonStyle(PressStyle(depth: 0.985)).onHover { h in withAnimation(.smooth(duration: 0.15)) { hover = h } }
        .contextMenu { ItemMenu(item: item) }
    }
}

struct EpisodeRow: View {
    @Environment(Player.self) private var player
    let item: CatalogItem, light: Color
    let list: Namespace.ID
    @State private var hover = false
    var body: some View {
        let now = player.plays(item), playing = player.isPlaying && player.picked.isEmpty
        Button { player.press(item) } label: {
            HStack(spacing: 18) {
                RowArt(item: item, size: CGSize(width: 142, height: 80), radius: 10, now: now, playing: playing, hover: hover, light: light)
                    .overlay(alignment: .bottom) {
                        if item.played > 0 { Capsule().fill(.white.opacity(0.3)).overlay(alignment: .leading) { GeometryReader { Capsule().fill(light).frame(width: $0.size.width * min(item.played, 100) / 100) } }.frame(height: 3).padding(7) }
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 14, weight: now ? .bold : .semibold)).foregroundStyle(now ? light : .white).lineLimit(2)
                    if !item.about.isEmpty { Text(item.about).font(.callout).foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
                    Text(item.subtitle).font(.callout).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
                Spacer(minLength: 12)
                Group {
                    if hover, player.canSave(item) {
                        Button("Save to Playlist", systemImage: "plus") { player.save(item) }.buttonStyle(IconStyle(reach: 32)).foregroundStyle(.white.opacity(0.8)).help("Save to Playlist").transition(.opacity)
                    }
                    Text(item.length).monospacedDigit().foregroundStyle(.white.opacity(0.55)).fixedSize()
                }
                .atEdge()
            }
            .multilineTextAlignment(.leading).padding(12).row(now: now, hover: hover, in: list, radius: 16)
        }
        .buttonStyle(PressStyle(depth: 0.985)).onHover { h in withAnimation(.smooth(duration: 0.15)) { hover = h } }
        .contextMenu { ItemMenu(item: item) }
    }
}

struct ItemMenu: View {
    @Environment(Player.self) private var player
    let item: CatalogItem
    var body: some View {
        if !item.play.isEmpty { Button("Play") { player.start(item) } }
        if player.canSave(item) { Button("Save to Playlist…") { player.save(item) } }
        if !item.own.isEmpty { Button("Delete Playlist…", role: .destructive) { player.deletion = .init(id: item.own, title: item.title) } }
        if !item.open.isEmpty { Button("View Details") { player.open(item) } }
    }
}

struct Card: View {
    @Environment(Player.self) private var player
    let item: CatalogItem
    var fills = false
    @State private var hover = false
    var body: some View {
        let width: CGFloat? = fills ? nil : item.wide ? 280 : 172
        Button { item.open.isEmpty ? player.start(item) : player.open(item) } label: {
            VStack(alignment: item.round ? .center : .leading, spacing: 3) {
                ItemArt(item: item, radius: 14).frame(width: width)
                    .overlay(alignment: .bottomTrailing) {
                        if hover, !item.play.isEmpty {
                            Button("Play", systemImage: "play.fill") { player.start(item) }.buttonStyle(IconStyle(reach: 38))
                                .foregroundStyle(.black).frame(width: 38, height: 38).background(.white, in: .circle).padding(10).transition(.opacity)
                        }
                    }
                    .padding(.bottom, 6)
                Glide(Text(item.title).fontWeight(.medium), pointed: hover)
                Glide(Text(item.subtitle).font(.callout).foregroundStyle(.white.opacity(0.62)), pointed: hover)
            }
            .frame(width: width, alignment: item.round ? .center : .leading).frame(maxWidth: fills ? .infinity : nil, alignment: item.round ? .center : .leading).contentShape(.rect)
        }
        .buttonStyle(PressStyle(depth: 0.97)).onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu { ItemMenu(item: item) }
    }
}

private extension AnyTransition {
    /// Songs with a new place fade in one after the other. The one that plays waits until the others have made room.
    static func dealt(_ n: Int) -> AnyTransition {
        .asymmetric(insertion: .opacity.animation(.smooth(duration: 0.3).delay(n == 0 ? 0.24 : 0.12 + 0.02 * Double(min(abs(n), 12)))), removal: .opacity.animation(.smooth(duration: 0.12)))
    }
}
private struct QueueRow: View {
    @Environment(Player.self) private var player
    let item: CatalogItem, now: Bool, list: Namespace.ID
    @State private var hover = false
    var body: some View {
        let light = player.palette.lit
        Button { player.playQueue(item) } label: {
            HStack(spacing: 12) {
                RowArt(item: item, size: CGSize(width: 40, height: 40), radius: 6, now: now, playing: player.isPlaying && player.picked.isEmpty, hover: hover, light: light)
                VStack(alignment: .leading, spacing: 1) {
                    Glide(Text(item.title).fontWeight(now ? .bold : .medium).foregroundStyle(now ? light : .white), pointed: hover)
                    Glide(Text(item.subtitle).font(.callout).foregroundStyle(.white.opacity(now ? 0.8 : 0.62)), pointed: hover)
                }
                Spacer(minLength: 6)
                Text(item.length).font(.callout).monospacedDigit().foregroundStyle(.white.opacity(now ? 0.8 : 0.55))
            }
            .padding(.horizontal, 12).frame(height: 54).row(now: now, hover: hover, in: list)   // the panel counts on this height
        }
        .buttonStyle(PressStyle(depth: 0.98)).onHover { h in withAnimation(.smooth(duration: 0.15)) { hover = h } }
        .contextMenu { if player.canSave(item) { Button("Save to Playlist…") { player.save(item) } } }
    }
}

/// Empty rows while Up Next loads, so nothing moves when the songs come.
private struct QueueSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<10, id: \.self) { i in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().frame(width: [132, 96, 154, 118, 142][i % 5], height: 9)
                        Capsule().frame(width: [84, 110, 70, 98, 62][i % 5], height: 8).opacity(0.6)
                    }
                    Spacer(minLength: 6)
                    Capsule().frame(width: 26, height: 8).opacity(0.6)
                }
                .padding(.horizontal, 12).frame(height: 54)
            }
        }
        .foregroundStyle(.white.opacity(0.13)).padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).clipped()
        .opacity(dim ? 0.5 : 1).animation(reduceMotion ? nil : .easeInOut(duration: 0.95).repeatForever(), value: dim)
        .onAppear { dim = true }.accessibilityElement().accessibilityLabel("Loading what plays next")
    }
}

private struct ListFinder: NSViewRepresentable {
    let found: (NSScrollView?) -> Void
    func makeNSView(context: Context) -> NSView { let v = NSView(); Task { found(v.enclosingScrollView) }; return v }
    func updateNSView(_ v: NSView, context: Context) {}
}
private extension NSScrollView {
    /// SwiftUI moves a list in a fifth of a second and stops at once. This slows down.
    func glide(to y: CGFloat) {
        let end = max(0, (documentView?.frame.height ?? 0) - contentView.bounds.height), to = NSPoint(x: 0, y: min(max(y, 0), end))
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { contentView.scroll(to: to); return reflectScrolledClipView(contentView) }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.55; c.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
            contentView.animator().setBoundsOrigin(to)
        } completionHandler: { Task { @MainActor in self.reflectScrolledClipView(self.contentView) } }
    }
}

struct QueuePanel: View {
    @Environment(Player.self) private var player
    @Namespace private var list
    @State private var sight = Sight()
    private final class Sight { var seen = CGRect.zero, settles = ContinuousClock.now; weak var list: NSScrollView? }   // the part of the list on screen
    private static let edge: CGFloat = 12, row: CGFloat = 54, first = UnitPoint(x: 0.5, y: 0.02)
    var body: some View {
        let now = player.queue.firstIndex { $0.id == player.inQueue }, first = now.map { player.queue[$0].item.id } ?? 0
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Up Next").font(.title3.bold())
                Spacer()
                Button("Close", systemImage: "xmark") { player.toggleQueue() }.buttonStyle(IconStyle(reach: 32)).foregroundStyle(.white.opacity(0.6)).padding(-10.5)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
            ZStack {
                if player.queueWaits { QueueSkeleton().transition(.opacity) } else if player.queue.isEmpty {
                    Text("Nothing in Up Next yet").foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(player.queue) { row in
                                    QueueRow(item: row.item, now: row.id == player.inQueue, list: list).transition(.dealt(row.item.id - first))
                                }
                            }
                            .padding(.horizontal, 8).padding(.vertical, Self.edge).background { ListFinder { sight.list = $0 } }
                        }
                        .scrollIndicators(.never)
                        .onScrollGeometryChange(for: CGRect.self) { $0.visibleRect } action: { sight.seen = $1 }
                        .onAppear { proxy.scrollTo(player.inQueue, anchor: Self.first) }
                        // When YouTube moves the song up, the rows take their places first, and then the list goes after it.
                        .onChange(of: player.queue.map(\.id)) { sight.settles = .now + .seconds(0.2) }
                        .task(id: now) {
                            try? await Task.sleep(until: max(sight.settles, .now + .milliseconds(30)))
                            guard !Task.isCancelled, let now else { return }
                            // The list moves only when the song that is playing is out of view.
                            let top = Self.edge + Self.row * CGFloat(now)
                            if top < sight.seen.minY || top + Self.row > sight.seen.maxY { sight.list?.glide(to: top - Self.edge) }
                        }
                    }
                    .mask { VStack(spacing: 0) { fade(.bottom); Rectangle(); fade(.top) } }.padding(.bottom, 8)
                    .transition(.opacity)
                }
            }
        }
        .frame(width: SongLayout.queue - Dock.side).glassEffect(.regular, in: .rect(cornerRadius: 24))
        .task(id: player.videoID) { player.refreshQueue() }
        .task(id: player.queue.map(\.song)) { for r in player.queue where !Task.isCancelled { await ImageLoader.load(r.item.art, .row) } }   // before you scroll to them
    }
    private func fade(_ from: UnitPoint) -> some View { LinearGradient(colors: [.black, .clear], startPoint: from, endPoint: from == .top ? .bottom : .top).frame(height: Self.edge) }
}
