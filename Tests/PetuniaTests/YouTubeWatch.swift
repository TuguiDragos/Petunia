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
    case song = "Playing a song", ads = "Ads", clip = "Video", queue = "Up Next", quality = "Video quality", shuffle = "Shuffle", next = "Next song", repeats = "Repeat"
    static let player: Set<Part> = [.song, .ads, .clip, .queue, .quality, .shuffle, .next, .repeats]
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
        case .ads: "are taken for songs. They play without their card, and the bar and the name are wrong."
        case .clip: "shows no picture."
        case .queue: "stays empty, or does not show which song plays."
        case .quality: "does not change, or takes the video back to its start."
        case .shuffle: "changes nothing, or stops the song."
        case .next: "does not start."
        case .repeats: "starts the same song again, instead of the next one."
        case .cover: "do not load, are not sharp, or stay the ones of the last song."
        }
    }
    /// Where to begin when no name on the page has changed.
    var start: String {
        switch self {
        case .home, .search, .album, .artist, .playlist: "readSections"
        case .moods: "musicNavigationButtonRenderer"
        case .more: "nextContinuationData"
        case .lyrics: "lrclib.net"
        case .cover: "ytimg"
        case .song: "loadVideoById"
        case .ads: "ad-showing"
        case .clip: "videoWidth"
        case .queue: "automixItems"
        case .quality: "setPlaybackQualityRange"
        case .shuffle: "SHUFFLE"
        case .next: "handlers.nexttrack"
        case .repeats: "SHIFT_AUTOPLAY_ITEMS"
        }
    }
}

