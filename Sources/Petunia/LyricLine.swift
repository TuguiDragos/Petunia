import Foundation

struct LyricLine: Hashable, Sendable {
    struct Word: Hashable, Sendable { var text: String; var start: Double? }
    var start: Double, end: Double
    var words: [Word]
    var text: String { words.map(\.text).joined(separator: " ") }

    /// How much of each word was sung, from 0 to 1. Without its own timing, it is guessed from its length.
    func progress(at t: Double) -> [Double] {
        if words.allSatisfy({ $0.start != nil }) {
            return words.indices.map { i in
                let from = words[i].start!, to = i + 1 < words.count ? words[i + 1].start! : end
                return min(max((t - from) / max(to - from, 0.05), 0), 1)
            }
        }
        let total = Double(words.reduce(0) { $0 + $1.text.count + 1 }), sung = (end - start) * 0.85
        var from = start
        return words.map { word in
            let d = sung * Double(word.text.count + 1) / total
            defer { from += d }
            return min(max((t - from) / d, 0), 1)
        }
    }
}

extension [LyricLine] {
    func moved(_ by: Double) -> [LyricLine] { compactMap { $0.moved(by) } }
}
extension LyricLine {
    /// The same line, moved in time. Returns nil when it ends before the clip begins.
    func moved(_ by: Double) -> LyricLine? {
        guard end + by > 0 else { return nil }
        return LyricLine(start: start + by, end: end + by, words: words.map { .init(text: $0.text, start: $0.start.map { $0 + by }) })
    }
    init(start: Double, end: Double, text: String) {
        self.init(start: start, end: end, words: text.split(separator: " ").map { .init(text: String($0)) })
    }
}

/// Where each part of a song is heard in its clip. A clip often starts with a scene, and lyrics are timed for the song alone.
struct SongMap: Equatable, Sendable {
    /// The start in the clip, the start in the song, and the length.
    struct Part: Equatable, Sendable { var here, there, lasts: Double }
    var length: Double
    var parts: [Part]

    /// Where this moment of the clip is in the song.
    func song(at time: Double) -> Double {
        guard let p = parts.last(where: { $0.here <= time }) ?? parts.first else { return time }
        return max(time - p.here + p.there, 0)
    }
    /// The lines, at the times they are sung in the clip. Lines that the clip leaves out are left out here too.
    func lay(_ lines: [LyricLine]) -> [LyricLine] {
        lines.compactMap { line in
            guard !parts.isEmpty else { return line }
            let i = parts.lastIndex { $0.there <= line.start + 0.3 } ?? 0, part = parts[i], by = part.here - part.there
            let left = line.start > part.there + part.lasts && i + 1 < parts.count && line.start + by >= parts[i + 1].here - 0.3
            return left ? nil : line.moved(by)
        }
    }
}

enum LyricParser {
    /// The LRC format: `[mm:ss.xx] line`. An empty line ends the one before it.
    static func lrc(_ source: String, duration: Double) -> [LyricLine] {
        var raw: [(Double, String)] = []
        for row in source.split(whereSeparator: \.isNewline) {
            var rest = row[...], times: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let p = rest[rest.index(after: rest.startIndex)..<close].split(separator: ":")
                if p.count == 2, let m = Double(p[0]), let s = Double(p[1]) { times.append(m * 60 + s) }
                rest = rest[rest.index(after: close)...].drop { $0 == " " }
            }
            for t in times { raw.append((t, rest.trimmingCharacters(in: .whitespaces))) }
        }
        raw.sort { $0.0 < $1.0 }
        return raw.indices.compactMap { i -> LyricLine? in
            let (start, text) = raw[i]
            guard !text.isEmpty else { return nil }
            let next = i + 1 < raw.count ? raw[i + 1].0 : max(duration, start + 4)
            return LyricLine(start: start, end: cap(start, next, text), text: text)
        }
    }

    /// The "lyricsfile" format of LRCLIB, with a time for each word. Reads only the part of YAML it uses.
    static func words(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = [], inLines = false
        func value(_ s: Substring) -> String {
            var v = s.trimmingCharacters(in: .whitespaces)
            if v.count >= 2, let q = v.first, q == "'" || q == "\"", v.last == q {
                v = String(v.dropFirst().dropLast())
                v = q == "'" ? v.replacingOccurrences(of: "''", with: "'") : v.replacingOccurrences(of: "\\\"", with: "\"")
            }
            return v.trimmingCharacters(in: .whitespaces)
        }
        for row in source.split(whereSeparator: \.isNewline) {
            if row.hasPrefix("lines:") { inLines = true; continue }
            guard inLines else { continue }
            let indent = row.prefix { $0 == " " }.count, body = row.dropFirst(indent)
            guard let colon = body.firstIndex(of: ":") else { continue }
            let key = body[..<colon], val = value(body[body.index(after: colon)...])
            switch (indent, key) {
            case (0, "- text"): lines.append(.init(start: 0, end: 0, words: []))
            case (0, _) where !body.hasPrefix("-"): inLines = false
            case (2, "start_ms"): if !lines.isEmpty { lines[lines.count - 1].start = (Double(val) ?? 0) / 1000 }
            case (2, "end_ms"): if !lines.isEmpty { lines[lines.count - 1].end = (Double(val) ?? 0) / 1000 }
            case (2, "- text"): if !lines.isEmpty { lines[lines.count - 1].words.append(.init(text: val)) }
            case (4, "start_ms"):
                if let w = lines.last?.words.count, w > 0 { lines[lines.count - 1].words[w - 1].start = Double(val).map { $0 / 1000 } }
            default: break
            }
        }
        lines = lines.filter { !$0.words.isEmpty }
        for i in lines.indices where lines[i].end <= lines[i].start { lines[i].end = i + 1 < lines.count ? lines[i + 1].start : lines[i].start + 5 }
        return lines
    }

    /// A line followed by a long pause ends before the next one starts.
    private static func cap(_ start: Double, _ next: Double, _ text: String) -> Double {
        let sung = max(4, Double(text.count) * 0.16)
        return next - start > sung * 2 ? start + sung : next
    }
}
