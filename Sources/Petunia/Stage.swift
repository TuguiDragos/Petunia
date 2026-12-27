import SwiftUI
import WebKit

extension EnvironmentValues {
    @Entry var coverSpots: CoverSpots?
    /// The cover is flying, so neither the player nor the screen of the song shows it.
    @Entry var coverFlying = false
    /// The player is on screen.
    @Entry var docked = false
    /// The room at the sides of a page. In full screen it is enough for the menu on the left.
    @Entry var margin: CGFloat = 48
    /// How far the right edge of a list still has to go while Up Next opens or closes.
    @Entry var toEdge: CGFloat = 0
}
enum CoverSpot {
    case dock, song, clip, deck
    init(_ mode: Mode) { self = mode == .video ? .clip : mode.isStage ? .song : .dock }
}
/// Knows where the cover is in the player, on the screen of the song and in Discover, and where the clip is.
@MainActor final class CoverSpots {
    /// `lift` is how high the cover stands, from 0 on the record to 1 on the screen of the song.
    struct Cover: Equatable { var rect: CGRect, radius: CGFloat, lift = 0.0 }
    private(set) var known: [CoverSpot: (cover: Cover, view: UUID)] = [:]
    var heading: (place: CoverSpot, moved: () -> Void)?
    func tell(_ spot: CoverSpot, _ cover: Cover, _ view: UUID) {
        let moved = known[spot]?.cover != cover
        known[spot] = (cover, view)
        if moved, heading?.place == spot { heading?.moved() }
    }
    func forget(_ spot: CoverSpot, _ view: UUID) { if known[spot]?.view == view { known[spot] = nil } }   // a view that leaves must not clear the place of a newer one
    weak var disc: DiscView?
}

/// The cover while it flies. It goes from round on the record to square on the screen of the song.
@Animatable private struct FlyingCover: View {
    @AnimatableIgnored let art: Artwork
    var x: Double, y: Double, width: Double, height: Double, round: Double, lift: Double
    var body: some View {
        let side = min(width, height)
        ArtworkView(art: art, radius: 0, ratio: max(width, 1) / max(height, 1)).animation(.smooth(duration: 0.45), value: art).frame(width: max(width, 0), height: max(height, 0)).clipShape(.rect(cornerRadius: side * min(max(round, 0), 0.5), style: round > 0.4 ? .circular : .continuous))
            .shadow(color: .black.opacity(0.45 * min(max(lift, 0), 1)), radius: 36 * max(lift, 0), y: 20 * max(lift, 0)).position(x: x, y: y)
    }
}

/// The page keeps its own size. It is only scaled and cut to the frame.
@Animatable private struct Framing: ViewModifier {
    @AnimatableIgnored let page: CGSize
    var x: Double, y: Double, width: Double, height: Double, corner: Double
    func body(content: Content) -> some View {
        let scale = max(width / page.width, height / page.height, 0.001)
        content.frame(width: page.width, height: page.height).scaleEffect(scale).frame(width: max(width, 0), height: max(height, 0))
            .clipShape(.rect(cornerRadius: corner)).position(x: x, y: y)   // on macOS 27, corners cut before the scaling are see-through
    }
}

private struct CoverPlace: ViewModifier {
    let spot: CoverSpot
    let radius: CGFloat
    @State private var id = UUID()
    @Environment(\.coverSpots) private var spots
    @Environment(\.coverFlying) private var flying
    func body(content: Content) -> some View {
        // Behind a flying cover nothing fades, or the last cover would still be there when it lands.
        content.transaction { if flying { $0.animation = nil } }.opacity(flying ? 0 : 1).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if $0.width > 1 { spots?.tell(spot, .init(rect: $0, radius: radius, lift: spot == .song ? 1 : spot == .deck ? 0.7 : 0), id) } }
            .onDisappear { spots?.forget(spot, id) }
    }
}
/// The content of a page. When Up Next opens, only its right edge moves, like the player below.
struct Column: Layout {
    let margin: CGFloat
    var most: CGFloat = 1040
    var taken: CGFloat
    /// The width of the whole page, with its scroll bar. The bar comes and goes, and the content must not move with it.
    var room: CGFloat?
    var animatableData: CGFloat { get { taken } set { taken = newValue } }
    /// How much narrower the content gets in a page this wide.
    func loss(_ width: CGFloat) -> CGFloat { max(min(width - 2 * margin, most), 0) - edges(width).width }
    private func edges(_ width: CGFloat) -> (left: CGFloat, width: CGFloat) {
        let whole = max(min(width - 2 * margin, most), 0), left = (width - whole) / 2
        return (left, max(min(whole, width - taken - 48 - left), 0))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? most
        return CGSize(width: width, height: subviews.first?.sizeThatFits(.init(width: edges(room ?? width).width, height: proposal.height)).height ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let e = edges(room ?? bounds.width)
        subviews.first?.place(at: CGPoint(x: bounds.minX + e.left, y: bounds.minY), proposal: .init(width: e.width, height: proposal.height))
    }
}
extension View {
    /// Keeps something in the middle when Up Next opens.
    func besideQueue(_ open: Bool) -> some View { padding(.trailing, open ? Dock.queue : 0) }
    /// The shadow of a simple shape. A shadow made from the picture would be drawn again for every frame.
    func castsShadow(radius: CGFloat, _ strength: Double = 0.45, blur: CGFloat = 36, y: CGFloat = 20) -> some View {
        background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.black.shadow(.drop(color: .black.opacity(strength), radius: blur, y: y))) }
    }
    func coverSpot(_ spot: CoverSpot, radius: CGFloat) -> some View { modifier(CoverPlace(spot: spot, radius: radius)) }
}

