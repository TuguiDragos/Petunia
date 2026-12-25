import AppKit
import QuartzCore
import SwiftUI

/// A name on one line. When it is too long, it slides so that all of it can be read. In lists, only the name under the mouse does.
struct Glide: View {
    let text: Text, pointed: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var whole = 0.0
    @State private var shown = 0.0
    private static let edge = 8.0
    init(_ text: Text, pointed: Bool? = nil) { (self.text, self.pointed) = (text, pointed) }

    var body: some View {
        let moves = pointed != false && !reduceMotion, long = moves && whole > shown + 1
        text.lineLimit(1).opacity(long ? 0.002 : 1)   // not 0, or VoiceOver would not read it
            .background { if moves { Color.clear.onGeometryChange(for: Double.self) { $0.size.width } action: { shown = $0 } } }   // measured apart, or the longer copy would stretch it
            .background { if moves { text.lineLimit(1).fixedSize().hidden().onGeometryChange(for: Double.self) { $0.size.width } action: { whole = $0 } } }
            .overlay {
                if long {
                    Line(text: text, width: whole, edge: Self.edge, rest: pointed == nil ? 2.2 : 0.5).padding(.horizontal, -Self.edge).accessibilityHidden(true)
                        .mask {
                            HStack(spacing: 0) {
                                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: Self.edge)
                                Color.black
                                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.edge * 3)
                            }
                            .padding(.horizontal, -Self.edge)
                        }
                }
            }
    }

    private struct Line: NSViewRepresentable {
        let text: Text, width: Double, edge: Double, rest: Double
        func makeNSView(context: Context) -> GlideView { GlideView(edge: edge, rest: rest) }
        func updateNSView(_ view: GlideView, context: Context) { view.show(text, width: width) }
    }
}

extension View {
    func dissolves(into name: String, _ alignment: Alignment = .leading) -> some View {
        ZStack(alignment: alignment) { id(name).transition(.blurReplace) }.animation(.smooth(duration: 0.45), value: name)
    }
}

/// Two copies of the name, one after the other, moved by Core Animation.
final class GlideView: NSView {
    private static let gap = 56.0, speed = 38.0
    private let host = NSHostingView(rootView: AnyView(EmptyView())), edge: Double, rest: Double
    private var text: Text?
    private var width = 0.0

    init(edge: Double, rest: Double) {
        (self.edge, self.rest) = (edge, rest)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        addSubview(host)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ new: Text, width w: Double) {
        guard new != text || w != width else { return }
        (text, width) = (new, w)
        host.rootView = AnyView(HStack(spacing: Self.gap) { new; new }.lineLimit(1).fixedSize())
        needsLayout = true
        start()
    }
    override func layout() {
        super.layout()
        host.frame = CGRect(x: edge, y: 0, width: width * 2 + Self.gap, height: bounds.height)
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); start() }

    private func start() {
        guard window != nil, width > 0 else { return }
        let way = width + Self.gap, time = rest + way / Self.speed
        let a = CAKeyframeAnimation(keyPath: "transform.translation.x")
        a.values = [0, 0, -way]
        a.keyTimes = [0, NSNumber(value: rest / time), 1]
        a.timingFunctions = [CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(controlPoints: 0.12, 0, 0.88, 1)]
        a.duration = time
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        host.wantsLayer = true
        host.layer?.add(a, forKey: "glide")
    }
}
