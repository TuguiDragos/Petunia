import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Petunia

/// What Petunia reads from YouTube Music, as it was the last time all was well. `always` was there every time, `known` at least once.
struct Baseline: Codable, Equatable {
    struct Names: Codable, Equatable {
        var always: Set<String> = [], known: Set<String> = []
        enum CodingKeys: CodingKey { case always, known }
        init(always: Set<String> = [], known: Set<String> = []) { (self.always, self.known) = (always, known) }
        /// In order, so that a change in the file is easy to read.
        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(always.sorted(), forKey: .always)
            try c.encode(known.sorted(), forKey: .known)
        }
    }
    var pages: [String: Names] = [:]

    /// Several looks in a row. What was in all of them counts as always there, also when Petunia has only now begun to read it.
    mutating func learn(_ looks: [[Part: Set<String>]]) {
        for part in Part.allCases {
            let seen = looks.compactMap { $0[part] }, old = pages[part.rawValue] ?? Names()
            guard var always = seen.first else { continue }
            for names in seen.dropFirst() { always.formIntersection(names) }
            pages[part.rawValue] = Names(always: always.subtracting(old.known).union(old.always.intersection(always)), known: old.known.union(seen.joined()))
        }
    }
    /// `uses` says if Petunia reads this name. What it does not read can go away without a report.
    func changes(in seen: [Part: Set<String>], uses: (String) -> Bool) -> Changes {
        var c = Changes()
        for (part, names) in seen {
            guard let old = pages[part.rawValue] else { continue }
            c.gone.formUnion(old.always.subtracting(names).filter(uses).map { .init(part: part, name: $0) })
            c.new.formUnion(names.subtracting(old.known).filter { !$0.contains(".") }.map { .init(part: part, name: $0) })
        }
        return c
    }
}

/// What the check tries, in the words of someone who uses Petunia.
enum Part: String, CaseIterable, Codable {
    case home = "Discover", search = "Search", album = "Albums", artist = "Artists", playlist = "Playlists", moods = "Moods and genres", more = "Long lists", lyrics = "Lyrics", cover = "Covers"
    case song = "Playing a song", clip = "Video", queue = "Up Next", quality = "Video quality", shuffle = "Shuffle", next = "Next song", repeats = "Repeat"
    static let player: Set<Part> = [.song, .clip, .queue, .quality, .shuffle, .next, .repeats]
    var broken: String {
        switch self {
        case .home: "stays empty."
        case .search: "shows no results."
        case .album, .playlist: "open without their songs."
        case .artist: "have empty pages."
        case .moods: "do not show up."
        case .more: "stop after the first part."
        case .lyrics: "do not show up."
        case .song: "does not work. The music does not start."
        case .clip: "shows no picture."
        case .queue: "stays empty, or does not show which song plays."
        case .quality: "does not change, or takes the clip back to its start."
        case .shuffle: "changes nothing, or stops the song."
        case .next: "does not start."
        case .repeats: "starts the same song again, instead of the next one."
        case .cover: "do not load, are not sharp, or stay the ones of the last song."
        }
    }
}

struct Changes: Equatable {
    struct Name: Hashable { let part: Part, name: String }
    var cannot: Set<Part> = [], gone: Set<Name> = [], new: Set<Name> = []
    var isEmpty: Bool { cannot.isEmpty && gone.isEmpty && new.isEmpty }
    /// YouTube does not show the same page to everyone, so only what happens every time counts.
    static func every(_ tries: [Changes]) -> Changes {
        guard var all = tries.first else { return Changes() }
        for t in tries.dropFirst() { all.cannot.formIntersection(t.cannot); all.gone.formIntersection(t.gone); all.new.formIntersection(t.new) }
        return all
    }
}

/// The issue on GitHub: what you notice, what changed, what to do, and the technical names at the end.
struct Report: Codable, Equatable {
    enum Level: String, Codable { case fine, changed, broken, unreachable }
    var level: Level, title: String, text: String

