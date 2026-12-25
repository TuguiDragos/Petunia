import AppKit
import QuartzCore
import SwiftUI

/// A record with the cover as its label. It turns while music plays.
struct Disc: NSViewRepresentable {
    let art: Artwork
    let bare: Bool
    let spinning: Bool
    let light: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.coverSpots) private var spots
    @Environment(\.self) private var environment

    func makeNSView(context: Context) -> DiscView { let v = DiscView(); spots?.disc = v; return v }
    func updateNSView(_ view: DiscView, context: Context) {
        let c = light.resolve(in: environment)
        view.show(art, light: RGB(Double(c.red), Double(c.green), Double(c.blue)))
        view.bare = bare
        view.spin(spinning && !reduceMotion)
    }
}

final class DiscView: NSView {
    static let turn = 10.0   // seconds for one turn
    nonisolated static let label = 0.55   // the size of the label compared to the record

    // Only the label turns. The light on the record stays still, as on a real one.
    private let vinyl = CALayer(), label = CALayer(), gloss = CALayer()
    private var art: Artwork?
    private var light = RGB(1, 1, 1)
    private var drawn: (side: Double, light: RGB)?
    private var spinning = false
    var bare = false { didSet { if bare != oldValue { CATransaction.begin(); CATransaction.setDisableActions(true); label.opacity = bare ? 0 : 1; CATransaction.commit() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        label.masksToBounds = true
        label.contentsGravity = .resizeAspectFill
        label.minificationFilter = .trilinear
        label.backgroundColor = CGColor(gray: 0.16, alpha: 1)
        for l in [vinyl, label, gloss] { layer?.addSublayer(l) }
        label.speed = 0
        label.fillMode = .both   // without this the label is missing for one frame
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let side = Double(min(bounds.width, bounds.height)), scale = Double(window?.backingScaleFactor ?? 2)
        guard side > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let whole = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side), l = side * Self.label
        for x in [vinyl, gloss] { x.frame = whole; x.contentsScale = scale }
        label.bounds = CGRect(x: 0, y: 0, width: l, height: l)
        label.position = CGPoint(x: bounds.midX, y: bounds.midY)
        label.cornerRadius = l / 2
        label.contentsScale = scale
        draw(side, scale)
        CATransaction.commit()
    }

    private func draw(_ side: Double, _ scale: Double) {
        guard drawn?.side != side || drawn?.light != light else { return }
        if drawn == nil || drawn?.side != side { gloss.contents = Self.gloss(side: side, scale: scale) }
        drawn = (side, light)
        vinyl.contents = Self.vinyl(side: side, scale: scale, light: light)
    }

    func show(_ new: Artwork, light tint: RGB) {
        func fade(_ l: CALayer) { let f = CATransition(); f.type = .fade; f.duration = 0.6; l.add(f, forKey: "cover") }
        if tint != light {
            light = tint
            if let d = drawn { fade(vinyl); draw(d.side, Double(window?.backingScaleFactor ?? 2)) }
        }
        guard new != art else { return }
        if art != nil { fade(label) }
        art = new
        switch new {
        case .image(let i): label.contents = i.cgImage(forProposedRect: nil, context: nil, hints: nil)
        case .empty: label.contents = nil
        }
    }

    /// Draws in a square with the start at the top left.
    nonisolated private static func image(_ side: Double, _ scale: Double, _ draw: (CGContext) -> Void) -> CGImage? {
        let px = Int((side * scale).rounded())
        guard px > 0, let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(px)); c.scaleBy(x: scale, y: -scale)
        draw(c)
        return c.makeImage()
    }
    nonisolated private static func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
    }
    nonisolated private static func circle(_ m: Double, _ r: Double) -> CGRect { CGRect(x: m - r, y: m - r, width: 2 * r, height: 2 * r) }

    /// Uneven grooves, dark gaps between songs, a smooth ring around the label and a thick rim. The light falls in two opposite fans.
    nonisolated static func vinyl(side: Double, scale: Double, light: RGB) -> CGImage? {
        image(side, scale) { c in
            let m = side / 2, r = m * 0.98, px = 1 / scale, inner = r * 0.605, outer = r * 0.968, mid = CGPoint(x: m, y: m)
            func gray(_ g: Double, _ a: Double) -> CGColor { CGColor(srgbRed: g, green: g, blue: g, alpha: a) }
            func shine(_ a: Double) -> CGColor { CGColor(srgbRed: light.r, green: light.g, blue: light.b, alpha: a) }
            func ring(_ from: Double, _ to: Double, _ fill: () -> Void) { c.saveGState(); c.addEllipse(in: circle(m, to)); c.addEllipse(in: circle(m, from)); c.clip(using: .evenOdd); fill(); c.restoreGState() }
            func fans(_ fans: [(at: Double, width: Double, strength: Double)], floor: Double) {   // places are parts of a turn, clockwise from the top
                c.setShouldAntialias(false)   // thin slices without lines between them
                let n = 720
                for i in 0..<n {
                    let p = (Double(i) + 0.5) / Double(n)
                    let a = fans.reduce(floor) { let d = abs(p - $1.at), x = min(d, 1 - d) / $1.width; return $0 + (x < 1 ? $1.strength * pow(cos(x * .pi / 2), 2) : 0) }
                    guard a > 0.002 else { continue }
                    func edge(_ k: Int) -> CGPoint { let t = Double(k) / Double(n) * 2 * .pi; return CGPoint(x: m + sin(t) * side, y: m - cos(t) * side) }
                    c.setFillColor(shine(min(a, 1)))
                    c.addLines(between: [mid, edge(i), edge(i + 1)]); c.fillPath()
                }
                c.setShouldAntialias(true)
            }
            c.addEllipse(in: circle(m, r)); c.clip()
            c.drawRadialGradient(gradient([(0, gray(0.075, 1)), (0.5, gray(0.047, 1)), (1, gray(0.08, 1))]), startCenter: mid, startRadius: inner, endCenter: mid, endRadius: r, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ring(inner, outer) {
                fans([(0.115, 0.095, 0.62), (0.615, 0.085, 0.44), (0.37, 0.05, 0.13), (0.87, 0.05, 0.15)], floor: 0)
                c.drawRadialGradient(gradient([(0, gray(0.03, 0.55)), (0.35, gray(0.03, 0.06)), (0.8, gray(0.03, 0.1)), (1, gray(0.03, 0.5))]), startCenter: mid, startRadius: inner, endCenter: mid, endRadius: outer, options: [])
            }
            var seed = 7
            func next() -> Double { seed = seed * 16807 % 2147483647; return Double(seed) / 2147483647 }
            c.setLineWidth(px)
            for q in stride(from: inner, to: outer, by: px * 1.5) {
                let v = next()
                c.setStrokeColor(v > 0.5 ? gray(0, 0.16 + 0.3 * v) : gray(1, 0.012 + 0.05 * v))
                c.strokeEllipse(in: circle(m, q))
            }
            c.setLineWidth(max(r * 0.011, px * 1.3)); c.setStrokeColor(gray(0.015, 0.72))
            for t in [0.31, 0.55, 0.8] { c.strokeEllipse(in: circle(m, inner + (outer - inner) * t)) }
            ring(r * label, inner) { c.setFillColor(gray(0.05, 1)); c.fill(circle(m, r)); fans([(0.115, 0.13, 0.22), (0.615, 0.13, 0.14)], floor: 0.04) }
            let w = max(r * 0.016, px * 1.2)
            ring(r - w, r) { c.drawLinearGradient(gradient([(0, gray(1, 0.5)), (0.42, gray(1, 0.06)), (0.75, gray(0, 0.3)), (1, gray(1, 0.2))]), start: CGPoint(x: m - r * 0.7, y: m - r * 0.7), end: CGPoint(x: m + r * 0.7, y: m + r * 0.7), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
        }
    }

    /// What stays still over the label: its edge, a soft light and the metal pin.
    nonisolated static func gloss(side: Double, scale: Double) -> CGImage? {
        image(side, scale) { c in
            let m = side / 2, l = side * label / 2, px = 1 / scale, mid = CGPoint(x: m, y: m), pin = max(side * 0.022, 1.3)
            c.saveGState()
            c.addEllipse(in: circle(m, l)); c.clip()
            c.drawRadialGradient(gradient([(0, CGColor(gray: 0, alpha: 0)), (1, CGColor(gray: 0, alpha: 0.3))]), startCenter: mid, startRadius: l * 0.7, endCenter: mid, endRadius: l, options: [])
            c.drawLinearGradient(gradient([(0, CGColor(gray: 1, alpha: 0.16)), (0.5, CGColor(gray: 1, alpha: 0))]), start: CGPoint(x: m - l, y: m - l), end: CGPoint(x: m + l, y: m + l), options: [])
            c.restoreGState()
            c.setLineWidth(max(side * 0.006, px)); c.setStrokeColor(CGColor(gray: 0, alpha: 0.6)); c.strokeEllipse(in: circle(m, l))
            c.setFillColor(CGColor(gray: 0, alpha: 0.55)); c.fillEllipse(in: circle(m, pin * 1.45))
            c.addEllipse(in: circle(m, pin)); c.clip()
            c.drawRadialGradient(gradient([(0, RGB(hex: 0xF4F1EC).cgColor), (0.55, RGB(hex: 0xA8A39B).cgColor), (1, RGB(hex: 0x4B4843).cgColor)]), startCenter: CGPoint(x: m - pin * 0.35, y: m - pin * 0.35), startRadius: 0, endCenter: mid, endRadius: pin, options: [.drawsAfterEndLocation])
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, label.animation(forKey: "spin") == nil else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0
        a.toValue = -2 * Double.pi
        a.duration = Self.turn
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
        label.add(a, forKey: "spin")
    }

    /// The clock of the label stops and starts, so it keeps its angle.
    func spin(_ on: Bool) {
        guard on != spinning else { return }
        spinning = on
        if on {
            let paused = label.timeOffset
            label.speed = 1
            label.timeOffset = 0
            label.beginTime = 0
            label.beginTime = label.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else {
            let now = label.convertTime(CACurrentMediaTime(), from: nil)
            label.speed = 0
            label.timeOffset = now
        }
    }
}