struct StageView: View {
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spots = CoverSpots()
    @State private var flight: CoverSpots.Cover?
    @State private var flights = 0
    @State private var legs = 0   // how many parts of this flight are still moving
    @State private var veil = 1.0   // how much the cover hides the clip under it
    @State private var overDock = false   // above the player only when it flies to or from the record
    @State private var docked = false
    @State private var inClip = false
    @State private var alone = false   // nobody has moved for two seconds, so only the song is left
    @State private var clicked = false   // a click brought the controls back
    @State private var full = false
    @State private var filled = false
    @State private var barless = false
    @State private var screen = CGSize(width: 1920, height: 1080)
    @State private var stillness: Task<Void, Never>?
    @State private var adCard = false
    @State private var adShown = 0.0
    @State private var adMode = Mode.discover   // the screen that the card has its place for
    @State private var clipShown = 1.0
    @State private var carried: NSImage?   // a picture that moves between the clip and the card while the page gets ready
    @State private var asCard = 0.0   // 0 in the place of the clip, 1 in the card
    @State private var turns = 0
    @State private var covered = false
    @State private var started = ContinuousClock.now

    var body: some View {
        @Bindable var player = player
        let mode = player.mode
        everything
            .onChange(of: mode) { old, new in
                var still = Transaction(); still.disablesAnimations = true   // the cover and the clip start from the same place
                withTransaction(still) { fly(from: spot(old), to: spot(new)) }
            }
            .background { WindowChrome(hidden: alone || full, full: $full, filled: $filled, barless: $barless, screen: $screen); CoverInTheDock(); Keys(used: { wake(clicked: $0) }, leave: stepBack).ignoresSafeArea() }
            .onChange(of: "\(mode) \(player.isAd) \(full) \(player.showQueue) \(player.trouble != nil)") { wake() }
            // A clip that loads has its own circle. The controls would only push it out of its place.
            .onChange(of: player.waits) { if mode != .video || !alone { wake() } }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didSendActionNotification)) { _ in wake() }
            .task(id: player.isPlaying) {   // the short pause between two songs does not bring the controls back
                if player.isPlaying { if !alone { wake() } } else {
                    try? await Task.sleep(for: .seconds(1.5))
                    if !Task.isCancelled, !player.clipLate { wake() }
                }
            }
            .onChange(of: mode) {
                if mode != .video { full = false }
            }
            .task(id: mode.isStage) {
                covered = false
                try? await Task.sleep(for: .seconds(0.7))
                if !Task.isCancelled { covered = mode.isStage }
            }
            .onChange(of: mode == .video && !player.isAd && player.visible && !player.minimized && !full, initial: true) { player.light($1) }
            .onChange(of: player.isAd, initial: true) { ad(player.isAd) }
            .onChange(of: player.adPlaced) { if player.adPlaced { showAd() } }
            .onChange(of: player.clipReturns) { showClip() }
            .onChange(of: player.reloads) { if !player.isAd { withAnimation(.smooth(duration: 0.2)) { clipShown = 0 }; showSoon() } }
            .onChange(of: AdCard.place(mode)) {
                guard player.isAd else { return }
                carried = nil
                withAnimation(.smooth(duration: 0.14)) { adShown = 0 } completion: { if player.isAd { atOnce { adMode = player.mode }; player.placeAd(); wait() } }
            }
            .frame(minWidth: 1210, minHeight: 788 - 52)   // the size of the window without the toolbar
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in
                player.visible = NSApp.windows.contains { $0.frame.width > 200 && $0.isVisible && $0.occlusionState.contains(.visible) }
            }
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar {
                if player.top != nil {
                    ToolbarItem(placement: .navigation) { Button("Back", systemImage: "chevron.left") { player.back() } }
                }
                ToolbarItem(placement: .principal) { NavigationBar().offset(y: barless ? -64 : 0).animation(barless ? .smooth(duration: 0.24) : .spring(duration: 0.55, bounce: 0.16).delay(0.05), value: barless) }.sharedBackgroundVisibility(.hidden)
            }
            .toolbarVisibility(barless ? .hidden : .automatic, for: .windowToolbar)
            // With something open over the window, you could not quit, and an update would not install.
            .sheet(item: $player.login) { s in LoginSheet(session: s) { player.login = nil }.presentationPreventsAppTermination(false) }
            .sheet(item: $player.saving) { SavePanel(saving: $0).presentationPreventsAppTermination(false) }
            .confirmationDialog("Delete “\(player.deletion?.title ?? "")”?", isPresented: Binding { player.deletion != nil } set: { if !$0 { player.deletion = nil } }, presenting: player.deletion) { d in
                Button("Delete Playlist", role: .destructive) { player.delete(d) }
            } message: { _ in Text("It will be deleted from your YouTube Music account for good.") }
            .troubles(of: player)
            .alert("The playlist was not deleted", isPresented: $player.deletionFailed) {} message: { Text("YouTube Music did not accept the change. Check your connection and try again.") }
            .dialogPreventsAppTermination(false)
            .preferredColorScheme(.dark)
    }

    private var everything: some View {
        layers
            .overlay(alignment: .trailing) {
                ZStack { if player.queueTakesRoom || player.queueOpen {
                    QueuePanel().offset(x: player.queueOpen ? 0 : SongLayout.queue).opacity(player.queueOpen ? 1 : 0).padding(.trailing, Dock.side).padding(.top, filled ? Dock.foot : 16).padding(.bottom, Dock.foot).ignoresSafeArea(edges: filled ? .vertical : .bottom)
                        // After a click it waits, or the song would slip from under the mouse.
                        .offset(y: alone && !filled ? -SongLayout.rise : 0).animation(alone ? .smooth(duration: 0.7) : .smooth(duration: 0.45).delay(clicked ? 0.3 : 0), value: alone)
                        .transition(.asymmetric(insertion: .identity, removal: .move(edge: .trailing).combined(with: .opacity))) } }
                    .task(id: player.queueTakesRoom) { await player.moveQueue() }
            }
            .overlay(alignment: .bottom) {
                ZStack { if docked { Dock(full: $full).ignoresSafeArea().goes(alone, clicked: clicked).transition(.offset(y: reduceMotion ? 0 : 110).combined(with: .opacity)) } }
                    .animation(.rise, value: docked)
                    .task(id: player.hasTrack) {
                        let end = ContinuousClock.now + .seconds(1)
                        while player.hasTrack, !player.dressed, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(30)); if Task.isCancelled { return } }
                        docked = player.hasTrack
                    }
            }
            .overlay { if overDock { flyingCover } }
            .overlay(alignment: .leading) { sideMenu }
            .overlay(alignment: .topLeading) { wayBack }
            .environment(\.margin, filled ? 20 + SideMenu.width(player.preferences.menuOpen) + 28 : 48)
            .environment(\.coverFlying, flight != nil)
            .environment(\.docked, docked)
            .environment(\.coverSpots, spots)
    }

    @ViewBuilder private var flyingCover: some View {
        if let f = flight {
            GeometryReader { g in
                let o = g.frame(in: .global).origin
                FlyingCover(art: player.art, x: f.rect.midX - o.x, y: f.rect.midY - o.y, width: f.rect.width, height: f.rect.height, round: f.radius / min(f.rect.width, f.rect.height), lift: f.lift).opacity(veil)
            }
            .ignoresSafeArea().allowsHitTesting(false).transition(.identity)
        }
    }

    private var layers: some View {
        let mode = player.mode, up = mode.isStage
        return ZStack {
            Backdrop(palette: player.palette, moving: false).ignoresSafeArea().zIndex(-2)
            Color.black.opacity(full && !player.isAd ? 1 : 0).ignoresSafeArea().zIndex(-1.2)
            if mode == .video {
                GeometryReader { g in ClipLight(clip: player.isAd ? AdCard.frame(mode, in: g.size) : ClipFrame(g.size, aspect: player.videoAspect, full: false, queue: player.queueOpen, alone: alone).framed, resting: player.isAd) }
                    .ignoresSafeArea().transition(.opacity).zIndex(-1.5)
            }
            // Hides the page, or it would show through when you change screens.
            if !player.showsPage, !(adCard && mode == .video) {
                Backdrop(palette: player.palette, moving: false).background(.black).ignoresSafeArea().zIndex(-0.5)
                    .transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.3)), removal: .identity))
            }
            // The screens of the song fade in over the catalog, which stays as you left it.
            Resting(rests: up && covered) { catalog(player.place) }.environment(\.covered, up).allowsHitTesting(!up).accessibilityHidden(up)
                .animation(mode == .video || inClip ? .smooth(duration: 0.3) : .linear(duration: 0.01).delay(up ? 0.5 : 0)) { $0.opacity(up ? 0 : 1) }
            if up, mode != .video {
                Backdrop(palette: player.palette, moving: player.isPlaying).background(.black).ignoresSafeArea()
                    .transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.32)), removal: .opacity.animation(.smooth(duration: 0.34).delay(0.1)))).zIndex(0.5)
            }
            if up { song(mode).ignoresSafeArea().transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.38).delay(0.26)), removal: .opacity.animation(.smooth(duration: 0.18)))).zIndex(0.6) }
            carriage
            page
            if !overDock { flyingCover.zIndex(0.58) }
        }
    }

    /// The page plays the sound and stays hidden. Only clips and ads are shown.
    @ViewBuilder private var page: some View {
        if let e = player.engine {
            GeometryReader { g in
                let clip = ClipFrame(g.size, screen: screen, aspect: player.videoAspect, full: full, queue: player.queueOpen, alone: alone), card = AdCard.frame(adMode, in: g.size)
                let framed = inClip && !adCard, o = g.frame(in: .global).origin, flying = framed ? flight : nil
                let r = flying.map { $0.rect.offsetBy(dx: -o.x, dy: -o.y) } ?? (adCard ? card : framed ? clip.shown : CGRect(origin: .zero, size: clip.page))
                let scale = adCard && carried == nil ? 0.9 + 0.1 * adShown : 1
                WebView(e.page).webViewContentBackground(.hidden).opacity(adCard ? adShown : framed ? clipShown : 1)
                    .modifier(Framing(page: adCard ? card.size : clip.page, x: r.midX, y: r.midY, width: r.width, height: r.height, corner: adCard ? AdCard.corner : flying?.radius ?? (framed && !full ? ClipFrame.corner : 0)))
                    .scaleEffect(scale, anchor: UnitPoint(x: r.midX / max(g.size.width, 1), y: r.midY / max(g.size.height, 1)))
                    .background { if adCard { AdCard.shadow.frame(width: r.width, height: r.height).opacity(adShown).scaleEffect(scale).position(x: r.midX, y: r.midY) } }
            }
            .transaction(value: adCard) { $0.animation = nil }   // it goes into the card at once, before it can be seen
            .ignoresSafeArea().opacity(player.minimized ? 0 : 1).zIndex(adCard ? 2 : inClip ? 0.55 : -1)
            .allowsHitTesting(player.isAd).accessibilityHidden(!player.isAd)   // clicks on the clip go to the app, clicks on an ad go to the page
        }
    }

    @ViewBuilder private var sideMenu: some View {
        if filled, !player.mode.isStage {
            SideMenu()
                .overlay(alignment: .topLeading) {
                    if player.top != nil {
                        RoundButton(title: "Back", symbol: "chevron.left") { player.back() }.offset(x: 2, y: -56).transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
                .padding(.leading, 20).ignoresSafeArea()
                .transition(.asymmetric(insertion: .offset(x: -190).animation(.spring(duration: 0.6, bounce: 0.18).delay(0.3)), removal: .offset(x: -190).animation(.smooth(duration: 0.28))))
        }
    }

    @ViewBuilder private var wayBack: some View {
        if filled, player.mode.isStage, !full {
            RoundButton(title: player.wayBack, symbol: "chevron.down") { player.lower() }.padding(24).ignoresSafeArea()
                .goes(alone, clicked: clicked)
                .transition(.asymmetric(insertion: .scale(scale: 0.5).combined(with: .opacity).animation(.spring(duration: 0.45, bounce: 0.25).delay(0.3)), removal: .opacity.animation(.smooth(duration: 0.14))))
        }
    }
    /// Esc first makes the clip smaller, then leaves full screen.
    private func stepBack() {
        if full { withAnimation(.smooth(duration: 0.5)) { full = false } } else { NSApp.windows.first { $0.styleMask.contains(.fullScreen) }?.toggleFullScreen(nil) }
    }

    /// The cover flies from one place to the other, with the clip under it. If you go back while it flies, it turns around from where it is.
    private func spot(_ mode: Mode) -> CoverSpot { mode == .discover && player.carded ? .deck : CoverSpot(mode) }
    private func fly(from start: CoverSpot, to place: CoverSpot) {
        guard start != place else { return }
        let from = spots.known[start]?.cover
        flights += 1; spots.heading = nil
        let back = flight != nil && inClip, clip = start == .clip || place == .clip
        if place == .clip {
            inClip = true
            if !player.isAd, !back { clipShown = 0; showSoon() }
        }
        guard !reduceMotion, !player.art.isEmpty, !(clip && player.isAd), let from = flight ?? from else { return land(on: place) }
        if flight == nil { veil = start == .clip ? 0 : 1; overDock = start == .dock || place == .dock }
        if start == .dock { spots.disc?.bare = true }   // or the record would keep a second copy of the cover
        flight = from; legs = place == .clip ? 2 : 1
        Task { [flights] in
            // The new place shows up with this change. On a busy Mac that can take a moment, so the cover waits.
            let end = ContinuousClock.now + .seconds(1)
            while spots.known[place] == nil, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(8)) }
            guard flights == self.flights else { return }
            guard let to = spots.known[place]?.cover else { return land(on: place) }
            withAnimation(Player.sheet) { flight = to } completion: { arrive(flights, at: place) }
            spots.heading = (place, { follow(to: place) })
            if place != .clip { withAnimation(.smooth(duration: 0.24)) { veil = 1 } } else if back { unveil() }
        }
    }
    /// When the place moves during the flight, the cover follows it and still lands once.
    private func follow(to place: CoverSpot) {
        guard let to = spots.known[place]?.cover else { return }
        if place == .clip { return withAnimation(Player.sheet) { flight = to } }
        flights += 1
        withAnimation(Player.sheet) { flight = to } completion: { [flights] in arrive(flights, at: place) }
    }
    private func arrive(_ flight: Int, at place: CoverSpot) {
        guard flight == flights else { return }
        legs -= 1
        if legs == 0 { land(on: place) }
    }
    private func land(on place: CoverSpot) { spots.heading = nil; flight = nil; legs = 0; veil = 1; inClip = place == .clip }
    private func unveil() { withAnimation(.smooth(duration: 0.32)) { veil = 0 } completion: { [flights] in arrive(flights, at: .clip) } }

    /// Between the clip and an ad, the last picture moves from one to the other, so there is no gap.
    @ViewBuilder private var carriage: some View {
        if let carried {
            GeometryReader { g in
                let from = ClipFrame(g.size, aspect: player.videoAspect, full: full, queue: player.queueOpen, alone: alone).shown, to = AdCard.frame(.video, in: g.size)
                let r = asCard == 1 ? to : from
                VStack(spacing: 0) {
                    Image(nsImage: carried).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity)
                    Color.clear.frame(height: AdCard.strip * asCard)
                }
                .background(.black).frame(width: r.width, height: r.height).clipShape(.rect(cornerRadius: asCard == 1 ? AdCard.corner : full ? 0 : ClipFrame.corner))
                .position(x: r.midX, y: r.midY)
            }
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true).transition(.identity).zIndex(adCard ? 1.9 : -1.1)
        }
    }

    /// Over a clip, the card grows out of it and back into it. Anywhere else it fades. The page goes back only after the card is gone.
    private func ad(_ on: Bool) {
        if on {
            guard !adCard else { return player.adPlaced ? showAd() : wait() }
            // Nothing may cover an ad, not even a picture on its way to the clip. Next to the card it flies on.
            if flight != nil, player.mode == .video { flights += 1; land(on: .clip) }
            atOnce { clipShown = 1; adShown = 0; adMode = player.mode; adCard = true; carry(to: 1) }
            if player.adPlaced { showAd() } else { wait() }
        } else if adCard, player.mode == .video, player.still != nil {
            atOnce { adCard = false; clipShown = 0; adShown = 0; carry(to: 0) }
            player.clearAd()
            showSoon()
        } else if adCard {
            withAnimation(.smooth(duration: 0.35)) { adShown = 0 } completion: {
                guard !player.isAd else { return }
                adCard = false; player.clearAd()
            }
        }
    }

    /// The page is replaced by its last picture. If it faded, you would see both.
    private func atOnce(_ change: () -> Void) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t, change)
    }
    private func carry(to place: Double) {
        turns += 1
        carried = player.mode == .video && !reduceMotion ? player.still : nil
        guard carried != nil else { return }
        started = .now
        asCard = 1 - place
        Task { withAnimation(.spring(duration: 0.5, bounce: 0.06)) { asCard = place } }
    }
    private func reveal(_ show: @escaping () -> Void) {
        guard carried != nil else { return withAnimation(.smooth(duration: 0.28), show) }
        Task { [turns] in
            try? await Task.sleep(until: started + .seconds(0.26))
            guard turns == self.turns else { return }
            withAnimation(.smooth(duration: 0.3)) { show() } completion: { if turns == self.turns { carried = nil } }
        }
    }
    private func showClip() {
        player.clipIsHere()
        guard clipShown == 0, !adCard else { return }
        if flight != nil, inClip { clipShown = 1; unveil() } else { reveal { clipShown = 1 } }
    }
    private func showSoon() {
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            while player.mode == .video, !player.isAd, !player.pictured { try? await Task.sleep(for: .milliseconds(100)) }   // never shows an empty page
            showClip()
        }
    }
    private func showAd() {
        if carried == nil { withAnimation(.spring(duration: 0.55, bounce: 0.18)) { adShown = 1 } } else { reveal { adShown = 1 } }
    }
    /// An ad never stays hidden. If its picture is slow, the card shows without it.
    private func wait() {
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if player.isAd, adShown == 0 { showAd() }
        }
    }

    /// Any movement brings the controls back, and so does a song that waits. They leave after two seconds, unless a button is held or a menu is open.
    private func wake(clicked now: Bool = false) {
        if now { NSCursor.setHiddenUntilMouseMoves(false) }   // a click without a movement brings it back too
        if alone { clicked = now; withAnimation(.smooth(duration: 0.45)) { alone = false } }
        stillness?.cancel()
        guard player.mode.isStage, player.isPlaying, !player.isAd, !player.waits else { return }
        stillness = Task {
            repeat { try? await Task.sleep(for: .seconds(2)) } while !Task.isCancelled && (NSEvent.pressedMouseButtons != 0 || RunLoop.main.currentMode == .eventTracking)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.7)) { alone = true }
            let under = NSApp.window(withWindowNumber: NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0))
            if NSApp.isActive, under?.isMainWindow == true, !player.queueOpen { NSCursor.setHiddenUntilMouseMoves(true) }   // not over a sheet or another app
        }
    }

    @ViewBuilder private func catalog(_ place: Mode) -> some View {
        let top = player.stacks[place]?.last, here = place == .discover && top == nil
        // It stays under the other pages, so you find it as you left it.
        ZStack { DiscoverView().id(player.arrivals).transition(.identity) }.environment(\.covered, player.mode.isStage || !here).allowsHitTesting(here).accessibilityHidden(!here).ignoresSafeArea()
            .opacity(here ? 1 : 0).animation(here ? .smooth(duration: 0.34).delay(0.07) : .smooth(duration: 0.09), value: here)
        Group {
            switch place {
            case .discover: EmptyView()
            case .search: cover { if player.needsConsent { Welcome() } else { SearchView() } }
            case .library: cover { if player.needsConsent { Welcome() } else { LibraryView() } }
            case .profile: ProfileView()
            case .settings: cover { SettingsView().besideQueue(player.queueOpen) }
            case .lyrics, .video: EmptyView()
            }
        }
        // The content under an open page is hidden, so it does not show through.
        .opacity(top == nil ? 1 : 0).animation(top == nil ? .smooth(duration: 0.3).delay(0.07) : .smooth(duration: 0.09), value: top == nil)
        .ignoresSafeArea().transition(.page(from: player.forward ? 32 : -32)).accessibilityHidden(top != nil)
        if let top { PageScreen(entry: top).id(top.id).ignoresSafeArea().transition(.page(from: 32)) }
    }

    private func song(_ mode: Mode) -> some View {
        ZStack {
            switch mode {
            case .video: if !player.isAd { VideoStage(full: full, alone: alone).transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.35).delay(0.3)), removal: .opacity.animation(.smooth(duration: 0.1)))) }
            default: SongStage(alone: alone, clicked: clicked).transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.35).delay(0.3)), removal: .opacity.animation(.smooth(duration: 0.12))))
            }
        }
    }

    private func cover<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        ZStack { Backdrop(palette: player.palette, moving: player.isPlaying); content() }
    }
}

