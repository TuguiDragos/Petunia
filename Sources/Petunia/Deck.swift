import AppKit
import QuartzCore
import SwiftUI

/// The covers in Discover. Click one at the side and it comes to the middle. Click the one in the middle and it opens or plays.
struct Deck: NSViewRepresentable {
    let items: [CatalogItem]
    let start: Int
    /// How far open the covers are when they show up: in a pile at 0, in their places at 1.
    let spread: Double
    /// The middle cover is flying to the screen of the song.
    let lifted: Bool
    /// It comes back by itself, so it does not fade in.
    let lands: Bool
    let beside: Bool
    let onShown: (Int) -> Void
    let onChosen: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.covered) private var covered

    func makeNSView(context: Context) -> DeckView { DeckView(items: items, start: start, spread: spread) }

    func updateNSView(_ view: DeckView, context: Context) {
        view.onShown = onShown
        view.onChosen = onChosen
        view.reduceMotion = reduceMotion
        view.items = items   // the same covers, or it would be another deck
        view.lands = lands
        view.lifted = lifted
        view.beside = beside
        view.covered = covered
    }
}

final class DeckView: NSView {
    var onShown: ((Int) -> Void)?, onChosen: ((Int) -> Void)?
    var reduceMotion = false

    var items: [CatalogItem]
    private let stage = CALayer(), veil = CAGradientLayer()
    private var cards: [Int: DeckCard] = [:]
    private var motion: DeckMotion
    /// From 0, all covers in a pile, to 1, fully open.
    private var opening: DeckMotion?
    private let spread: Double
    private var shown: Int
    private var chosen = false
    private var drag: Tracking?
    private var scroll: Tracking?
    private var scrollEnd: Task<Void, Never>?
    private var link: CADisplayLink?

