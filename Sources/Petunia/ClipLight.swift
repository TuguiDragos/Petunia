import Accelerate
import simd
import SwiftUI

/// The light around a clip. Lamps around its edge take the color of the picture next to them. The colors move smoothly, so cuts and flashes do not flicker.
struct ClipColors {
    typealias Light = SIMD3<Float>
    static let across = 32, down = 18, step = 2
    /// Where the lamps are, from 0 to 1 along the picture.
    static let lamps: [SIMD2<Float>] = {
        let n = across / step, m = down / step
        func at(_ i: Int, _ n: Int) -> Float { (Float(i) + 0.5) / Float(n) }
        return (0..<n).map { [at($0, n), 0] } + (0..<n).map { [at($0, n), 1] } + (0..<m).map { [0, at($0, m)] } + (0..<m).map { [1, at($0, m)] }
    }()

    private var goal: [Light], between: [Light]
    private(set) var now: [Light]
    private var bars = (sides: 0, ends: 0), steady = 0
    /// After a cut the colors change faster, but at most twice a second.
    private var hurry = 0.0, rested = 1.0

    /// Until the clip is seen, the lamps have the colors of the song.
    init(_ start: (SIMD2<Float>) -> Light) { goal = Self.lamps.map(start); between = goal; now = goal }

    /// Four bytes for each point: red, green, blue and one that is not used.
    mutating func look(_ bytes: [UInt8]) {
        let (w, h) = (Self.across, Self.down)
        guard bytes.count == w * h * 4 else { return }
        let seen = (0..<w * h).map { Light(Float(bytes[$0 * 4]), Float(bytes[$0 * 4 + 1]), Float(bytes[$0 * 4 + 2])) / 255 }
        find(in: seen)
        // Black bars do not shine, so the lamps look inside them.
        let left = bars.sides, top = bars.ends, right = w - 1 - left, bottom = h - 1 - top
        let before = goal
        for (n, lamp) in Self.lamps.enumerated() {
            let x = left + Int(lamp.x * Float(w - 2 * left)), y = top + Int(lamp.y * Float(h - 2 * top))
            var sum = Light.zero, all: Float = 0
            func add(_ x: Int, _ y: Int, _ near: Float) {
                let c = seen[min(max(y, top), bottom) * w + min(max(x, left), right)], k = near * (0.2 + c.max() - c.min())
                sum += c * c * k; all += k
            }
            for deep in 0..<5 { for side in -1...0 {
                let near = 1 - Float(deep) * 0.17
                if lamp.y == 0 { add(x + side, top + deep, near) } else if lamp.y == 1 { add(x + side, bottom - deep, near) }
                else if lamp.x == 0 { add(left + deep, y + side, near) } else { add(right - deep, y + side, near) }
            } }
            let c = sum / max(all, 0.001)
            goal[n] = Self.dimmed(Light(c.x.squareRoot(), c.y.squareRoot(), c.z.squareRoot()))
        }
        let change = zip(goal, before).reduce(Float(0)) { $0 + simd_abs($1.0 - $1.1).sum() } / Float(goal.count)
        if change > 0.16, rested > 0.5 { hurry = 1; rested = 0 }
    }

    /// Bars count only after a while, because a dark scene looks the same for a moment.
    private mutating func find(in seen: [Light]) {
        let (w, h) = (Self.across, Self.down)
        func dark(_ i: Int) -> Bool { seen[i].max() < 0.06 }
        let ends = (0..<5).first { y in !(0..<w).allSatisfy { dark(y * w + $0) && dark((h - 1 - y) * w + $0) } } ?? 0
        let sides = (0..<11).first { x in !(0..<h).allSatisfy { dark($0 * w + x) && dark($0 * w + w - 1 - x) } } ?? 0
        let found = (sides: sides > 0 ? sides + 1 : 0, ends: ends > 0 ? ends + 1 : 0)   // the point where the bar ends is half dark
        if found.sides < bars.sides { bars.sides = found.sides }
        if found.ends < bars.ends { bars.ends = found.ends }
        guard found != bars, seen.contains(where: { $0.max() > 0.25 }) else { steady = 0; return }
        steady += 1
        if steady > 18 { bars = found; steady = 0 }
    }