/// Where an ad goes. It is always whole and visible, with Sponsored and Skip below it.
enum AdCard {
    static let strip: CGFloat = 74, corner: CGFloat = 20
    enum Place { case beside, middle, corner }
    static func place(_ mode: Mode) -> Place { mode == .lyrics ? .beside : mode == .video ? .middle : .corner }
    static func frame(_ mode: Mode, in size: CGSize) -> CGRect {
        func card(_ w: CGFloat) -> CGSize { CGSize(width: w, height: w * 9 / 16 + strip) }
        switch place(mode) {
        case .beside:
            let c = card(min(size.width - 516, 600))
            return CGRect(origin: CGPoint(x: 444, y: (size.height - 100 - c.height) / 2), size: c)
        case .middle:
            let c = card(min(size.width - 280, (size.height - 290) * 16 / 9, 820))
            return CGRect(origin: CGPoint(x: (size.width - c.width) / 2, y: 74 + (size.height - 224 - c.height) / 2), size: c)
        case .corner:
            let c = card(384)
            return CGRect(origin: CGPoint(x: size.width - c.width - 36, y: size.height - c.height - 150), size: c)
        }
    }
    static var shadow: some View { RoundedRectangle(cornerRadius: corner).fill(.black.opacity(0.6)).shadow(color: .black.opacity(0.5), radius: 28, y: 14) }
}

