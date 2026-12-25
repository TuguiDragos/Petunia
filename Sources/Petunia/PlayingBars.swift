import SwiftUI

/// Four bars that move on the song that is playing. Core Animation moves them.
struct PlayingBars: NSViewRepresentable {
    let color: Color
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.covered) private var covered

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) {
        view.color = NSColor(color)
        view.playing = playing && !covered && !reduceMotion
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? { BarsView.size }
}

final class BarsView: NSView {
    static let size = CGSize(width: 18, height: 18)
    private static let bar: CGFloat = 3, gap: CGFloat = 2, rest = 0.28
    /// The heights each bar goes through. Every loop has its own length, so the movement does not look repeated.
    private static let loops: [(seconds: Double, heights: [Double])] = [
        (2.3, [rest, 0.62, 0.40, 0.80, 0.46, rest]), (2.9, [rest, 0.95, 0.55, 0.78, 0.38, 0.88, rest]),
        (2.6, [rest, 0.55, 1.00, 0.48, 0.74, rest]), (3.3, [rest, 0.74, 0.42, 0.66, 0.34, 0.58, rest]),
    ]
    private let bars = BarsView.loops.map { _ in CALayer() }

    var color = NSColor.white { didSet { if color != oldValue { for b in bars { b.backgroundColor = color.cgColor } } } }
    var playing = false { didSet { if playing != oldValue { move() } } }

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        for (i, b) in bars.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: Self.bar, height: Self.size.height * Self.rest)
            b.position = CGPoint(x: Self.bar / 2 + CGFloat(i) * (Self.bar + Self.gap), y: Self.size.height / 2)
            b.cornerRadius = Self.bar / 2
            b.backgroundColor = color.cgColor
            layer?.addSublayer(b)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { move() } }   // the animations are lost when the view leaves the window

    private func move() {
        for (b, loop) in zip(bars, Self.loops) {
            if playing {
                let a = CAKeyframeAnimation(keyPath: "bounds.size.height")
                a.values = loop.heights.map { $0 * Self.size.height }
                a.calculationMode = .cubic
                a.duration = loop.seconds; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
                b.add(a, forKey: "bars")
            } else if let now = b.presentation()?.bounds.height, b.animation(forKey: "bars") != nil {
                let a = CABasicAnimation(keyPath: "bounds.size.height")
                a.fromValue = now; a.toValue = b.bounds.height
                a.duration = 0.45; a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                b.add(a, forKey: "bars")
            }
        }
    }
}