    init(items: [CatalogItem], start: Int, spread: Double) {
        self.items = items
        (self.spread, opening) = (max(spread, 0.03), spread == 1 ? .still(at: 1) : nil)
        motion = .still(at: Double(start))
        shown = start
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false
        layer?.addSublayer(stage)
        (veil.startPoint, veil.endPoint, veil.colors, veil.locations) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5), [CGColor.black, CGColor.clear], [1.04, 1.1])
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Albums")
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    static func side(_ height: Double) -> Double { min(height * 0.9, 360) }
    static func corner(_ side: Double) -> Double { side / 20 }
    private var side: Double { Self.side(bounds.height) }
    var lands = false
    var lifted = false {
        didSet {
            guard lifted != oldValue else { return }
            guard let card = cards[shown]?.layer else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            if !lifted, !lands { let back = CABasicAnimation(keyPath: "opacity"); back.fromValue = 0; back.duration = 0.35; card.add(back, forKey: "back") }
            card.isHidden = lifted
            CATransaction.commit()   // together, or it would show for a moment before it fades in
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            link?.invalidate(); link = nil; scrollEnd?.cancel()
            return
        }
        takeKeys()
        show()
    }
    /// Under another page it leaves the keys alone.
    var covered = false {
        didSet {
            guard covered != oldValue else { return }
            if covered, window?.firstResponder === self { window?.makeFirstResponder(nil) }
            takeKeys()
            Task { try? await Task.sleep(for: .seconds(0.3)); takeKeys() }   // the search field lets go of them a little later
        }
    }
    /// So the arrow keys work without a click first.
    private func takeKeys() { if let window, !covered, window.firstResponder === window { window.makeFirstResponder(self) } }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.frame = bounds
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / DeckLayout(side: side).depth
        stage.sublayerTransform = perspective
        for card in cards.values { card.size(side) }
        veil.frame = bounds.insetBy(dx: 0, dy: -120)   // the shadows are taller than the covers
        CATransaction.commit()
        fade(over: 0)
        show()
    }
    /// With Up Next open, the covers on the right fade out before it.
    var beside = false { didSet { if beside != oldValue { fade(over: 0.45) } } }
    private func fade(over time: Double) {
        guard bounds.width > 0, beside || layer?.mask != nil else { return }
        func edge(_ end: Double) -> [NSNumber] { [NSNumber(value: end - 70 / bounds.width), NSNumber(value: end)] }
        let from = layer?.mask == nil ? edge(1.1) : (veil.presentation() ?? veil).locations, to = edge(beside ? 1 - (SongLayout.queue - Dock.queue / 2 + 14) / bounds.width : 1.1)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if !beside { CATransaction.setCompletionBlock { [weak self] in if let self, !self.beside { self.layer?.mask = nil } } }
        veil.locations = to
        layer?.mask = veil
        if time > 0 {   // a new mask does not move by itself
            let a = CABasicAnimation(keyPath: "locations")
            (a.fromValue, a.toValue, a.duration, a.timingFunction) = (from, to, time, CAMediaTimingFunction(name: .easeOut))
            veil.add(a, forKey: "edge")
        }
        CATransaction.commit()
    }

    func go(to index: Int) {
        guard !items.isEmpty else { return }
        let now = CACurrentMediaTime(), target = Double(min(max(index, 0), items.count - 1))
        motion = reduceMotion ? .still(at: target) : motion.heading(to: target, at: now)
        show(at: now)
        run()
    }
    func step(_ offset: Int) { go(to: Int(motion.target.rounded()) + offset) }

    private func move(to position: Double) { motion = .still(at: position); show() }
    private func hold(at time: Double) { motion = .still(at: motion.position(at: time)); show(at: time) }
    private func release(_ tracking: Tracking, at time: Double) {
        let now = CACurrentMediaTime()
        let thrown = DeckMotion.thrown(from: motion.position(at: now), velocity: reduceMotion ? 0 : tracking.velocity(at: time), at: now, count: items.count)
        motion = reduceMotion ? .still(at: thrown.target) : thrown
        show(at: now)
        run()
    }

    private func run() {
        guard !motion.isStill || opening?.isStill == false, window != nil else { return }
        if link == nil {
            let l = displayLink(target: self, selector: #selector(tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common)
            link = l
        }
        link?.isPaused = false
    }
    @objc private func tick(_ link: CADisplayLink) {
        let time = link.targetTimestamp
        if motion.isSettled(at: time) || chosen && arrived(at: time) {
            motion = .still(at: motion.target)
            if chosen { chosen = false; show(at: time); onChosen?(shown) }
        }
        if let o = opening, o.isSettled(at: time) { opening = .still(at: 1) }
        show(at: time)
        if motion.isStill, opening?.isStill == true { link.isPaused = true }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: step(-1)
        case 124: step(1)
        case 115: go(to: 0)
        case 119: go(to: items.count - 1)
        case 36, 76: choose()   // Return and Enter
        default: super.keyDown(with: event)
        }
    }
    override func accessibilityPerformIncrement() -> Bool { step(1); return true }
    override func accessibilityPerformDecrement() -> Bool { step(-1); return true }
    override func accessibilityPerformPress() -> Bool { choose(); return true }
    private func arrived(at time: Double) -> Bool { abs(motion.position(at: time) - motion.target) < 0.005 }
    /// A cover that is still moving gets to the middle first.
    private func choose() {
        guard items.indices.contains(shown) else { return }
        chosen = !arrived(at: CACurrentMediaTime())
        if chosen { run() } else { onChosen?(shown) }
    }

    override func mouseDown(with event: NSEvent) {
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        hold(at: CACurrentMediaTime()); chosen = false
        let point = convert(event.locationInWindow, from: nil)
        drag = Tracking(from: DeckLayout.unbanded(motion.target, count: items.count), origin: point.x, pressed: card(at: point))
    }
    override func mouseDragged(with event: NSEvent) {
        guard var drag else { return }
        let x = convert(event.locationInWindow, from: nil).x
        if !drag.isMoving {
            guard abs(x - drag.origin) >= 3 else { return }
            drag.isMoving = true
        }
        drag.raw = drag.from - (x - drag.origin) / DeckLayout(side: side).step
        let position = DeckLayout.rubberBanded(drag.raw, count: items.count)
        drag.record(position, at: event.timestamp)
        self.drag = drag
        move(to: position)
    }
    override func mouseUp(with event: NSEvent) {
        guard let drag else { return }
        self.drag = nil
        let point = convert(event.locationInWindow, from: nil)
        guard !drag.isMoving, let pressed = drag.pressed, card(at: point) == pressed else { return release(drag, at: event.timestamp) }
        go(to: pressed)
        if pressed == shown { choose() }
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        guard event.hasPreciseScrollingDeltas else {
            let across = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            let delta = across ? event.scrollingDeltaX : event.scrollingDeltaY
            if delta != 0 { step(delta > 0 ? -1 : 1) }
            return
        }
        if event.phase.contains(.mayBegin) { return hold(at: CACurrentMediaTime()) }
        if event.phase.contains(.began) || scroll == nil {
            hold(at: CACurrentMediaTime())
            scroll = Tracking(from: DeckLayout.unbanded(motion.target, count: items.count))
        }
        guard var scroll else { return }
        if scroll.across == nil, event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 {
            scroll.across = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
        }
        let delta = switch scroll.across {
        case true?: event.scrollingDeltaX
        case false?: event.scrollingDeltaY
        case nil: 0.0
        }
        if delta != 0 {
            scroll.raw -= delta / DeckLayout(side: side).step
            let position = DeckLayout.rubberBanded(scroll.raw, count: items.count)
            scroll.record(position, at: event.timestamp)
            move(to: position)
        }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
            self.scroll = nil
            release(scroll, at: event.timestamp)
        } else {
            self.scroll = scroll
            if event.phase.isEmpty { endScrollingSoon() }
        }
    }
    /// Some mice do not say when scrolling ends.
    private func endScrollingSoon() {
        scrollEnd?.cancel()
        scrollEnd = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, let scroll = self.scroll else { return }
            self.scroll = nil
            self.release(scroll, at: ProcessInfo.processInfo.systemUptime)
        }
    }

    private func show(at time: Double = CACurrentMediaTime()) {
        guard window != nil, bounds.width > 0, !items.isEmpty else { return }
        if opening == nil {
            opening = reduceMotion ? .still(at: 1) : DeckMotion(target: 1, offset: spread - 1, speed: 0, start: time, stiffness: 7.5)
            run()
        }
        let at = motion.position(at: time), spread = opening?.position(at: time) ?? 1, layout = DeckLayout(side: side)
        let center = CGPoint(x: stage.bounds.midX, y: stage.bounds.midY)
        let visible = Set(items.indices.filter { abs(Double($0) - at) < DeckLayout.reach })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, card) in cards where !visible.contains(i) { card.remove(); cards[i] = nil }
        for i in visible {
            let card = cards[i] ?? makeCard(i)
            card.place(layout.placement(at: (Double(i) - at) * spread), at: center, fade: min(spread * 2.5, 1))
        }
        CATransaction.commit()
        let nearest = min(max(Int(at.rounded()), 0), items.count - 1)
        guard nearest != shown else { return }
        shown = nearest
        setAccessibilityValue(items[nearest].title)
        Task { [onShown] in onShown?(nearest) }
    }

    private func makeCard(_ i: Int) -> DeckCard {
        let card = DeckCard()
        card.size(side)
        card.load(items[i], scale: Double(window?.backingScaleFactor ?? 2))
        stage.addSublayer(card.layer)
        cards[i] = card
        return card
    }

    private func card(at point: CGPoint) -> Int? {
        guard let layer else { return nil }
        let onStage = stage.convert(point, from: layer)
        return cards.sorted { $0.value.layer.zPosition > $1.value.layer.zPosition }
            .first { $0.value.layer.bounds.contains($0.value.layer.convert(onStage, from: stage)) }?.key
    }
}