/// Keeps its size while the window changes, so nothing hidden is drawn again.
private struct Resting<Content: View>: View {
    let rests: Bool
    @ViewBuilder let content: () -> Content
    @State private var size = CGSize.zero
    var body: some View {
        ZStack { content() }.frame(width: rests && size != .zero ? size.width : nil, height: rests && size != .zero ? size.height : nil)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { if !rests { size = $0 } }
    }
}

private struct RoundButton: View {
    let title: String, symbol: String, action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).contentShape(.circle).glassEffect(.regular.interactive(), in: .circle) }
            .buttonStyle(PressStyle()).help(title).accessibilityLabel(title)
    }
}

struct PickSong: View {
    @Environment(Player.self) private var player
    var body: some View {
        if player.starting { Ring().transition(.ring) } else { choose }
    }
    private var choose: some View {
        VStack(spacing: 14) {
            Text("Pick a song").font(.system(size: 30, weight: .bold)).fontWidth(.expanded)
            Button("Go to Discover") { withAnimation(.smooth) { player.mode = .discover } }.buttonStyle(QuietStyle(height: 40))
        }
    }
}

/// Where things go on the screen of the song. The cover is on the left when lyrics or an ad are beside it, and in the middle otherwise.
struct SongLayout {
    static let queue: CGFloat = 376
    /// How far Up Next goes up, to the middle, when the toolbar is gone.
    static let rise = (52 + 16 - Dock.foot) / 2
    /// What the menus and the player take from the height.
    static let top: CGFloat = 60, foot: CGFloat = 130
    let card: CGRect, cover: CGFloat, beside: CGRect

