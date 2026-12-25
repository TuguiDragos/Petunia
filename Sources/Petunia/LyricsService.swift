import Foundation

/// Lyrics from lrclib.net. Only the title, the artist and the length of the song are sent.
enum LyricsService {
    enum Result: Sendable { case synced([LyricLine]), plain(String), instrumental, none }

    struct Found: Sendable {
        var synced: [(length: Double, lines: [LyricLine])] = []
        var plain = "", instrumental = false

        /// Picks the lyrics that fit what is playing. With the map of YouTube, the length decides and the captions only correct it. Without a map, only the
        /// captions can tell where the lines belong.
        func fit(_ length: Double, map: SongMap? = nil, clip: Bool = false, captions: Captions? = nil) -> Result {
            if !clip || map != nil, let e = synced.first(where: { length <= 0 || abs($0.length - length) <= 4 }) {
                let lines = map?.lay(e.lines) ?? e.lines, by = captions?.shift(of: lines, within: 8) ?? 0
                return .synced(abs(by) < 0.5 ? lines : lines.moved(by))
            }
            if let captions { for e in synced.prefix(3) { if let by = captions.shift(of: e.lines) { return .synced(e.lines.moved(by)) } } }
            if clip, map == nil, let e = synced.first(where: { abs($0.length - length) <= 2 }) { return .synced(e.lines) }
            if let lines = captions?.lines, !lines.isEmpty { return .synced(lines) }
            return instrumental ? .instrumental : plain.isEmpty ? .none : .plain(plain)
        }
    }

    private struct Entry: Decodable, Sendable {
        let duration: Double?, instrumental: Bool?, hasWordSync: Bool?
        let plainLyrics: String?, syncedLyrics: String?, lyricsfile: String?
    }

    /// Returns nil when the service did not answer. That says nothing about the song.
    static func find(title: String, artist: String, length: Double) async -> Found? {
        var all: [Entry] = []
        let near = { (e: Entry) in length <= 0 || abs((e.duration ?? 0) - length) <= 4 }
        for (n, name) in names(title, artist: artist).enumerated() {
            guard let some = await ask("search", name) else { return nil }
            all += some
            if some.contains(where: { near($0) && ($0.syncedLyrics?.isEmpty == false || $0.instrumental == true) }) { break }
            // For well-known songs the search leaves many out, so we ask by length too.
            if n == 0, length > 0, !some.isEmpty { all += await ask("get", name, length: length) ?? [] }
            if all.contains(where: { near($0) && $0.syncedLyrics?.isEmpty == false }) { break }
        }
        return sort(all, length)
    }
    private static func sort(_ all: [Entry], _ length: Double) -> Found {
        // Among the good ones, those with a time for every word come first.
        let far = { (e: Entry) in let d = abs((e.duration ?? 0) - length); return d <= 4 && e.hasWordSync == true ? d - 10 : d }
        var f = Found()
        for e in all.sorted(by: { far($0) < far($1) }) {
            let lines = e.hasWordSync == true ? e.lyricsfile.map(LyricParser.words) ?? [] : []
            let laid = lines.isEmpty ? e.syncedLyrics.map { LyricParser.lrc($0, duration: e.duration ?? length) } ?? [] : lines
            if !laid.isEmpty { f.synced.append((e.duration ?? 0, laid)) }
            if f.plain.isEmpty { f.plain = e.plainLyrics ?? "" }
        }
        f.instrumental = f.synced.isEmpty && all.min { far($0) < far($1) }?.instrumental == true
        return f
    }

    /// Returns nil when there is no answer. When the service is busy, it says how long to wait, and we do.
    private static func ask(_ what: String, _ name: Name, length: Double? = nil) async -> [Entry]? {
        var c = URLComponents(string: "https://lrclib.net/api/\(what)")!
        c.queryItems = [.init(name: "track_name", value: name.title), .init(name: "artist_name", value: name.artist)] + (length.map { [.init(name: "duration", value: String(Int($0.rounded())))] } ?? [])
        var r = URLRequest(url: c.url!, timeoutInterval: 12)
        r.setValue("Petunia/0.1", forHTTPHeaderField: "User-Agent")
        for pause in [2.0, 5, 10, 0] {
            var wait = pause
            if let (data, answer) = try? await URLSession.shared.data(for: r), let http = answer as? HTTPURLResponse {
                if http.statusCode == 404 { return [] }   // nothing with that length
                if http.statusCode == 200 { return (try? JSONDecoder().decode([Entry].self, from: data)) ?? (try? JSONDecoder().decode(Entry.self, from: data)).map { [$0] } ?? [] }
                wait = max(pause, min(http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 0, 30))
            }
            if Task.isCancelled || pause == 0 { return nil }
            try? await Task.sleep(for: .seconds(wait))
        }
        return nil
    }

    struct Name: Hashable, Sendable { let title, artist: String }
    /// What to search for, in order: the names as they are, then without the extra words, then as "Artist - Title".
    static func names(_ title: String, artist: String) -> [Name] {
        let first = { (s: String) -> String in
            let one = s.split(separator: /(?i)\s*(?:,|&|\/|\bx\b|\bfeat\b\.?|\bft\b\.?|\bvs\b\.?)\s*/, omittingEmptySubsequences: true).first.map(String.init) ?? s
            return one.trimmingCharacters(in: .whitespaces)
        }
        let whole = clean(title, artist: artist)
        var bare = whole.split(separator: /\s*[|｜]\s*/).first.map(String.init) ?? whole
        bare = bare.replacing(/(?i)\s*[\(\[]\s*(feat|ft|with|prod)\b[^\)\]]*[\)\]]/, with: "").replacing(/(?i)\s+(feat|ft)\b\.? .*$/, with: "").replacing(/(?i)\s*-?\s*\bofficial\b.*$/, with: "")
        bare = String(String.UnicodeScalarView(bare.unicodeScalars.filter { !($0.properties.isEmojiPresentation || $0.value == 0xFE0F) })).trimmingCharacters(in: CharacterSet(charactersIn: " -–"))
        var all = [Name(title: whole, artist: artist), Name(title: bare, artist: first(artist))]
        if let r = bare.range(of: " - ") { all.append(Name(title: String(bare[r.upperBound...]), artist: first(String(bare[..<r.lowerBound])))) }
        var seen = Set<Name>()
        return all.filter { !$0.title.isEmpty && seen.insert($0).inserted }
    }

    /// "Artist - Title (Official Video)" → "Title"
    static func clean(_ title: String, artist: String) -> String {
        var t = title
        t = t.replacing(/(?i)\s*[\(\[][^\)\]]*(official|video|audio|lyric|visuali[sz]er|remaster|4k|hd)[^\)\]]*[\)\]]/, with: "")
        if let r = t.range(of: " - "), t[..<r.lowerBound].caseInsensitiveCompare(artist) == .orderedSame { t = String(t[r.upperBound...]) }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? title : t
    }
}