    mutating func rest() { goal = goal.map { $0 * 0.45 } }

    static func luminance(_ c: Light) -> Float { simd_dot(c, Light(0.2126, 0.7152, 0.0722)) }
    /// Never so bright that white text is hard to read.
    static func dimmed(_ c: Light) -> Light {
        let l = luminance(c)
        guard l > 0.002 else { return .zero }
        let vivid = simd_max(Light(repeating: l) + (c - Light(repeating: l)) * 1.42, .zero)
        let out = vivid * (0.4 * (1 - exp(-3.1 * l)) / max(luminance(vivid), 0.002))
        return out / max(1, out.max() / 0.78)
    }

    /// Smoothed twice, so the colors do not jump. Returns false when they have arrived.
    mutating func flow(_ seconds: Double, calm: Bool = false) -> Bool {
        let time = calm ? 0.6 : 0.15 - 0.1 * hurry, k = Float(1 - exp(-seconds / time))
        rested += seconds; hurry = max(hurry - seconds / 0.45, 0)
        var far: Float = 0
        for i in now.indices {
            between[i] += (goal[i] - between[i]) * k
            now[i] += (between[i] - now[i]) * k
            far = max(far, simd_abs(goal[i] - now[i]).max())
        }
        return far > 0.0015
    }
}

struct Wall {
    static let across = 64
    let down: Int
    private var reach: [Float] = []

    init(_ size: CGSize, clip: CGRect) {
        down = max(Int((Double(Self.across) * size.height / max(size.width, 1)).rounded()), 1)
        let lamps = ClipColors.lamps.map { SIMD2(Float(clip.minX + clip.width * CGFloat($0.x)), Float(clip.minY + clip.height * CGFloat($0.y))) }
        let apart = Float(clip.width) / Float(ClipColors.across / ClipColors.step), blend = apart * apart * 1.5
        let n = vDSP_Length(lamps.count), width = Float(size.width) / Float(Self.across), height = Float(size.height) / Float(down)
        let low = SIMD2(Float(clip.minX), Float(clip.minY)), high = SIMD2(Float(clip.maxX), Float(clip.maxY))
        reach = [Float](repeating: 0, count: Self.across * down * lamps.count)
        func away(_ at: Float, _ lamp: KeyPath<SIMD2<Float>, Float>, _ extra: Float) -> [Float] { lamps.map { let d = $0[keyPath: lamp] - at; return d * d + extra } }
        let columns = (0..<Self.across).map { away((Float($0) + 0.5) * width, \.x, blend) }
        reach.withUnsafeMutableBufferPointer { reach in
            var one: Float = 1, row = reach.baseAddress!
            for y in 0..<down {
                let v = (Float(y) + 0.5) * height, rows = away(v, \.y, 0)
                for x in 0..<Self.across {
                    vDSP_vadd(columns[x], 1, rows, 1, row, 1, n)
                    vDSP_vsq(row, 1, row, 1, n)
                    vDSP_svdiv(&one, row, 1, row, 1, n)
                    var all: Float = 0
                    vDSP_sve(row, 1, &all, n)
                    let p = SIMD2((Float(x) + 0.5) * width, v), far = simd_distance(p, simd_clamp(p, low, high))
                    var strength = (0.4 + 0.6 * exp(-far / 210)) / all
                    vDSP_vsmul(row, 1, &strength, row, 1, n)
                    row += lamps.count
                }
            }
        }
    }