    init(_ size: CGSize, hasCompany: Bool, queue: Bool) {
        let top = Self.top, height = size.height - top - Self.foot
        let middle = Dock.span(size.width, queue: queue).middle
        cover = hasCompany ? 300 : 430
        card = hasCompany ? CGRect(x: 72, y: top, width: cover, height: height) : CGRect(x: middle - 285, y: top, width: 570, height: height)
        beside = CGRect(x: 444, y: 0, width: (queue ? size.width - Self.queue - 28 : size.width - 72) - 444, height: size.height)
    }
}

/// Words wait until the cover has landed. When you go back and forth quickly, they would lie over it.
private struct Landed: ViewModifier {
    @Environment(\.coverFlying) private var flying
    @State private var away = false
    func body(content: Content) -> some View {
        // The cover takes off without an animation. The words need their own, or they would vanish at once.
        content.opacity(away ? 0 : 1).onChange(of: flying, initial: true) { was, _ in withAnimation(was == flying ? nil : .smooth(duration: flying ? 0.18 : 0.22)) { away = flying } }
    }
}

struct SongStage: View {
    @Environment(Player.self) private var player
    let alone: Bool, clicked: Bool
    var body: some View {
        if player.hasTrack {
            GeometryReader { g in
                let words = player.hasLyrics && player.lyricsShown && !player.isAd, hasCompany = words || player.isAd || player.settling
                let l = SongLayout(g.size, hasCompany: hasCompany, queue: player.queueOpen)
                ZStack {
                    // The lines start at the same place. Only their length changes, so nothing has to be measured again.
                    if words { lyrics(l.beside.width).frame(width: g.size.width - l.beside.minX, height: l.beside.height, alignment: .leading).offset(x: l.beside.minX).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        // After a click they wait, or the line would slip from under the mouse.
                        .animation(alone ? .smooth(duration: 0.7) : .smooth(duration: 0.45).delay(clicked ? 0.3 : 0), value: alone).modifier(Landed()).transition(.around) }
                    SongCard(cover: l.cover, centered: !hasCompany).frame(width: l.card.width, height: l.card.height).geometryGroup().position(x: l.card.midX, y: alone ? g.size.height / 2 : l.card.midY)
                }
            }
        } else {
            PickSong()
        }
    }

