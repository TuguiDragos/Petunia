import SwiftUI

/// The circle that turns while something loads. Core Animation turns it, so it never stands still.
struct Ring: NSViewRepresentable {
    var size: CGFloat = 34
    func makeNSView(context: Context) -> RingView { RingView(size) }
    func updateNSView(_ view: RingView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RingView, context: Context) -> CGSize? { CGSize(width: size, height: size) }
}
extension AnyTransition {
    static var ring: AnyTransition { .scale(scale: 0.7).combined(with: .opacity).animation(.smooth(duration: 0.3)) }
}

final class RingView: NSView {
    private let track = CAShapeLayer(), arc = CAShapeLayer()

    init(_ size: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        wantsLayer = true
        for l in [track, arc] {
            l.frame = bounds
            l.path = CGPath(ellipseIn: bounds.insetBy(dx: size / 12, dy: size / 12), transform: nil)
            (l.fillColor, l.strokeColor, l.lineWidth, l.lineCap) = (nil, .white, size / 11, .round)
            layer?.addSublayer(l)
        }
        track.opacity = 0.2
        arc.strokeEnd = 0.28
        setAccessibilityElement(true)
        setAccessibilityLabel("Loading")
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {   // the animation is lost when the view leaves the window
        super.viewDidMoveToWindow()
        guard let window else { return }
        for l in [track, arc] { l.contentsScale = window.backingScaleFactor }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.byValue = -2 * Double.pi
        a.duration = 0.9; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        arc.add(a, forKey: "turn")
    }
}
