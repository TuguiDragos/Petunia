import AppKit
import QuartzCore
import SwiftUI

/// The flower from the app icon. It turns while Discover loads.
struct Bloom: NSViewRepresentable {
    var turns = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeNSView(context: Context) -> BloomView { BloomView(turns: turns && !reduceMotion) }
    func updateNSView(_ view: BloomView, context: Context) {}
}

final class BloomView: NSView {
    private let flower = CALayer(), turns: Bool

    init(turns: Bool) {
        self.turns = turns
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        flower.minificationFilter = .trilinear
        flower.shadowColor = .black
        flower.shadowOpacity = 0.35
        layer?.addSublayer(flower)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityLabel("Loading")
    }
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let side = Double(min(bounds.width, bounds.height)), scale = Double(window?.backingScaleFactor ?? 2)
        guard side > 0, side != flower.bounds.width else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flower.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        flower.position = CGPoint(x: bounds.midX, y: bounds.midY)
        flower.contentsScale = scale
        flower.contents = Self.draw(side: side, scale: scale)
        flower.shadowRadius = side * 0.08
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, turns, flower.animation(forKey: "turn") == nil else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.toValue = -2 * Double.pi
        a.duration = 5
        a.repeatCount = .infinity
        flower.add(a, forKey: "turn")
    }

    /// How far the edge is from the middle. The same shape as in the icon.
    nonisolated static func edge(_ angle: Double) -> Double {
        let soft = 0.17, power = 0.47, depth = 0.12, whole = (1 + soft * soft).squareRoot()
        let c = (pow(cos(2.5 * angle), 2) + soft * soft).squareRoot() / whole
        return 1 - depth * (1 - pow(c, power)) / (1 - pow(soft / whole, power))
    }

    static func draw(side: Double, scale: Double) -> CGImage? {
        let px = Int((side * scale).rounded()), r = side / 2, rim = 0.024, label = 1.0 / 3
        guard px > 0, let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: r, y: r)
        func point(_ distance: Double, _ angle: Double) -> CGPoint { CGPoint(x: distance * r * sin(angle), y: distance * r * cos(angle)) }
        func outline(_ size: Double) -> CGPath {
            let p = CGMutablePath()
            p.addLines(between: (0..<360).map { let a = Double($0) * .pi / 180; return point(size * edge(a), a) })
            p.closeSubpath()
            return p
        }
        func circle(_ size: Double) -> CGRect { CGRect(x: -size * r, y: -size * r, width: size * r * 2, height: size * r * 2) }
        func grooves(_ alpha: Double) {
            c.setStrokeColor(CGColor(gray: 0, alpha: alpha))
            c.setLineWidth(0.012 * r)
            for k in 1...3 { c.strokeEllipse(in: circle(label + (0.945 - label) * Double(k) / 4)) }
        }
        func gradient(_ stops: [(Double, UInt32)]) -> CGGradient {
            CGGradient(colorsSpace: nil, colors: stops.map { RGB(hex: $0.1).cgColor } as CFArray, locations: stops.map { CGFloat($0.0) })!
        }

        c.saveGState()
        c.addPath(outline(1)); c.clip()
        c.drawRadialGradient(gradient([(0.05, 0x121115), (0.34, 0x2F2D34), (0.72, 0x56535E), (1, 0x7E7B87)]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r, options: .drawsAfterEndLocation)
        grooves(0.36)
        c.setFillColor(RGB(hex: 0xFFF5E2).cgColor.copy(alpha: 0.9)!)
        for k in 0..<5 {
            let middle = Double(k) * 2 * .pi / 5, steps = 24
            func side(_ sign: Double) -> [CGPoint] {
                (0...steps).map { let f = Double($0) / Double(steps); return point(0.3 + (edge(0.185) - 0.3) * f, middle + sign * (0.024 + 0.161 * pow(f, 1.6))) }
            }
            let end = (1..<steps).map { let a = -0.185 + 0.37 * Double($0) / Double(steps); return point(edge(a), middle + a) }
            c.addLines(between: side(-1) + end + side(1).reversed())
            c.fillPath()
        }
        grooves(0.09)
        c.addPath(outline(1)); c.addPath(outline(1 - rim))
        c.setFillColor(RGB(hex: 0xEAC682).cgColor)
        c.fillPath(using: .evenOdd)
        c.restoreGState()

        c.addEllipse(in: circle(label)); c.addEllipse(in: circle(30.0 / 384))
        c.clip(using: .evenOdd)
        c.drawLinearGradient(gradient([(0, 0xFFE4AC), (1, 0xDB9D42)]), start: CGPoint(x: 0, y: label * r), end: CGPoint(x: 0, y: -label * r), options: [])
        c.setStrokeColor(RGB(hex: 0x4A2D06).cgColor.copy(alpha: 0.34)!)
        c.setLineWidth(0.009 * r)
        c.strokeEllipse(in: circle(0.245))
        return c.makeImage()
    }
}