    @ViewBuilder private func lyrics(_ width: CGFloat) -> some View {
        if case .plain(let text) = player.lyricsState {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("These lyrics are not synced").font(.callout.weight(.medium)).foregroundStyle(.white.opacity(0.6))
                    Text(text).font(.system(size: 22, weight: .semibold)).lineSpacing(9).foregroundStyle(.white.opacity(0.9)).textSelection(.enabled)
                }
                .frame(width: width, alignment: .leading).id(width < 520).transition(.after).padding(.top, 110).padding(.bottom, 60)
            }
            .scrollIndicators(.never).padding(.bottom, alone ? 0 : 130)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0.07), .init(color: .black, location: 0.16), .init(color: .black, location: alone ? 0.84 : 0.74), .init(color: .clear, location: alone ? 0.93 : 0.86)], startPoint: .top, endPoint: .bottom))
        } else {
            Words(width: width, alone: alone)
        }
    }
}

/// On its own, so that nothing else is worked out again with every line.
private struct Words: View {
    @Environment(Player.self) private var player
    let width: CGFloat, alone: Bool
    var body: some View {
        ZStack {
            if !player.lyrics.isEmpty {
                LyricsColumn(lyrics: player.lyrics, sung: player.lineIndex, width: width, alone: alone)
                    .transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.3)), removal: .opacity.animation(.smooth(duration: 0.2))))
            }
        }
    }
}