struct Changes: Equatable {
    struct Name: Hashable { let part: Part, name: String }
    /// The parts that do not work, each with what is missing. Nothing in the list means that the whole part does not work.
    var cannot: [Part: Set<String>] = [:]
    var gone: Set<Name> = [], new: Set<Name> = []
    var isEmpty: Bool { cannot.isEmpty && gone.isEmpty && new.isEmpty }
    /// YouTube does not show the same page to everyone, so only what happens every time counts.
    static func every(_ tries: [Changes]) -> Changes {
        guard var all = tries.first else { return Changes() }
        for t in tries.dropFirst() {
            all.cannot = all.cannot.filter { t.cannot[$0.key] != nil }.merging(t.cannot.filter { all.cannot[$0.key] != nil }) { let both = $0.intersection($1); return both.isEmpty ? $0.union($1) : both }
            all.gone.formIntersection(t.gone); all.new.formIntersection(t.new)
        }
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
            (level, title) = (.unreachable, "The weekly check cannot see YouTube Music")
            text = """
                The check tried 3 times, and YouTube Music did not open. This says nothing about Petunia, which may work well.

                ## What to do

                1. Open Petunia and play a song. If it plays, there is nothing to fix.
                2. Wait for the next check. When it sees YouTube Music again, this issue closes by itself.
                3. If this issue is still here after three weeks, YouTube probably no longer lets the servers of GitHub in.
                """
            return
        }
        guard !c.isEmpty else { (level, title, text) = (.fine, "Petunia works with YouTube Music", "Everything works, and nothing has changed."); return }
        let parts = { (s: Set<Part>) in Part.allCases.filter(s.contains) }
        let words = { (n: [String]) in n.count < 2 ? n.joined() : n.dropLast().joined(separator: ", ") + " and " + n.last! }
        let cannot = parts(Set(c.cannot.keys)), touched = parts(Set(c.gone.union(c.new).map(\.part))), still = cannot.filter { !touched.contains($0) }
        let lyrics = cannot == [.lyrics] && touched.isEmpty   // they come from somewhere else
        var s: [String] = []
        if cannot.isEmpty {
            level = .changed
            title = "Get ready: YouTube Music is changing, and Petunia still works"
            s.append("YouTube Music has started to change. Petunia still works, so there is time to prepare.")
            s.append("## What you will notice\n\nNothing, for now.")
        } else {
            level = .broken
            title = "Petunia needs a fix: " + words(cannot.map(\.rawValue))
            s.append(lyrics ? "Petunia gets no lyrics. They come from lrclib.net, so this has nothing to do with YouTube Music." : "YouTube Music has changed, and a part of Petunia no longer works.")
            s.append("## What you will notice\n\n" + cannot.map { p in "- **\(p.rawValue)**" + (c.cannot[p]!.isEmpty ? " \(p.broken)" : ": \(words(c.cannot[p]!.sorted().map { "no \($0)" })).") }.joined(separator: "\n"))
        }
        var what = touched.map { p in
            let gone = c.gone.count { $0.part == p }, new = c.new.count { $0.part == p }
            let left = gone == 0 ? "" : gone == 1 ? "something Petunia reads is gone" : "\(gone) things Petunia reads are gone"
            let came = new == 0 ? "" : new == 1 ? "something new has appeared" : "\(new) new things have appeared"
            return "- **\(p.rawValue)**: " + [left, came].filter { !$0.isEmpty }.joined(separator: ", and ") + "." + (gone > 0 && new > 0 ? " It is probably a new version of the same thing." : "")
        }
        for p in still where !lyrics {
            what.append("- **\(p.rawValue)**: " + (p == .lyrics ? "they come from lrclib.net, not from YouTube Music. It does not answer, or answers in another way."
                : p == .cover ? "their addresses are on the page, but the pictures do not come, or do not come in the right size." : "the page has the same names as before, but they no longer do the same thing."))
        }
        s.append(lyrics ? "## What changed\n\nlrclib.net does not answer, or answers in another way." : "## What changed on YouTube Music\n\n" + what.joined(separator: "\n"))
        s.append("## What to do\n\n" + (cannot.isEmpty
            ? "1. Look at the names below, and see what is different on the page.\n2. Teach Petunia to read both versions, so that nothing breaks when the old one goes away.\n3. Add the new names to `youtube.json`, so that the check knows them."
            : lyrics
            ? "1. Open [lrclib.net](https://lrclib.net) and search for a song. If the site is down, there is nothing to fix in Petunia.\n2. If it works, teach `LyricsService.swift` to read its new answers.\n3. Run the check again. When the lyrics come, this issue closes by itself."
            : "1. Look at the names below. They show what Petunia was looking for, and what is there now.\n2. Teach Petunia to read the new version.\n3. Run the check again. When everything works, this issue closes by itself."))
        let fine = parts(tried.subtracting(cannot))
        let missed = parts(Set(Part.allCases).subtracting(tried).subtracting(tried.isDisjoint(with: Part.player) ? Part.player : []))
        if !cannot.isEmpty, !fine.isEmpty {
            s.append("## What still works\n\n" + words(fine.map(\.rawValue)) + "." + (missed.isEmpty ? "" : " The check could not get to \(words(missed.map(\.rawValue)))."))
        }
        let row = { (n: Changes.Name, what: String) in "| \(n.part.rawValue) | `\(n.name)` | \(what) | \(place(n.name) ?? "Not yet") |" }
        let rank = { (n: Changes.Name) in (Part.allCases.firstIndex(of: n.part)!, n.name) }, order = { (a: Changes.Name, b: Changes.Name) in rank(a) < rank(b) }
        let rows = c.gone.sorted(by: order).map { row($0, "Gone") } + c.new.sorted(by: order).map { row($0, "New") } + still.map { row(.init(part: $0, name: $0.start), "Does not work. Begin here") }
        s.append("<details>\n<summary><strong>Technical names</strong></summary>\n\n| Part | Name | What happened | Where Petunia reads it |\n| --- | --- | --- | --- |\n" + rows.joined(separator: "\n") + "\n\n</details>")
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
    var fails = changed; fails.cannot = [.search: []]
    let fix = Report(fails, reached: true, tried: [.search, .album]) { _ in nil }
    #expect(fix.level == .broken && fix.title == "Petunia needs a fix: Search" && fix.text.contains("## What still works\n\nAlbums. The check could not get to Discover, Artists,"))
    #expect(Report(changed, reached: false, tried: []) { _ in nil }.level == .unreachable)
    // A part can also lose only its pictures, and what is missing is what was missing every time.
    var bare = Changes(); bare.cannot = [.album: ["pictures", "names"], .cover: []]
    var other = Changes(); other.cannot = [.album: ["pictures"]]
    let less = Report(bare, reached: true, tried: [.album, .cover]) { _ in "Bridge.swift, line 1" }
    #expect(less.text.contains("- **Albums**: no names and no pictures.\n- **Covers** do not load") && less.text.contains("| Covers | `ytimg` | Does not work. Begin here | Bridge.swift, line 1 |"))
    #expect(Changes.every([bare, other]).cannot == [.album: ["pictures"]])
    // The lyrics come from somewhere else, and the issue says so.
    var mute = Changes(); mute.cannot = [.lyrics: []]
    let lyrics = Report(mute, reached: true, tried: [.lyrics, .home]) { _ in nil }.text
    #expect(lyrics.hasPrefix("Petunia gets no lyrics.") && !lyrics.contains("YouTube Music has changed"))
    var ads = Changes(); ads.cannot = [.ads: ["way back to the song"]]
    #expect(Report(ads, reached: true, tried: [.ads, .song]) { _ in nil }.text.contains("- **Ads**: no way back to the song."))
    for part in Part.allCases { #expect(placeInPetunia(part.start) != nil, "\(part.rawValue) has no place to begin") }
}