    /// `place` gives the line of Petunia that reads a name.
    init(_ c: Changes, reached: Bool, tried: Set<Part>, place: @escaping (String) -> String?) {
        guard reached else {
            (level, title, text) = (.unreachable, "YouTube Music could not be reached", "The check could not open YouTube Music. This says nothing about Petunia.")
            return
        }
        guard !c.isEmpty else { (level, title, text) = (.fine, "Petunia works with YouTube Music", "Everything works, and nothing has changed."); return }
        let parts = { (s: Set<Part>) in Part.allCases.filter(s.contains) }
        let words = { (n: [String]) in n.count < 2 ? n.joined() : n.dropLast().joined(separator: ", ") + " and " + n.last! }
        let touched = parts(Set((c.gone.union(c.new)).map(\.part)))
        var s: [String] = []
        if c.cannot.isEmpty {
            level = .changed
            title = "Get ready: YouTube Music is changing, and Petunia still works"
            s.append("YouTube Music has started to change. Petunia still works, so there is time to prepare.")
            s.append("## What you will notice\n\nNothing, for now.")
        } else {
            level = .broken
            title = "Petunia needs a fix: " + words(parts(c.cannot).map(\.rawValue))
            s.append("YouTube Music has changed, and a part of Petunia no longer works.")
            s.append("## What you will notice\n\n" + parts(c.cannot).map { "- **\($0.rawValue)** \($0.broken)" }.joined(separator: "\n"))
        }
        s.append("## What changed on YouTube Music\n\n" + (touched.isEmpty ? "The page looks the same as before, so the cause is somewhere else. The run of the check may say more." : touched.map { p in
            let gone = c.gone.count { $0.part == p }, new = c.new.count { $0.part == p }
            let left = gone == 0 ? "" : gone == 1 ? "something Petunia reads is gone" : "\(gone) things Petunia reads are gone"
            let came = new == 0 ? "" : new == 1 ? "something new has appeared" : "\(new) new things have appeared"
            return "- **\(p.rawValue)**: " + [left, came].filter { !$0.isEmpty }.joined(separator: ", and ") + "." + (gone > 0 && new > 0 ? " It is probably a new version of the same thing." : "")
        }.joined(separator: "\n")))
        s.append("## What to do\n\n" + (c.cannot.isEmpty
            ? "1. Look at the names below, and see what is different on the page.\n2. Teach Petunia to read both versions, so that nothing breaks when the old one goes away.\n3. Add the new names to `youtube.json`, so that the check knows them."
            : "1. Look at the names below. They show what Petunia was looking for, and what is there now.\n2. Teach Petunia to read the new version.\n3. Run the check again. When everything works, this issue closes by itself."))
        let fine = parts(tried.subtracting(c.cannot))
        let missed = parts(Set(Part.allCases).subtracting(tried).subtracting(tried.isDisjoint(with: Part.player) ? Part.player : []))
        if !c.cannot.isEmpty, !fine.isEmpty {
            s.append("## What still works\n\n" + words(fine.map(\.rawValue)) + "." + (missed.isEmpty ? "" : " The check could not get to \(words(missed.map(\.rawValue)))."))
        }
        let row = { (n: Changes.Name, what: String) in "| \(n.part.rawValue) | `\(n.name)` | \(what) | \(place(n.name) ?? "Not yet") |" }
        let rank = { (n: Changes.Name) in (Part.allCases.firstIndex(of: n.part)!, n.name) }, order = { (a: Changes.Name, b: Changes.Name) in rank(a) < rank(b) }
        if !touched.isEmpty {
            s.append("<details>\n<summary><strong>Technical names</strong></summary>\n\n| Part | Name | What happened | Where Petunia reads it |\n| --- | --- | --- | --- |\n"
                + (c.gone.sorted(by: order).map { row($0, "Gone") } + c.new.sorted(by: order).map { row($0, "New") }).joined(separator: "\n") + "\n\n</details>")
        }
        s.append("<sub>The check tried 3 times, without an account, and got the same result each time."
            + (tried.isDisjoint(with: Part.player) ? " It did not play music, because YouTube does not play for servers." : "") + "</sub>")
        text = s.joined(separator: "\n\n")
    }
}

@Test func theWatchTellsWhatChanged() {
    var b = Baseline()
    b.learn([[.search: ["shelfRenderer", "shelfRenderer.title", "chipRenderer"]], [.search: ["shelfRenderer", "shelfRenderer.title", "podcastRenderer"]]])
    #expect(b.pages["Search"]?.always == ["shelfRenderer", "shelfRenderer.title"])
    var later = b
    later.learn([[.search: ["shelfRenderer", "chipRenderer", "starRenderer"]], [.search: ["shelfRenderer", "chipRenderer", "starRenderer"]]])
    #expect(later.pages["Search"]?.always == ["shelfRenderer", "starRenderer"])   // one is gone, one is new, and the chips were not always there
    let same = b.changes(in: [.search: ["shelfRenderer", "shelfRenderer.title", "chipRenderer"]]) { _ in true }
    #expect(same.isEmpty)
    let changed = b.changes(in: [.search: ["shelfRenderer", "shelfViewModel", "shelfViewModel.name"]]) { _ in true }
    #expect(changed.gone.map(\.name) == ["shelfRenderer.title"] && changed.new.map(\.name) == ["shelfViewModel"])
    #expect(b.changes(in: [.search: ["shelfRenderer"]]) { _ in false }.gone.isEmpty)   // Petunia does not read it
    #expect(Changes.every([changed, same]).isEmpty)   // seen once, so it does not count
    let ready = Report(changed, reached: true, tried: [.search]) { _ in "Bridge.swift, line 1" }
    #expect(ready.level == .changed && ready.text.contains("| Search | `shelfViewModel` | New | Bridge.swift, line 1 |"))
    var fails = changed; fails.cannot = [.search]
    let fix = Report(fails, reached: true, tried: [.search, .album]) { _ in nil }
    #expect(fix.level == .broken && fix.title == "Petunia needs a fix: Search" && fix.text.contains("## What still works\n\nAlbums. The check could not get to Discover, Artists,"))
    #expect(Report(changed, reached: false, tried: []) { _ in nil }.level == .unreachable)
}
