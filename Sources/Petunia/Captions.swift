import Foundation

/// The captions YouTube has for a clip. They show when each line is really sung in it.
struct Captions: Decodable, Sendable {
    /// Written by a person, not guessed by YouTube.
    let written: Bool
    let events: [Event]
    struct Event: Sendable { var start: Double, pieces: [(later: Double, text: String)] }

    private var starts: [(at: Double, words: [Substring])] {
        var all: [(at: Double, word: Substring, first: Bool)] = []
        for e in events {
            var begins = true
            for p in e.pieces {
                for (n, w) in Self.words(p.text).enumerated() { all.append((e.start + p.later, w, begins || !written && n == 0)); begins = false }
            }
        }
        return all.indices.filter { all[$0].first }.map { i in (all[i].at, all[i..<min(i + 4, all.count)].map(\.word)) }
    }

    /// How much later the lines are sung in the clip, or nil when it is not sure. Every line votes for the places where its first words are heard, and the
    /// shift with the most votes wins. A chorus repeats, so a large shift needs more votes.
    func shift(of lines: [LyricLine], within reach: Double = .infinity) -> Double? {
        let starts = starts
        var votes: [(by: Double, line: Int)] = []
        for (n, line) in lines.enumerated() {
            let w = Array(Self.words(line.text).prefix(4))
            guard w.count > 1 else { continue }
            for s in starts where abs(s.at - line.start) <= reach && Self.same(w, s.words) { votes.append((s.at - line.start, n)) }
        }
        votes.sort { $0.by < $1.by }
        var best = 0, place = 0..<0, from = 0
        for i in votes.indices {
            while votes[i].by - votes[from].by > 1.2 { from += 1 }
            let agree = Set(votes[from...i].map(\.line)).count
            if agree > best { (best, place) = (agree, from..<i + 1) }
        }
        guard best >= 5 else { return nil }
        let by = votes[place.lowerBound + place.count / 2].by
        return Double(best) >= Double(Set(votes.map(\.line)).count) * (abs(by) > 4 ? 0.55 : 0.4) ? by : nil
    }

    var lines: [LyricLine] {
        guard written else { return [] }
        let all = events.compactMap { e -> (Double, String)? in
            let text = e.pieces.map(\.text).joined().replacing(/\[[^\]]*\]|\([^\)]*\)|[♪♫#]/, with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return text.contains(where: \.isLetter) ? (e.start, text) : nil
        }
        guard all.count > 7 else { return [] }
        return all.indices.map { i in LyricLine(start: all[i].0, end: min(i + 1 < all.count ? all[i + 1].0 : .infinity, all[i].0 + 8), text: all[i].1) }
    }

    private static func same(_ a: [Substring], _ b: [Substring]) -> Bool {
        let n = min(a.count, b.count), hits = zip(a, b).count { $0 == $1 }
        return n > 1 && (hits == n || n > 3 && hits > 2)
    }
    private static func words(_ s: String) -> [Substring] {
        s.replacing(/\([^\)]*\)|\[[^\]]*\]/, with: " ").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .replacing(/['’]/, with: "").split { !$0.isLetter && !$0.isNumber }
    }
}

extension Captions.Event: Decodable {
    init(from decoder: any Decoder) throws {
        var c = try decoder.unkeyedContainer()
        start = try c.decode(Double.self)
        pieces = try c.decode([Piece].self).map { ($0.later, $0.text) }
    }
    private struct Piece: Decodable {
        let later: Double, text: String
        init(from decoder: any Decoder) throws { var c = try decoder.unkeyedContainer(); later = try c.decode(Double.self); text = try c.decode(String.self) }
    }
}