    /// 16-bit colors, so dark areas have no visible steps.
    func picture(_ colors: [ClipColors.Light]) -> CGImage? {
        let count = Self.across * down, lamps: [Float] = colors.flatMap { c -> [Float] in [c.x, c.y, c.z, 1] }
        var all = [Float](repeating: 0, count: count * 4), half = [UInt16](repeating: 0, count: count * 4)
        vDSP_mmul(reach, 1, lamps, 1, &all, 1, vDSP_Length(count), 4, vDSP_Length(colors.count))
        vDSP.add(0.025, all, result: &all)
        all.withUnsafeMutableBytes { all in half.withUnsafeMutableBytes { half in
            var from = vImage_Buffer(data: all.baseAddress, height: 1, width: vImagePixelCount(count * 4), rowBytes: all.count), to = vImage_Buffer(data: half.baseAddress, height: 1, width: vImagePixelCount(count * 4), rowBytes: half.count)
            vImageConvert_PlanarFtoPlanar16F(&from, &to, 0)
        } }
        guard let data = CGDataProvider(data: half.withUnsafeBytes { Data($0) } as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: Self.across, height: down, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: Self.across * 8, space: space,
                       bitmapInfo: [.floatComponents, .byteOrder16Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)],
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

struct ClipLight: NSViewRepresentable {
    let clip: CGRect
    let resting: Bool
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> ClipLightView {
        let v = ClipLightView(player.palette)
        player.onLight = { [weak v] in v?.look($0) }
        return v
    }
    func updateNSView(_ view: ClipLightView, context: Context) { view.calm = reduceMotion; view.move(to: clip); view.rest(resting) }
}

final class ClipLightView: NSView {
    var calm = false
    private var resting = false
    private var colors: ClipColors
    private var wall: Wall?
    private var clip = CGRect.zero, goal = CGRect.zero
    private let paint = CALayer()
    private var link: CADisplayLink?
    private var last = 0.0

    init(_ p: Palette) {
        let c = [p.glow, p.mid, p.deep].map { let r = $0.resolve(in: .init()); return ClipColors.Light(r.red, r.green, r.blue) }
        colors = ClipColors { at in
            let t = at.x + at.y
            return t < 1 ? c[0] + (c[1] - c[0]) * t : c[1] + (c[2] - c[1]) * (t - 1)
        }
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .black
        paint.contentsGravity = .resize
        paint.magnificationFilter = .linear
        layer?.addSublayer(paint)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true); paint.frame = bounds; CATransaction.commit()
        wall = nil
        if paint.contents == nil { draw() } else { run() }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        if window != nil { run() }
    }

    func look(_ bytes: [UInt8]) { if !resting { colors.look(bytes); run() } }
    func rest(_ on: Bool) { if on != resting { resting = on; if on { colors.rest() }; run() } }
    func move(to r: CGRect) {
        guard r != goal else { return }
        goal = r
        if clip == .zero { clip = r }
        run()
    }

    private func run() {
        guard window != nil else { return }
        if link == nil {
            let l = displayLink(target: self, selector: #selector(tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 60)
            l.add(to: .main, forMode: .common)
            link = l
        }
        if link?.isPaused == true || last == 0 { last = CACurrentMediaTime(); link?.isPaused = false }
    }
    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime(), step = min(now - last, 0.1)
        last = now
        let flows = colors.flow(step, calm: calm), k = 1 - exp(-step / 0.11)
        func ease(_ a: CGFloat, _ b: CGFloat) -> CGFloat { abs(a - b) < 0.3 ? b : a + (b - a) * k }
        if clip != goal {
            clip = CGRect(x: ease(clip.minX, goal.minX), y: ease(clip.minY, goal.minY), width: ease(clip.width, goal.width), height: ease(clip.height, goal.height))
            wall = nil
        }
        draw()
        if !flows, clip == goal { link.isPaused = true }
    }
    private func draw() {
        guard bounds.width > 1, clip.width > 1 else { return }
        let w = wall ?? Wall(bounds.size, clip: clip)
        wall = w
        CATransaction.begin(); CATransaction.setDisableActions(true); paint.contents = w.picture(colors.now); CATransaction.commit()
    }
}
