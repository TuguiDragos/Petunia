import SwiftUI

/// Words side by side, on as many rows as they need. With a `width`, the rows are set once for it, and the words move to their new places.
struct Flow: Layout {
    var spacing: CGFloat, lineSpacing: CGFloat, width: CGFloat?
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width ?? proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, arrange(width ?? bounds.width, subviews).points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, w: CGFloat = 0, points: [CGPoint] = []
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += h + lineSpacing; h = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; h = max(h, s.height); w = max(w, x - spacing)
        }
        return (points, CGSize(width: w, height: y + h))
    }
}

/// A line that lights up word by word. The letters never move.
struct KaraokeLine: View {
    let line: LyricLine
    let time: Double
    let size: CGFloat
    var gray = true
    var width: CGFloat?
    var body: some View {
        let progress = line.progress(at: time)
        Flow(spacing: size * 0.25, lineSpacing: size * 0.08, width: width) {
            ForEach(Array(line.words.enumerated()), id: \.offset) { i, w in
                Text(w.text).foregroundStyle(.white.opacity(gray ? 0.38 : 0)).overlay { if progress[i] > 0 { Text(w.text).foregroundStyle(.white).mask { light(progress[i], over: w.text.count) } } }
            }
        }
        .font(.system(size: size, weight: .bold))
        .accessibilityElement().accessibilityLabel(line.text)
    }

    /// The edge of the light is about two letters wide, so no letter lights up at once.
    private func light(_ p: Double, over letters: Int) -> LinearGradient {
        let edge = min(2.2 / Double(max(letters, 1)), 1), head = p * (1 + edge)
        return LinearGradient(stops: [.init(color: .black.opacity(min(head / edge, 1)), location: max(head - edge, 0)), .init(color: .black.opacity(max((head - 1) / edge, 0)), location: min(head, 1))], startPoint: .leading, endPoint: .trailing)
    }
}

/// The only place that draws many times a second.
struct LiveLine: View {
    @Environment(Player.self) private var player
    let line: LyricLine
    let size: CGFloat
    var gray = true
    var width: CGFloat?
    var body: some View {
        let now = player.elapsed
        KaraokeLine(line: line, time: now < line.start - 0.5 ? line.end : now, size: size, gray: gray, width: width)   // after a jump it leaves with its light on
    }
}

/// The lines of a song. The current one moves first and the ones below follow. The wheel moves them freely, and after a few seconds they return to the song.
struct LyricsColumn: View {
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Given from outside, so the lines keep their look while they leave for the next song.
    let lyrics: [LyricLine], sung: Int?
    /// The width it has, or will have once Up Next has opened or closed.
    let width: CGFloat
    /// The controls are hidden, so the line that is sung goes to the middle of the window.
    let alone: Bool
    @State private var heights: [Int: CGFloat] = [:]
    /// Where the wheel has left the lines. They stay there while the song goes on.
    @State private var held: Double?
    /// The line you have just picked, and where the lines were. The lines on the way are drawn from the start, so none shows up late.
    @State private var picked: Pick?
    private struct Pick: Equatable { let line: Int, from: Double }
    /// A long jump on the bar. The lines in the middle of the way are left out, so the others scroll past without a gap.
    @State private var trip: Trip?
    private struct Trip: Equatable {
        let from: Int, to: Int
        var skipped: Range<Int> { min(from, to) + 5 ..< max(from, to) - 4 }   // just out of sight at both ends
    }
    @State private var turns = 0