/// The covers read nothing but the cover, each in a view of its own. When the names of the next song are drawn in the same moment, SwiftUI can miss it.
private struct SongCover: View {
    @Environment(Player.self) private var player
    @Environment(\.coverFlying) private var flying
    let side: CGFloat
    var body: some View { ArtworkView(art: player.art, radius: side * 0.047).animation(flying ? nil : .smooth(duration: 0.45), value: player.art) }
}
private struct CoverInTheDock: View {
    @Environment(Player.self) private var player
    var body: some View { DockCover(art: player.art) { player.minimized = $0 } }
}

struct SongCard: View {
    @Environment(Player.self) private var player
    let cover: CGFloat
    let centered: Bool
    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 0) {
            Button { player.lower() } label: { SongCover(side: cover).geometryGroup().frame(width: cover, height: cover).castsShadow(radius: cover * 0.047).coverSpot(.song, radius: cover * 0.047).contentShape(.rect) }
                .buttonStyle(PressStyle(depth: 0.97)).help(player.wayBack).accessibilityLabel(player.wayBack)
            // The names fade into their new place. If they moved with the cover, they would be cut on the way.
            ZStack(alignment: .top) { names.frame(maxWidth: .infinity, alignment: centered ? .center : .leading).id(centered).transition(.around) }.modifier(Landed())
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
    private var names: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 0) {
            Glide(Text(player.title).font(.system(size: 28, weight: .bold)).fontWidth(.expanded)).dissolves(into: player.title, centered ? .center : .leading).padding(.top, 26)
            Glide(Text(player.artist.isEmpty ? " " : player.artist).font(.title3).foregroundStyle(.white.opacity(0.7))).dissolves(into: player.artist, centered ? .center : .leading).padding(.top, 4)
                .overlay(alignment: .bottom) {
                    let note = centered && player.lyricsState == .instrumental
                    ZStack { if note { Text("Instrumental").font(.callout).foregroundStyle(.white.opacity(0.45)).fixedSize() } }
                        .animation(.smooth(duration: 0.3), value: note).alignmentGuide(.bottom) { $0[.top] - 8 }
                }
        }
    }
}

/// Where the clip goes: above the controls, or as large as possible. The page is only scaled, so the clip plays on without a break.
struct ClipFrame {
    static let corner: CGFloat = 22
    let page: CGSize, whole: CGRect, framed: CGRect, full: Bool
    var shown: CGRect { full ? whole : framed }

    init(_ size: CGSize, screen: CGSize = CGSize(width: 1920, height: 1080), aspect: Double, full: Bool, queue: Bool, alone: Bool = false) {
        self.full = full
        func fit(_ r: CGRect) -> CGRect {
            let w = min(r.width, r.height * aspect), h = w / aspect
            return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
        }
        page = fit(CGRect(origin: .zero, size: screen)).size
        whole = fit(CGRect(origin: .zero, size: size))
        framed = fit(CGRect(x: 36, y: alone ? 104 : 62, width: size.width - 36 - Dock.end(queue: queue), height: size.height - 62 - 146))
    }
}

struct VideoStage: View {
    @Environment(Player.self) private var player
    let full: Bool, alone: Bool
    var body: some View {
        GeometryReader { g in
            let clip = ClipFrame(g.size, aspect: player.videoAspect, full: full, queue: player.queueOpen, alone: alone).shown
            let r = full ? CGRect(origin: .zero, size: g.size) : clip, bar = g.size.height - clip.maxY
            let line = player.showsLyrics ? player.lineIndex.map { player.lyrics[$0] }.flatMap { player.position < $0.end + 1.5 ? $0 : nil } : nil
            let queue = player.queueOpen, dock = Dock.span(g.size.width, queue: queue), side: CGFloat = full ? dock.start : 24, lift: CGFloat = !full ? 24 : alone ? max(48, bar + 32) : 158
            let wide = (full && queue ? dock.end - dock.start : r.width) * 0.56
            Button { player.toggle() } label: { Color.clear.contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 10) {
                        ZStack(alignment: .bottomLeading) { if let line { LiveLine(line: line, size: 32).frame(maxWidth: wide, alignment: .leading).id(line.start).transition(.after) } }
                            .scaleEffect(full ? 1.25 : 1, anchor: .bottomLeading).animation(.smooth(duration: 0.3), value: line?.start)
                        if !alone {
                            VStack(alignment: .leading, spacing: 1) {
                                Glide(Text(player.title).font(.title3.weight(.semibold))).dissolves(into: player.title)
                                Glide(Text(player.artist).font(.body).foregroundStyle(.white.opacity(0.7))).dissolves(into: player.artist)
                            }
                            .frame(maxWidth: wide, alignment: .leading).transition(.around)
                        }
                    }
                    .standsOut().modifier(Landed()).opacity(player.sharpens && player.clipLate ? 0 : 1)   // the words leave with the picture and come back with it
                    .padding(.horizontal, side).padding(.bottom, lift)
                    .allowsHitTesting(false)
                }
                .overlay { if player.clipLate || player.waits { Ring().transition(.ring) } }
                .frame(width: r.width, height: r.height).clipShape(.rect(cornerRadius: full ? 0 : ClipFrame.corner)).geometryGroup().position(x: r.midX, y: r.midY)
                .background { Color.clear.frame(width: clip.width, height: clip.height).coverSpot(.clip, radius: full ? 0 : ClipFrame.corner).position(x: clip.midX, y: clip.midY) }
        }
    }
}

