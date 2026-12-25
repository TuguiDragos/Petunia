import SwiftUI

extension EnvironmentValues {
    @Entry var covered = false
}

/// The gradient is drawn once and Core Animation moves it.
struct Backdrop: NSViewRepresentable {
    let palette: Palette
    var moving = true
    @Environment(Player.self) private var player
    @Environment(\.covered) private var covered
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> BackdropView { BackdropView() }
    func updateNSView(_ view: BackdropView, context: Context) {
        view.show(palette)
        view.drift(moving && player.visible && !covered && !reduceMotion)
    }
    static func gradient(_ p: Palette) -> some View {
        let d = p.deep, dd = d.mix(with: .black, by: 0.3)
        return MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.48, 0], [1, 0],
            [0, 0.52], [0.44, 0.48], [1, 0.4],
            [0, 1], [0.58, 1], [1, 1],
        ], colors: [
            d, p.mid.mix(with: d, by: 0.35), dd,
            p.mid, p.glow.mix(with: p.mid, by: 0.55), d,
            dd, d, p.mid.mix(with: .black, by: 0.25),
        ])
    }
}

final class BackdropView: NSView {
    private let paint = CALayer()
    private var palette: Palette?
    private var drifting = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = .black
        paint.contentsGravity = .resize
        paint.magnificationFilter = .linear
        layer?.addSublayer(paint)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Larger than the window, so its edges never show while it moves.
        paint.bounds = CGRect(x: 0, y: 0, width: bounds.width * 1.3, height: bounds.height * 1.3)
        paint.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
        if drifting { start() }
    }

    func show(_ p: Palette) {
        guard p != palette else { return }
        let first = palette == nil
        palette = p
        if !first {
            let fade = CATransition(); fade.type = .fade; fade.duration = 1.1
            paint.add(fade, forKey: "color")
        }
        paint.contents = Self.picture(p)
    }

    /// Several backdrops change color at the same moment, so the picture is shared.
    private static var last: [(palette: Palette, picture: CGImage)] = []
    private static func picture(_ p: Palette) -> CGImage? {
        if let known = last.first(where: { $0.palette == p }) { return known.picture }
        let r = ImageRenderer(content: Backdrop.gradient(p).frame(width: 480, height: 300))
        r.scale = 1
        guard let i = r.cgImage else { return nil }
        last = [(p, i)] + last.prefix(3)
        return i
    }

    func drift(_ on: Bool) {
        guard on != drifting else { return }
        drifting = on
        if on { start() } else {
            // Stops where it is, without a jump.
            if let now = paint.presentation()?.transform { CATransaction.begin(); CATransaction.setDisableActions(true); paint.transform = now; CATransaction.commit() }
            paint.removeAnimation(forKey: "drift")
        }
    }
    private func start() {
        guard bounds.width > 0 else { return }
        let w = bounds.width * 0.09, h = bounds.height * 0.09
        func at(_ x: Double, _ y: Double, _ turn: Double) -> CATransform3D { CATransform3DRotate(CATransform3DMakeTranslation(x * w, y * h, 0), turn, 0, 0, 1) }
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [paint.transform, at(1, 0.4, 0.03), at(0.2, 1, -0.02), at(-1, -0.3, 0.02), at(-0.3, -1, -0.03), paint.transform]
        a.duration = 48
        a.repeatCount = .infinity
        a.calculationMode = .cubic
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 12)
        paint.add(a, forKey: "drift")
    }
}