private struct Tracking {
    let from: Double
    var raw: Double
    var origin = 0.0
    var pressed: Int?
    var isMoving = false
    var across: Bool?
    private var samples: [(time: Double, position: Double)] = []

    init(from: Double, origin: Double = 0, pressed: Int? = nil) {
        (self.from, raw, self.origin, self.pressed) = (from, from, origin, pressed)
    }
    mutating func record(_ position: Double, at time: Double) {
        samples.append((time, position))
        samples.removeAll { time - $0.time > 0.1 }
    }
    func velocity(at time: Double) -> Double {
        guard let first = samples.first, let last = samples.last, time - last.time < 0.06, last.time - first.time > 0.008 else { return 0 }
        return (last.position - first.position) / (last.time - first.time)
    }
}

/// The shadow is on the outer layer, the picture on the inner one.
@MainActor private final class DeckCard {
    let layer = CALayer()
    private let face = CALayer(), shade = CAGradientLayer()
    private var loading: Task<Void, Never>?
    private var cover: NSImage?   // keeps it at hand for the song that starts from here

    init() {
        layer.shadowColor = .black
        face.backgroundColor = CGColor(gray: 1, alpha: 0.08)
        face.contentsGravity = .resizeAspectFill
        face.minificationFilter = .trilinear
        face.masksToBounds = true
        face.cornerCurve = .continuous
        shade.masksToBounds = true
        shade.cornerCurve = .continuous
        layer.addSublayer(face)
        layer.addSublayer(shade)
    }

    func size(_ side: Double) {
        let unit = side / 320, corner = DeckView.corner(side)
        layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        layer.shadowPath = CGPath(roundedRect: layer.bounds, cornerWidth: corner, cornerHeight: corner, transform: nil)
        layer.shadowRadius = 22 * unit
        layer.shadowOffset = CGSize(width: 0, height: -14 * unit)
        for l in [face, shade] { l.frame = layer.bounds; l.cornerRadius = corner }
    }

    func place(_ p: DeckLayout.Placement, at center: CGPoint, fade: Double) {
        layer.position = center
        var t = CATransform3DMakeTranslation(p.x, 0, 0)
        t = CATransform3DRotate(t, p.angle * .pi / 180, 0, 1, 0)
        layer.transform = CATransform3DScale(t, p.scale, p.scale, 1)
        layer.zPosition = p.order
        layer.opacity = Float(p.opacity * fade)
        layer.shadowOpacity = Float(0.42 * p.shadow)
        shade.colors = [CGColor(gray: 0, alpha: p.shade * 0.4), CGColor(gray: 0, alpha: p.shade)]
        let inner = p.x < 0 ? 1.0 : 0.0
        shade.startPoint = CGPoint(x: 1 - inner, y: 0.5)
        shade.endPoint = CGPoint(x: inner, y: 0.5)
    }

    func load(_ item: CatalogItem, scale: Double) {
        face.contentsScale = scale
        loading = Task {
            var found = await ImageLoader.load(item.art, .large)
            for _ in 0..<5 where found == nil && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                found = await ImageLoader.load(item.art, .large)
            }
            guard let i = found, !Task.isCancelled else { return }
            let fade = CATransition(); fade.type = .fade; fade.duration = 0.25
            face.add(fade, forKey: "appear")
            face.contents = i.cgImage(forProposedRect: nil, context: nil, hints: nil); cover = i
        }
    }
    func remove() { loading?.cancel(); layer.removeFromSuperlayer() }
}