/// Hides the toolbar and the buttons of the window, and takes the window to full screen with the clip.
private struct WindowChrome: NSViewRepresentable {
    let hidden: Bool
    @Binding var full: Bool
    @Binding var filled: Bool
    @Binding var barless: Bool
    @Binding var screen: CGSize
    func makeNSView(context: Context) -> Chrome { Chrome() }
    func updateNSView(_ view: Chrome, context: Context) {
        view.left = { withAnimation(.smooth(duration: 0.4)) { full = false } }
        view.fills = { on in withAnimation(.smooth(duration: 0.45)) { filled = on; if on { barless = true } } }
        view.returned = { barless = false }
        view.onScreen = { screen = $0 }
        view.hide(hidden)
        view.fill(full)
    }

    final class Chrome: NSView {
        var left = {}, returned = {}, fills: (Bool) -> Void = { _ in }, onScreen: (CGSize) -> Void = { _ in }
        private let grower = Grower()
        private var full = false, hiddenBar = false
        private var ours = false   // the window went to full screen for the clip, so it leaves together with it
        private var watch: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watch.forEach(NotificationCenter.default.removeObserver)
            func on(_ name: Notification.Name, _ act: @escaping @MainActor (Chrome) -> Void) -> NSObjectProtocol {
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { act(self) } } }
            }
            watch = window == nil ? [] : [
                on(NSWindow.willEnterFullScreenNotification) { $0.fills(true) },
                on(NSWindow.willExitFullScreenNotification) { $0.fills(false); $0.ours = false; if $0.full { $0.full = false; $0.left() } },
                on(NSWindow.didEnterFullScreenNotification) { $0.fade(0); if $0.ours, !$0.full { $0.window?.toggleFullScreen(nil) } },   // the clip was closed before full screen was ready
                on(NSWindow.didExitFullScreenNotification) { $0.fade(0); $0.returned() },
                on(NSWindow.didChangeScreenNotification) { $0.measure() },
            ]
            grower.stand(before: window)
            Task { measure() }
        }
        private func measure() { if let s = window?.screen?.frame.size { onScreen(s) } }
        func fill(_ on: Bool) {
            guard on != full, let window else { return }
            full = on
            let filled = window.styleMask.contains(.fullScreen)
            guard on ? !filled : filled && ours else { return }
            ours = on
            Task { window.toggleFullScreen(nil) }   // not while the views are changing
        }
        func hide(_ on: Bool) {
            guard on != hiddenBar else { return }
            hiddenBar = on
            fade(on ? 0.16 : 0.4)
        }
        /// In full screen the bar has its own window, so it is looked for every time.
        private func fade(_ duration: Double) {
            guard let bar = window?.standardWindowButton(.closeButton)?.superview?.superview else { return }
            NSAnimationContext.runAnimationGroup { $0.duration = duration; bar.animator().alphaValue = hiddenBar ? 0 : 1 }
        }
    }
}

/// macOS stretches a still picture of the window on the way to full screen. This makes the window itself grow, with the clip playing in it.
@MainActor private final class Grower: NSObject, NSWindowDelegate {
    nonisolated(unsafe) private weak var own: (any NSWindowDelegate)?
    private var frame = NSRect.zero

    func stand(before window: NSWindow?) {
        guard let window, window.delegate !== self else { return }
        own = window.delegate
        window.delegate = self
    }
    nonisolated override func responds(to s: Selector!) -> Bool { super.responds(to: s) || own?.responds(to: s) == true }
    nonisolated override func forwardingTarget(for s: Selector!) -> Any? { own?.responds(to: s) == true ? own : super.forwardingTarget(for: s) }

    func customWindowsToEnterFullScreen(for window: NSWindow) -> [NSWindow]? { frame = window.frame; return [window] }
    func customWindowsToExitFullScreen(for window: NSWindow) -> [NSWindow]? { [window] }
    func window(_ window: NSWindow, startCustomAnimationToEnterFullScreenWithDuration duration: TimeInterval) {
        guard let s = window.screen else { return }
        move(window, to: NSRect(x: s.frame.minX, y: s.frame.minY, width: s.frame.width, height: s.frame.height - s.safeAreaInsets.top), duration)   // below the camera
    }
    func window(_ window: NSWindow, startCustomAnimationToExitFullScreenWithDuration duration: TimeInterval) { move(window, to: frame, duration) }
    private func move(_ window: NSWindow, to frame: NSRect, _ duration: TimeInterval) {
        window.hasShadow = false   // drawing the shadow at every step makes the movement slow
        NSAnimationContext.runAnimationGroup {
            $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration
            $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        } completionHandler: { MainActor.assumeIsolated { window.hasShadow = true } }
    }
}

/// While the window is in the Dock, the cover of the song is shown in its place.
private struct DockCover: NSViewRepresentable {
    let art: Artwork
    let changed: (Bool) -> Void
    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.changed = changed; view.show(art) }

    final class Watcher: NSView {
        var changed: ((Bool) -> Void)?
        private var art: Artwork?
        private var watch: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watch.forEach(NotificationCenter.default.removeObserver)
            watch = window.map { w in
                [(NSWindow.willMiniaturizeNotification, true), (NSWindow.didDeminiaturizeNotification, false)].map { name, down in
                    NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.changed?(down) } }
                }
            } ?? []
            if let art { draw(art) }
        }
        func show(_ new: Artwork) {
            guard new != art else { return }
            art = new
            draw(new)
        }
        private func draw(_ art: Artwork) {
            guard let tile = window?.dockTile else { return }
            if case .image(let i) = art {
                let v = NSImageView(image: i)
                v.imageScaling = .scaleProportionallyUpOrDown
                v.wantsLayer = true
                v.layer?.cornerRadius = 14; v.layer?.cornerCurve = .continuous; v.layer?.masksToBounds = true
                tile.contentView = v
            } else { tile.contentView = nil }
            tile.display()
        }
    }
}