    var body: some View {
        GeometryReader { g in
            // Letters have one size. In a narrow column everything is drawn smaller, because that can be animated.
            let size: CGFloat = 38, small: CGFloat = width < 520 ? 0.79 : 1, gap = size * 0.62, current = sung ?? 0
            let skipped = trip?.skipped ?? 0..<0
            let tops = lyrics.indices.reduce(into: [0.0]) { $0.append($0.last! + (skipped.contains($1) ? 0 : ((heights[$1] ?? Self.height(rows: breaks(lyrics[$1], size, width / small).count + 1, size)) + gap) * small)) }
            // The line that is sung is in the middle of the room between the menus and the player, next to the cover.
            let room = alone ? 0...g.size.height : SongLayout.top...max(g.size.height - SongLayout.foot, SongLayout.top + 1)
            let last = tops.count - 1, at = min(current, last), tall = tops[min(at + 1, last)] - tops[at] - gap * small, place = (room.lowerBound + room.upperBound - tall) / 2
            let looking = held != nil, shift = held ?? place - tops[at], shifts: [Double] = [shift] + (picked.map { [$0.from, place - tops[min($0.line, last)]] } ?? []) + (trip.map { [place - tops[min($0.from, last)], place - tops[min($0.to, last)]] } ?? [])
            ZStack(alignment: .topLeading) {
                ForEach(Array(lyrics.enumerated()), id: \.offset) { i, line in
                    let top = tops[i], y = top + shift, d = abs(i - current), seen = Self.seen(y + (tops[i + 1] - top) / 2, in: room)
                    if !skipped.contains(i), shifts.contains(where: { top + $0 > room.lowerBound - 260 && top + $0 < room.upperBound + 160 }) { Button { turns = 0; picked = Pick(line: i, from: shift) } label: {
                        ZStack(alignment: .topLeading) {
                            KaraokeLine(line: line, time: -1, size: size, width: width / small)
                                .overlay(alignment: .topLeading) {
                                    if i == current { LiveLine(line: line, size: size, gray: false, width: width / small).accessibilityHidden(true).transition(.asymmetric(insertion: .identity, removal: .opacity)) }
                                }
                                .id(breaks(line, size, width / small)).transition(.after)   // a line with new rows fades in, the others only move
                        }
                        .frame(width: width / small, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle(depth: 0.98))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in withAnimation(heights[i] == nil ? nil : .smooth) { heights[i] = h } }
                    .scaleEffect(i == current ? 1 : 0.94, anchor: .leading).scaleEffect(small, anchor: .topLeading)
                    .blur(radius: looking || d < 2 || seen == 0 ? 0 : min(Double(d - 1) * 0.9, 3.5))
                    .opacity((i == current ? 1 : looking ? 0.9 : max(0.45, 1.1 - Double(d) * 0.14)) * seen)
                    .offset(y: y)
                    .animation(reduceMotion ? nil : trip != nil ? .smooth(duration: 0.9) : .spring(duration: 0.75, bounce: 0.1).delay(i > current ? min(Double(i - current), 7) * 0.045 : 0), value: current)
                    .transition(.after) }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .overlay { Wheel { if trip == nil { look(at: min(max(shift + $0, place - tops[last] + 80), place + 80)) } } }
        }
        .onChange(of: lyrics) { heights = [:]; held = nil; picked = nil; trip = nil }
        .onChange(of: player.aim) {
            guard let t = player.aim, held == nil, trip == nil, !reduceMotion else { return }
            let from = sung ?? 0, to = Player.line(at: t, in: lyrics, now: nil) ?? 0
            if abs(to - from) > 10 { trip = Trip(from: from, to: to) }
        }
        .task(id: trip) {
            guard trip != nil else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { trip = nil }
        }
        .task(id: picked) {
            guard let picked, lyrics.indices.contains(picked.line) else { return }
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(Self.home) { player.seek(lyrics[picked.line].start); held = nil }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self.picked = nil }
        }
        .task(id: turns) {
            guard turns > 0 else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation(Self.home) { held = nil } }
        }
    }

    /// Lines fade towards the top and the bottom. Each fades by itself, because one mask over all of them makes the movement slow.
    private static func seen(_ y: Double, in room: ClosedRange<CGFloat>) -> Double {
        let at = (y - room.lowerBound) / (room.upperBound - room.lowerBound), part = min(max(min(at - 0.05, 0.95 - at) / 0.17, 0), 1)
        return part * part * (3 - 2 * part)
    }
    private static func height(rows: Int, _ size: CGFloat) -> CGFloat {
        let f = NSFont.systemFont(ofSize: size, weight: .bold)
        return CGFloat(rows) * (f.ascender - f.descender + f.leading).rounded(.up) + CGFloat(rows - 1) * size * 0.08
    }
    private static var widths: [String: CGFloat] = [:]
    private static func width(_ word: String, _ size: CGFloat) -> CGFloat {
        if let w = widths[word] { return w }
        if widths.count > 4000 { widths = [:] }
        let w = (word as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold)]).width
        widths[word] = w
        return w
    }
    private func breaks(_ line: LyricLine, _ size: CGFloat, _ room: CGFloat) -> [Int] {
        var x: CGFloat = 0
        return line.words.indices.filter { i in
            let w = Self.width(line.words[i].text, size), new = x > 0 && x + w > room
            x = (new ? 0 : x) + w + size * 0.25
            return new
        }
    }
    private func look(at place: Double) {
        if held == nil { withAnimation(.smooth(duration: 0.25)) { held = place } } else { held = place }
        turns += 1
    }
    private static let home = Animation.spring(duration: 0.6, bounce: 0.1)
}
