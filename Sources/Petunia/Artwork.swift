import SwiftUI

enum Artwork: Equatable {
    case empty, image(NSImage)
    var isEmpty: Bool { self == .empty }
}

struct ArtworkView: View {
    let art: Artwork
    var radius: CGFloat = 8
    var ratio: CGFloat = 1
    var body: some View {
        switch art {
        case .image(let i):
            Color.clear.aspectRatio(ratio, contentMode: .fit)
                .overlay { ZStack { Image(nsImage: i).resizable().interpolation(.high).antialiased(true).scaledToFill().id(ObjectIdentifier(i)).transition(.opacity) } }
                .clipShape(.rect(cornerRadius: radius, style: .continuous))
                .accessibilityHidden(true)
        case .empty:
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(0.08)).aspectRatio(ratio, contentMode: .fit)
                .overlay { Note() }
        }
    }
}
/// Shows up only when a cover takes long. Otherwise it would flash before every cover.
private struct Note: View {
    @State private var late = false
    var body: some View {
        Image(systemName: "music.note").font(.title2).foregroundStyle(.white.opacity(late ? 0.4 : 0))
            .task { try? await Task.sleep(for: .seconds(0.6)); if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { late = true } } }
    }
}

struct RGB: Hashable, Sendable {
    var r, g, b: Double
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
    var peak: Double { max(r, g, b) }
    var saturation: Double { peak == 0 ? 0 : (peak - min(r, g, b)) / peak }
    var color: Color { Color(red: r, green: g, blue: b) }
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }
    init(hex: UInt32) { self.init(Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255) }
    func mixed(_ o: RGB, _ k: Double) -> RGB { RGB(r + (o.r - r) * k, g + (o.g - g) * k, b + (o.b - b) * k) }
    func darkened(to limit: Double) -> RGB { luminance > limit ? mixed(RGB(0, 0, 0), 1 - limit / luminance) : self }
    func lightened(to limit: Double) -> RGB { luminance < limit ? mixed(RGB(1, 1, 1), (limit - luminance) / (1 - luminance)) : self }
    var brightest: RGB { peak < 0.02 ? RGB(1, 1, 1) : RGB(r / peak, g / peak, b / peak) }
    func distance(_ o: RGB) -> Double { abs(r - o.r) + abs(g - o.g) + abs(b - o.b) }
}

extension View {
    /// The symbol is drawn once in white and the color is laid over it. Drawing it again for every step of a color slows down the whole app.
    func flows(_ color: Color) -> some View { foregroundStyle(.white).colorMultiply(color) }
}
extension Animation {
    static let recolor = Animation.smooth(duration: 1.1)
}

/// The colors of the window. The background is always dark and the accent always light enough to be seen on it.
struct Palette: Hashable, Sendable {
    var deep, mid, glow, accent: Color
    /// The brightest accent, for the name of what is playing. Gray turns white.
    var lit: Color
    static let idle = Palette(main: RGB(hex: 0x1A2230), second: RGB(hex: 0x3A4A66), accent: RGB(hex: 0xC9D3E6))

    init(main: RGB, second: RGB, accent: RGB) {
        deep = main.darkened(to: 0.065).color
        mid = second.darkened(to: 0.14).color
        glow = accent.mixed(second, 0.35).darkened(to: 0.21).color
        self.accent = accent.lightened(to: 0.52).color
        lit = accent.brightest.lightened(to: 0.72).color
    }

    @MainActor static func of(_ image: NSImage) async -> Palette {
        guard let i = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .idle }
        return await read(i)
    }
    @concurrent nonisolated private static func read(_ image: CGImage) async -> Palette { Palette(image: image) }

    /// Puts the pixels in 64 groups of colors, then picks the most common, a second one that differs, and the most vivid.
    init(image: CGImage) {
        let n = 40
        var px = [UInt8](repeating: 0, count: n * n * 4)
        px.withUnsafeMutableBytes { buf in
            CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var bins: [Int: (RGB, Double)] = [:]
        for i in stride(from: 0, to: px.count, by: 4) {
            let c = RGB(Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255)
            let k = Int(px[i] >> 6) << 4 | Int(px[i + 1] >> 6) << 2 | Int(px[i + 2] >> 6)
            let (sum, w) = bins[k] ?? (RGB(0, 0, 0), 0)
            bins[k] = (RGB(sum.r + c.r, sum.g + c.g, sum.b + c.b), w + 1)
        }
        let total = Double(n * n)
        let colors = bins.values.map { (RGB($0.0.r / $0.1, $0.0.g / $0.1, $0.0.b / $0.1), $0.1 / total) }
        // Vivid colors count more, or the background looks washed out.
        let ranked = colors.sorted { $0.1 * (0.2 + $0.0.saturation) > $1.1 * (0.2 + $1.0.saturation) }
        let main = ranked[0].0
        let second = ranked.first { $0.0.distance(main) > 0.45 }?.0 ?? main.mixed(RGB(1, 1, 1), 0.25)
        let vivid = colors.filter { $0.1 > 0.008 }.max { a, b in
            func score(_ c: (RGB, Double)) -> Double { c.0.saturation * c.0.peak * (0.6 + min(c.1 * 4, 0.6)) + 0.25 * min(c.0.distance(main), 1) }
            return score(a) < score(b)
        }?.0 ?? second
        self.init(main: main, second: second, accent: vivid)
    }
}
