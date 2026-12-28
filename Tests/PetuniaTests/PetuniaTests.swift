import AppKit
import JavaScriptCore
import simd
import SwiftUI
import Testing
@testable import Petunia

@Test func lrcReadsTimesAndPauses() {
    let l = LyricParser.lrc("[ar:Someone]\n[00:05.00] First line\n[00:09.50]\n[00:20.25] Second line\n[00:25.00][00:40.00] It repeats", duration: 60)
    #expect(l.map(\.start) == [5, 20.25, 25, 40])
    #expect(l[0].end == 9.5)   // the empty line ends this one
    #expect(l[3].end < 60)   // a long ending does not keep the line lit
}

@Test func perWordTiming() {
    let l = LyricParser.words("""
    version: '1.0'
    metadata:
      title: Test
    lines:
    - text: One line, simple
      start_ms: 1000
      end_ms: 4000
      words:
      - text: 'One '
        start_ms: 1000
      - text: 'line, '
        start_ms: 2000
      - text: simple
        start_ms: 3000
    - text: No words
      start_ms: 5000
    """)
    #expect(l.count == 1)
    #expect(l[0].text == "One line, simple")
    #expect(l[0].progress(at: 2.5) == [1, 0.5, 0])
}

@Test func estimatedProgressGrowsInOrder() {
    let l = LyricLine(start: 10, end: 14, text: "one two three")
    #expect(l.progress(at: 9) == [0, 0, 0])
    #expect(l.progress(at: 14) == [1, 1, 1])
    let p = l.progress(at: 11.5)
    #expect(p[0] >= p[1] && p[1] >= p[2])
}

@Test(arguments: [("Long House - Blue Hour (Official Video)", "Blue Hour"), ("Perigee [4K Remaster]", "Perigee"), ("Title (Live)", "Title (Live)")])
func cleanTitle(_ raw: String, _ clean: String) { #expect(LyricsService.clean(raw, artist: "Long House") == clean) }

@Test(arguments: [("https://music.youtube.com/", true), ("https://accounts.google.com/v3", true), ("https://consent.google.ro/x", true),
                  ("https://google.com.example.net/", false), ("https://notyoutube.com/", false), ("https://example.org/", false), ("http://music.youtube.com/", false)])
func onlyYouTubeAndGoogleStay(_ url: String, _ stays: Bool) { #expect(Navigation.stays(URL(string: url)!) == stays) }

@Test func theCatalogAcceptsMissingFields() throws {
    let json = """
    {"header": null, "chips": [], "next": [], "sections": [{"id": 0, "title": "Songs", "style": "tracks", "items": [
      {"id": 0, "title": "Blue Hour", "play": "{}", "video": "abc", "length": "4:07"},
      {"id": 1, "title": "Genre", "open": "{}", "color": 4294198070}]}]}
    """
    let p = try JSONDecoder().decode(CatalogPage.self, from: Data(json.utf8))
    #expect(p.header == nil)
    #expect(p.sections[0].items[0].subtitle.isEmpty && p.sections[0].items[0].video == "abc")
    #expect(p.sections[0].items[0].tint == nil && p.sections[0].items[1].tint != nil)
}

/// One mistake in it would stop everything the page does for Petunia.
@Test(arguments: [Bridge.script, Bridge.release]) func theScriptsOfThePageHaveNoMistakes(_ script: String) {
    let c = JSContext()!
    c.setObject(script, forKeyedSubscript: "script" as NSString)
    c.evaluateScript("new Function(script)")
    #expect(c.exception == nil, "\(c.exception?.toString() ?? "")")
}
@MainActor @Test func videoOnlyAppearsWithAClip() {
    let p = player()
    #expect(!p.modes.contains(.video))
    p.mode = .video
    var s = PageState(title: "A", artist: "B", duration: 100)
    s.hasVideo = true; p.receive(s)
    #expect(p.modes.contains(.video))
    s.hasVideo = false; p.receive(s)
    #expect(p.mode == .lyrics && !p.modes.contains(.video))
}

@MainActor @Test func anAdShowsTheSongThatFollows() {
    let p = player()
    p.mode = .search
    p.receive(PageState(title: "Detergent ad", artist: "Company", ad: true, next: .init(title: "Perigee", artist: "Lens", art: "")))
    #expect(p.isAd && p.title == "Perigee" && p.mode == .search)
}

@Test func anAdStaysAboveTheControls() {
    for size in [CGSize(width: 1210, height: 788), CGSize(width: 1900, height: 1100)] {
        for mode in Mode.allCases {
            let r = AdCard.frame(mode, in: size)
            #expect(r.minX >= 0 && r.maxX <= size.width && r.minY >= 60 && r.maxY <= size.height - 110, "\(mode) \(size) \(r)")
            #expect(r.width >= 200 && r.height - AdCard.strip >= 200)   // the smallest size YouTube allows
        }
    }
}

@MainActor @Test func thePageOnlyShowsForClipsAndAds() {
    let p = player()
    for m in Mode.allCases { p.mode = m; #expect(!p.showsPage, "\(m)") }
    p.receive(PageState(title: "A", artist: "B", duration: 100, hasVideo: true))
    for m in Mode.allCases { p.mode = m; #expect(p.showsPage == (m == .video), "\(m)") }
}

@Test func aSessionIsRecognizedByItsCookies() {
    #expect(!LoginSession.isSession([]))
    #expect(!LoginSession.isSession(["PREF", "SOCS", "VISITOR_INFO1_LIVE"]))
    #expect(!LoginSession.isSession(["SAPISID"]))   // signing in did not finish
    #expect(LoginSession.isSession(["LOGIN_INFO", "__Secure-3PAPISID"]))
    #expect(LoginSession.isHandoff(URL(string: "https://www.youtube.com/oops")!))
    #expect(!LoginSession.isHandoff(URL(string: "https://accounts.google.com/v3/signin")!))
    #expect(LoginSession.address.absoluteString.contains("music.youtube.com") && LoginSession.address.host() == "accounts.google.com")
}

@Test func coversAreRequestedAtTheRightSize() {
    let album = "https://yt3.googleusercontent.com/abc=w120-h120-l90-rj"
    #expect(ImageLoader.candidates(album, .large) == ["https://yt3.googleusercontent.com/abc=w1200-h1200-l90-rj", album])
    #expect(ImageLoader.candidates(album, .row).first == "https://yt3.googleusercontent.com/abc=w160-h160-l90-rj")
    #expect(ImageLoader.candidates("https://yt3.ggpht.com/abc=s88-c-k", .card).first == "https://yt3.ggpht.com/abc=s640-c-k")
    #expect(ImageLoader.candidates("https://yt3.googleusercontent.com/ytc/a=w544-c-h544-k-no", .large).first == "https://yt3.googleusercontent.com/ytc/a=w1200-c-h1200-k-no")
    let clip = "https://i.ytimg.com/vi/WNcsUNKlAKw/sddefault.jpg?sqp=-oay"
    #expect(ImageLoader.candidates(clip, .large) == ["https://i.ytimg.com/vi/WNcsUNKlAKw/maxresdefault.jpg", "https://i.ytimg.com/vi/WNcsUNKlAKw/hq720.jpg", clip])
    #expect(ImageLoader.candidates(clip, .row) == [clip])
    #expect(ImageLoader.candidates("https://example.com/a.jpg", .large) == ["https://example.com/a.jpg"])
}

@Test func aNewTargetKeepsPositionAndSpeed() {
    let a = DeckMotion.still(at: 3).heading(to: 4, at: 10), b = a.heading(to: 5, at: 10.12)
    #expect(abs(b.position(at: 10.12) - a.position(at: 10.12)) < 1e-6)
    #expect(abs(b.velocity(at: 10.12) - a.velocity(at: 10.12)) < 1e-6)
    #expect(b.isSettled(at: 13) && abs(b.position(at: 13) - 5) < 0.001)
}

@Test(arguments: [(0.0, 5.0), (1.5, 6), (4.5, 7), (8, 8), (-7, 3)])
func aThrowStopsWhereItsSpeedCarriesIt(_ speed: Double, _ cover: Double) {
    #expect(DeckMotion.thrown(from: 5.3, velocity: speed, at: 0, count: 29).target == cover)
}

@Test func aThrowStopsAtTheEnds() {
    #expect(DeckMotion.thrown(from: 5, velocity: 100, at: 0, count: 29).target == 11)
    #expect(DeckMotion.thrown(from: 27, velocity: 10, at: 0, count: 29).target == 28)
    #expect(DeckMotion.thrown(from: -0.4, velocity: 0, at: 0, count: 29).target == 0)
}

@Test(arguments: [4.5, 8, 13, 30, -7])
func aThrowSlowsSmoothly(_ speed: Double) {
    let m = DeckMotion.thrown(from: 5.3, velocity: speed, at: 0, count: 29), way: Double = speed < 0 ? -1 : 1
    var slowest = abs(speed), position = 5.3
    for i in 1...150 {
        let t = Double(i) / 100, p = m.position(at: t), v = m.velocity(at: t) * way
        #expect(v <= slowest + 1e-6 && (p - position) * way >= -1e-6 && (m.target - p) * way >= -1e-6)
        (slowest, position) = (v, p)
    }
    #expect(m.isSettled(at: 3))
}

@Test(arguments: [-3.0, -1, -0.2, 28.2, 29, 31])
func theDeckGivesAtItsEnds(_ p: Double) {
    let b = DeckLayout.rubberBanded(p, count: 29), given = p < 0 ? -b : b - 28
    #expect(given > 0 && given < 0.6 && given < (p < 0 ? -p : p - 28))
    #expect(abs(DeckLayout.unbanded(b, count: 29) - p) < 1e-6)
    #expect(DeckLayout.rubberBanded(12.37, count: 29) == 12.37)
}

@Test func theCoverInFrontIsTheNearest() {
    let layout = DeckLayout(side: 320)
    func slice(_ p: DeckLayout.Placement) -> [(x: Double, z: Double)] {
        let r = p.angle * .pi / 180
        return stride(from: -0.5, through: 0.5, by: 0.01).map { f in
            let along = f * layout.side * p.scale, z = -along * sin(r)
            return ((p.x + along * cos(r)) / (1 - z / layout.depth), z)
        }
    }
    func depth(_ s: [(x: Double, z: Double)], _ x: Double) -> Double? {
        for (a, b) in zip(s, s.dropFirst()) where a.x != b.x && min(a.x, b.x) <= x && x <= max(a.x, b.x) { return a.z + (x - a.x) / (b.x - a.x) * (b.z - a.z) }
        return nil
    }
    var wrong = 0
    for h in stride(from: 500, through: 600, by: 4) {
        let at = Double(h) / 100
        let places = (1...10).filter { abs(Double($0) - at) < DeckLayout.reach }.map { layout.placement(at: Double($0) - at) }
        for i in places.indices { for j in places.indices where j > i {
            let (front, back) = places[i].order > places[j].order ? (places[i], places[j]) : (places[j], places[i])
            let behind = slice(back)
            wrong += slice(front).filter { p in depth(behind, p.x).map { p.z < $0 - 0.5 } ?? false }.count
        } }
    }
    #expect(wrong == 0)
}

@MainActor @Test func songScreensOnlyAppearWithASong() {
    let p = player()
    #expect(p.modes == [.discover, .search, .library])
    p.receive(PageState(title: "A", artist: "B", duration: 100, paused: true))
    #expect(p.modes == [.discover, .search, .library, .lyrics])
    p.receive(PageState(title: "A", artist: "B", duration: 100, hasVideo: true))
    #expect(p.modes == [.discover, .search, .library, .lyrics, .video])
}

/// A player without a page, with settings of its own.
@MainActor private func player() -> Player {
    Player(engine: nil, preferences: Preferences(store: UserDefaults(suiteName: UUID().uuidString)!))
}

@MainActor @Test func turnedOffScreensDisappear() {
    let p = player()
    p.receive(PageState(title: "A", artist: "B", duration: 100))
    p.mode = .lyrics
    p.preferences.lyrics = false
    p.applyPreferences()
    #expect(p.mode == .lyrics && p.modes == [.discover, .search, .library, .lyrics])
    #expect(p.name(of: .lyrics) == "Now Playing" && p.lyricsState == .idle)

    p.receive(PageState(title: "C", artist: "D", duration: 100, hasVideo: true))
    #expect(p.modes.contains(.video))
    p.mode = .video
    p.preferences.video = false
    p.applyPreferences()
    #expect(p.mode == .lyrics && !p.modes.contains(.video))
}

@Test func theSongsScreenNeverOverlapsItself() {
    for size in [CGSize(width: 1210, height: 788), CGSize(width: 1900, height: 1100)] {
        for queue in [true, false] {
            let alone = SongLayout(size, hasCompany: false, queue: queue), room = queue ? size.width - SongLayout.queue : size.width, dock = Dock.span(size.width, queue: queue)
            #expect(alone.card.minX >= 0 && alone.card.maxX <= room && alone.cover <= alone.card.width)
            let clip = ClipFrame(size, aspect: 16 / 9, full: false, queue: queue).shown
            #expect(abs(alone.card.midX - dock.middle) < 0.5 && abs(clip.midX - dock.middle) < 0.5)
            #expect(dock.start >= Dock.side && dock.end <= room - (queue ? 16 : Dock.side) && dock.end - dock.start <= Dock.most)
            #expect(alone.cover + 140 <= alone.card.height, "\(size) \(alone.cover)")
            let company = SongLayout(size, hasCompany: true, queue: queue)
            #expect(company.card.maxX < company.beside.minX && company.beside.width >= 300)
        }
    }
}

private extension CatalogPage { var count: Int { sections.reduce(0) { $0 + $1.items.count } } }
private func page(_ count: Int, chips: [CatalogPage.Chip] = []) -> CatalogPage {
    CatalogPage(chips: chips, sections: [CatalogSection(id: 0, title: "", style: .tracks, items: (0..<count).map { CatalogItem(id: $0, title: "\($0)") })])
}

private func shelves(_ count: Int, _ name: String) -> [CatalogSection] {
    (0..<count).map { n in var i = CatalogItem(id: 0, title: "\(name) song", art: "\(name) \(n)"); (i.play, i.artist, i.wide) = ("{}", "B", true); return CatalogSection(id: n, title: "\(name) \(n)", style: .cards, items: [i]) }
}
@Test func theLastVisitIsKeptUntilYouSignOut() async throws {
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/Discover.json")
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    #expect(LastVisit.load(from: file) == nil)
    let last = LastVisit(shelves: shelves(2, "old"), signedIn: true, avatar: "me")
    await last.save(to: file)
    #expect(LastVisit.load(from: file) == last)
    LastVisit.clear(file)
    #expect(LastVisit.load(from: file) == nil)
}
@MainActor @Test func newShelvesTakeThePlaceOfTheOldOnes() {
    let p = player()
    #expect(!p.answered)
    p.open(with: LastVisit(shelves: shelves(4, "old"), signedIn: true, avatar: ""))
    #expect(p.shelves.count == 4 && p.signedIn == true && !p.answered)
    p.receive(shelves: shelves(2, "new"), more: true)
    #expect(p.answered && p.shelves[0].title == "old 0")   // they wait for their covers
    p.renew()
    #expect(p.shelves.map(\.title) == ["new 0", "new 1", "old 2", "old 3"] && p.fresh == nil && p.answered)
    p.receive(shelves: shelves(3, "new"), more: false)
    #expect(p.shelves[2].title == "old 2")   // you may be looking at it
    p.renew()
    #expect(p.shelves.map(\.title) == ["new 0", "new 1", "new 2"])
    p.receive(shelves: shelves(4, "later"), more: false)   // after a reload
    #expect(p.shelves[0].title == "later 0")
}

@MainActor @Test func oldResultsStayUntilNewOnesCome() throws {
    let p = player()
    func search(_ q: String) throws -> CatalogEntry { p.query = q; p.runSearch(); return try #require(p.searching) }
    let one = try search("one")
    #expect(p.results == nil)
    p.receive(page: page(3), for: one.call)
    #expect(p.results === one && p.searching == nil)
    let two = try search("two"), three = try search("three")
    p.receive(page: page(1), for: two.call)   // nobody waits for this one any more
    #expect(p.results === one)
    p.receive(page: nil, for: three.call)   // YouTube did not answer, so the page says it
    #expect(p.results === three && three.page == nil && !three.loading)
    p.query = ""; p.runSearch()
    #expect(p.results == nil && p.searching == nil)
}

@MainActor @Test func everyLibraryTabCanBeLeft() {
    let p = player()
    p.mode = .library
    p.loadLibrary()
    for tab in LibraryTab.allCases {
        p.show(tab)
        // On YouTube, a picked filter hides the others.
        p.receive(page: page(3, chips: [.init(id: 0, title: tab.title, selected: true, open: "x")]), for: p.libraryPages[tab]!.call)
        #expect(p.libraryTab == tab && p.libraryPages[tab]?.page?.count == 3)
    }
    p.show(.all)
    #expect(p.libraryTab == .all && p.libraryPages[.all]?.page != nil)
}

@Test func aFilteredPageAlwaysOffersAll() {
    let filtered = page(1, chips: [.init(id: 0, title: "Artists", selected: true, open: "x")]).filters
    #expect(filtered.map(\.title) == ["All", "Artists"] && filtered.map(\.selected) == [false, true])
    #expect(page(1, chips: [.init(id: 0, title: "Artists", selected: false, open: "x")]).filters.first?.selected == true)
    #expect(page(1).filters.isEmpty)
}

@MainActor @Test func aReopenedListDoesNotShrinkOnScreen() {
    let p = player()
    p.mode = .library
    p.loadLibrary()
    let list = p.libraryPages[.all]!
    var first = page(75); first.next = ["rest", "suggestions"]
    p.receive(page: first, for: list.call)
    p.loadMore(list); p.loadMore(list)   // the end of the list is seen twice
    p.receive(more: page(50), toLast: true, for: list.call)
    #expect(list.page?.sections.map(\.items.count) == [125] && list.page?.sections[0].items.last?.id == 124)
    p.loadMore(list); p.receive(more: page(4), toLast: false, for: list.call)
    #expect(list.page?.sections.map(\.id) == [0, 1] && list.page?.next.isEmpty == true && !list.loading)
    p.loadLibrary(); p.receive(page: first, for: list.call)   // opened again, with the same start
    #expect(list.page?.count == 129)
    let late = list.call
    p.loadLibrary(); p.receive(page: page(3), for: late)   // the answer to an older request
    #expect(list.page?.count == 129 && list.loading)
    p.receive(page: page(74), for: list.call)
    #expect(list.page?.count == 74)
}

@MainActor @Test func theRestOfAListComesOnce() {
    let p = player()
    p.mode = .library
    p.loadLibrary()
    let list = p.libraryPages[.all]!, opened = list.call
    var first = page(75), rest = page(50); (first.next, rest.next) = (["rest"], ["end"])
    p.receive(page: first, for: opened)
    p.loadMore(list)
    let slow = list.call
    #expect(slow != opened)   // the 15 seconds of the page do not end this request
    list.loading = false; p.loadMore(list)   // there was no answer in time, so it asks again
    p.receive(more: rest, toLast: true, for: slow); p.receive(more: rest, toLast: true, for: list.call)
    #expect(list.page?.count == 125 && list.page?.next == ["end"] && !list.loading)
    p.loadMore(list); p.receive(more: nil, toLast: false, for: list.call)
    #expect(list.loading && list.page?.count == 125)   // without a connection it waits before it asks again
}

@MainActor @Test func searchShowsEverySongOnce() {
    func songs(_ ids: String, next: String) -> CatalogPage {
        CatalogPage(sections: [CatalogSection(id: 0, title: "", style: .tracks, items: ids.enumerated().map { var i = CatalogItem(id: $0, title: "Song"); i.video = String($1); return i })], next: [next])
    }
    for (address, shown, last) in [(Endpoint.search("a"), "abcd", []), (Endpoint.browse("VLa"), "abcbddab", ["4"])] {   // a playlist can have a song twice
        let p = player()
        var link = CatalogItem(id: 0, title: "List"); link.open = address
        p.mode = .search; p.open(link)
        let list = p.top!
        p.receive(page: songs("abc", next: "2"), for: list.call)
        p.loadMore(list); p.receive(more: songs("bdd", next: "3"), toLast: true, for: list.call)
        #expect(list.page?.next == ["3"])
        p.loadMore(list); p.receive(more: songs("ab", next: "4"), toLast: true, for: list.call)
        #expect(list.page?.sections[0].items.map(\.video).joined() == shown && list.page?.next == last)
        #expect(Set(list.page!.sections[0].items.map(\.id)).count == shown.count)
    }
    var album = CatalogItem(id: 0, title: "Album"); album.open = #"{"clickTrackingParams":"new","browseEndpoint":{"browseId":"MPREb_1","params":"x"}}"#
    #expect(album.key == "MPREb_1")
}

@MainActor @Test func aClickOnTheRowThatPlaysTakesAPause() {
    let p = player()
    func song(_ id: String) -> CatalogItem { var i = CatalogItem(id: 0, title: "Song \(id)"); (i.video, i.play, i.artist) = (id, "{}", "A"); return i }
    p.press(song("a")); p.press(song("a"))   // a double click only starts it
    #expect(p.picked == "a")
    p.receive(PageState(title: "Song a", artist: "A", time: 5, duration: 100, paused: false, video: "a"))
    #expect(p.isPlaying && p.picked.isEmpty)
    p.press(song("a"))
    #expect(!p.isPlaying && p.picked.isEmpty && p.elapsed >= 5)
    p.press(song("a"))
    #expect(p.isPlaying)
    p.press(song("b"))
    #expect(p.picked == "b" && p.plays(song("b")) && !p.plays(song("a")))
    p.receive(PageState(title: "Song c", artist: "A", time: 5, duration: 100, paused: false, video: "clip of c", origin: ["c", "LM"]))   // with Premium
    #expect(p.plays(song("c")) && !p.plays(song("b")))
    p.press(song("c"))
    #expect(!p.isPlaying && p.picked.isEmpty)
}

/// A page that you can leave and come back to.
@MainActor @Observable private final class Door { var open = true }
private struct Room: View {
    let door: Door, list: CatalogEntry
    var body: some View { ZStack { if door.open { PageBody(entry: list, top: 20) } }.frame(width: 500, height: 200) }
}
@MainActor @Test func aListGoesOnFromWhereYouWere() async throws {
    let p = player(), door = Door()
    p.mode = .library
    p.loadLibrary()
    let list = p.libraryPages[.all]!
    p.receive(page: page(300), for: list.call)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: Room(door: door, list: list).environment(p))
    defer { window.close() }
    func scroll() -> NSScrollView? {
        func all(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(all) }
        return all(window.contentView!).first { ($0.documentView?.frame.height ?? 0) > 5000 }
    }
    func until(_ done: () -> Bool) async -> Bool {
        for _ in 0..<250 { window.contentView?.layoutSubtreeIfNeeded(); if done() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
        return false
    }
    func settle() async { for _ in 0..<20 { window.contentView?.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(20)) } }
    for _ in 0..<8 where list.places.values.first != 3000 {   // a slow Mac may need more than one try
        door.open = true
        try #require(await until { scroll() != nil })
        await settle()
        if let s = scroll() { s.contentView.scroll(to: NSPoint(x: 0, y: 3000)); s.reflectScrolledClipView(s.contentView) }
        await settle()
        door.open = false   // to another page
        try #require(await until { scroll() == nil })
    }
    #expect(list.places.values.first == 3000)
    door.open = true
    #expect(await until { abs((scroll()?.contentView.bounds.origin.y ?? 0) - 3000) < 2 })
}

@MainActor @Test func anotherOrderKeepsThePageAroundIt() {
    let p = player()
    p.mode = .library
    p.loadLibrary()
    let list = p.libraryPages[.all]!
    var all = page(5, chips: [.init(id: 0, title: "Albums", selected: false, open: "x")])
    all.sort = .init(title: "Recently played", options: [.init(title: "Recently played", open: "a"), .init(title: "A to Z", open: "b")])
    p.receive(page: all, for: list.call)
    p.sort(list, by: "A to Z"); p.receive(page: page(4), for: list.call)
    #expect(list.page?.count == 4 && list.page?.sort?.title == "A to Z" && list.page?.sort?.options.count == 2 && list.page?.chips.count == 1)
}

@Test func genreCoversAreReplacedAndNeverPileUp() throws {
    let store = CoverStore(folder: .temporaryDirectory.appending(path: UUID().uuidString))
    defer { store.clear() }
    #expect(store.needsUpdate("R&B / Soul"))
    store.save([Data("a".utf8), Data("b".utf8)], for: "R&B / Soul")
    store.save([Data("c".utf8), Data("d".utf8)], for: "R&B / Soul")
    #expect(store.pictures("R&B / Soul") == [Data("c".utf8), Data("d".utf8)])
    #expect(!store.needsUpdate("R&B / Soul") && store.needsUpdate("R&B / Soul", now: .now + CoverStore.week + 60))
    for i in 0..<CoverStore.limit { store.save([Data("x".utf8), Data("y".utf8)], for: "Genre \(i)") }
    #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path).count == CoverStore.limit)
}

@MainActor @Test func thePlayersButtonsLeadThereAndBack() {
    let p = player()
    p.receive(PageState(title: "A", artist: "B", duration: 100, hasVideo: true))
    p.mode = .library
    p.look(.lyrics); #expect(p.mode == .lyrics)
    p.look(.video); #expect(p.mode == .video)
    p.look(.video); #expect(p.mode == .lyrics)
    p.look(.lyrics); #expect(p.mode == .library)
}

@MainActor @Test func loweringTheSongLeadsBackToThePageLeftOpen() {
    let p = player()
    p.receive(PageState(title: "A", artist: "B", duration: 100))
    p.mode = .library
    var album = CatalogItem(id: 0, title: "Album"); album.open = "x"
    p.open(album)
    p.look(.lyrics)
    #expect(p.place == .library && p.stacks[.library]?.last?.title == "Album")
    p.lower()
    #expect(p.mode == .library && p.top?.title == "Album")
}

@MainActor @Test func theLyricsButtonIsASwitch() {
    let p = player()
    p.receive(PageState(title: "A", artist: "B", duration: 100, paused: false, hasVideo: true))
    #expect(!p.lyricsShown && !p.showQueue)
    p.mode = .library
    p.toggleLyrics(); #expect(p.mode == .lyrics && p.lyricsShown)
    p.toggleLyrics(); #expect(p.mode == .lyrics && !p.lyricsShown)
    p.mode = .video
    p.toggleLyrics(); #expect(p.mode == .video && p.lyricsShown)
    p.mode = .lyrics; #expect(p.lyricsShown)
    p.lower(); p.mode = .lyrics; #expect(!p.lyricsShown)
}

@Test(arguments: [CGSize(width: 1210, height: 788), CGSize(width: 2560, height: 1400)], [4.0 / 3, 16.0 / 9, 2.39, 9.0 / 16])
func theClipKeepsItsShapeAndStaysClearOfTheControls(size: CGSize, aspect: Double) {
    let framed = ClipFrame(size, aspect: aspect, full: false, queue: false), full = ClipFrame(size, aspect: aspect, full: true, queue: false), narrow = ClipFrame(size, aspect: aspect, full: false, queue: true)
    for r in [framed.shown, full.shown, narrow.shown] { #expect(abs(r.width / r.height - aspect) < 0.001 && CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(r)) }
    for r in [framed.shown, narrow.shown] { #expect(r.minY >= 52 && r.maxY <= size.height - 130) }
    #expect(narrow.shown.maxX <= size.width - SongLayout.queue)
    let alone = ClipFrame(size, aspect: aspect, full: false, queue: false, alone: true).shown
    #expect(alone.size == framed.shown.size && abs(alone.midX - size.width / 2) < 0.5 && abs(alone.midY - size.height / 2) < 0.5)
    #expect(framed.shown.width < full.shown.width && full.page == framed.page)
}

@MainActor @Test func onlySongsOfAnAccountGoInPlaylists() {
    let p = player()
    var song = CatalogItem(id: 0, title: "A"); song.video = "abc"
    #expect(!p.canSave(song))
}

@MainActor @Test func overAClipOnlySyncedLyricsHaveAButton() {
    let p = player()
    p.receive(PageState(title: "A", artist: "B", duration: 100, paused: false, hasVideo: true))
    p.found(true); p.mode = .lyrics; p.toggleLyrics()
    #expect(p.offersLyrics && p.showsLyrics)
    p.mode = .video; #expect(!p.offersLyrics)
    p.mode = .lyrics; #expect(p.offersLyrics && p.showsLyrics)   // on the screen of the song nothing has changed
    p.mode = .video; p.found(true, synced: true); #expect(p.offersLyrics)
    p.found(false); #expect(!p.offersLyrics)
}
@MainActor @Test func theSongsScreenStaysStillAfterAnAdUntilTheLyricsAreKnown() {
    let p = player()
    p.mode = .lyrics
    p.receive(PageState(title: "Ad", duration: 20, paused: false, ad: true, next: .init(title: "A", artist: "B", art: "")))
    p.receive(PageState(title: "A", artist: "B", duration: 100, paused: false))
    #expect(!p.isAd && p.settling)
    p.preferences.lyrics = false; p.applyPreferences()
    #expect(!p.settling)
}

@MainActor @Test func onlyASongHasALinkToShare() {
    let p = player()
    #expect(p.link == nil)
    p.receive(PageState(title: "A", artist: "B", duration: 100, paused: false, video: "abc-_1"))
    #expect(p.link?.absoluteString == "https://music.youtube.com/watch?v=abc-_1")
    p.receive(PageState(title: "Ad", duration: 20, paused: false, ad: true, video: "abc-_1"))
    #expect(p.link == nil)
}

@Test func everyItemOfAJoinedListHasItsOwnNumber() {
    func page(_ ids: [Int]) -> CatalogPage {
        var p = CatalogPage()
        p.sections = [CatalogSection(id: 0, title: "Playlists", style: .grid, items: ids.map { CatalogItem(id: $0, title: "\($0)") })]
        return p
    }
    var list = page([1, 2, 3])   // the first card, New playlist, was left out
    list.add(page([0, 1]), toLast: true)
    #expect(list.sections[0].items.map(\.id) == [1, 2, 3, 4, 5])
}

@MainActor @Test func aDeletedPlaylistLeavesEveryList() {
    func list() -> CatalogPage {
        var mine = CatalogItem(id: 0, title: "Mine"), other = CatalogItem(id: 1, title: "Other"), p = CatalogPage()
        mine.own = "PL1"; mine.open = "x"; other.open = "y"
        p.sections = [CatalogSection(id: 0, title: "Playlists", style: .grid, items: [mine, other])]
        return p
    }
    let p = player()
    p.show(.playlists); p.loadLibrary()
    let e = p.libraryPages[.playlists]!
    p.receive(page: list(), for: e.call)
    p.open(e.page!.sections[0].items[0])
    #expect(p.top?.header?.own == "PL1")
    p.forget(playlist: "PL1")
    #expect(p.top == nil && e.page?.sections[0].items.map(\.title) == ["Other"])
    p.reload(e); p.receive(page: list(), for: e.call)   // YouTube still shows it
    #expect(e.page?.sections[0].items.map(\.title) == ["Other"])
}

@MainActor @Test func theLightInUpNextFollowsTheSongNotTheList() {
    func song(_ n: Int, _ video: String, selected: Bool = false) -> CatalogItem { var i = CatalogItem(id: n, title: video); (i.video, i.selected) = (video, selected); return i }
    let p = player()
    p.receive(PageState(title: "A", duration: 100, paused: false, video: "a"))
    p.receive(queue: [song(0, "a", selected: true), song(1, "b"), song(2, "a")])
    #expect(p.queue.map(\.id) == ["a 1", "b 1", "a 2"] && p.inQueue == "a 1")
    p.playQueue(p.queue[1].item)
    #expect(p.inQueue == "b 1")
    p.receive(PageState(title: "B", duration: 100, paused: false, video: "b"))
    #expect(p.picked.isEmpty && p.inQueue == "b 1")   // the list still shows the old song
}

/// A sheet of ten by ten frames with a white square in each. `at` says where it is.
private func sheet(_ at: (Int) -> Int) -> Data {
    let c = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(gray: 0.2, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 480, height: 270)); c.setFillColor(.white)
    for i in 0..<100 { c.fill(CGRect(x: i % 10 * 48 + at(i), y: 270 - (i / 10 + 1) * 27 + 8, width: 10, height: 10)) }
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.6])!
}
@Test func aStillPictureIsNoClip() {
    #expect(!Player.moves(sheet { _ in 12 }))
    #expect(!Player.moves(sheet { $0 == 0 || $0 == 99 ? 30 : 12 }))   // it only fades in and out
    #expect(Player.moves(sheet { $0 % 3 * 12 }))
}

@Test func theLightFollowsTheClip() {
    typealias Light = ClipColors.Light
    func picture(_ color: (Int, Int) -> Light) -> [UInt8] {
        (0..<ClipColors.down).flatMap { y in (0..<ClipColors.across).flatMap { x -> [UInt8] in let c = color(x, y); return [UInt8(c.x * 255), UInt8(c.y * 255), UInt8(c.z * 255), 255] } }
    }
    func lamp(_ c: ClipColors, _ x: Float, _ y: Float) -> Light { c.now[ClipColors.lamps.indices.min { simd_distance(ClipColors.lamps[$0], [x, y]) < simd_distance(ClipColors.lamps[$1], [x, y]) }!] }
    var c = ClipColors { _ in .zero }
    let halves = picture { x, _ in x < 16 ? [0.8, 0.1, 0.1] : [0.1, 0.1, 0.8] }
    c.look(halves)
    var steps = 0
    while c.flow(1 / 60), steps < 600 { steps += 1 }
    #expect(steps < 150)
    let left = lamp(c, 0, 0.5), right = lamp(c, 1, 0.5)
    #expect(left.x > left.z * 3 && right.z > right.x * 3)
    c.look(picture { _, _ in [1, 1, 1] }); _ = c.flow(10)
    #expect(c.now.allSatisfy { ClipColors.luminance($0) < 0.45 })
    // A film with black bars. After a while, the light comes from the picture between them.
    var film = ClipColors { _ in .zero }
    for _ in 0..<30 { film.look(picture { _, y in y < 2 || y > 15 ? .zero : [0.2, 0.7, 0.2] }) }
    _ = film.flow(10); _ = film.flow(10)
    #expect(lamp(film, 0.5, 0).y > 0.2)
}

@MainActor @Test func theNextSongIsNamedBeforeItStarts() {
    let p = player()
    var s = PageState(title: "One", artist: "A", time: 40, duration: 200, paused: false)
    p.receive(s)
    p.expect(.init(title: "Two", artist: "B", art: ""))
    #expect(p.title == "Two" && p.elapsed == 0 && p.isPlaying)
    s.time = 41; p.receive(s)   // the page still sends the old time
    #expect(p.title == "Two" && p.elapsed == 0)
    p.receive(PageState(title: "Two", artist: "B", time: 0.1, duration: 180, paused: false))
    #expect(p.title == "Two" && p.duration == 180)
    p.receive(PageState(title: "One", artist: "A", time: 5, duration: 200, paused: false))   // from now on the page is right again
    #expect(p.title == "One")
}

@Test func whatIsPlayingStandsOutOnAnyCover() {
    func lit(_ r: Double, _ g: Double, _ b: Double) -> RGB {
        let c = Palette(main: RGB(r, g, b), second: RGB(r, g, b), accent: RGB(r, g, b)).lit.resolve(in: .init())
        return RGB(Double(c.red), Double(c.green), Double(c.blue))
    }
    #expect(lit(0.3, 0.3, 0.3).luminance > 0.95 && lit(0.62, 0.6, 0.59).luminance > 0.95 && lit(0, 0, 0).luminance > 0.95)
    let red = lit(0.3, 0.05, 0.08)
    #expect(red.luminance > 0.7 && red.saturation > 0.3 && red.peak > 0.99)
}

@MainActor @Test func theBarStartsAnewWithEverySongButNotWhenItIsMoved() {
    let p = player()
    func at(_ time: Double, _ title: String = "One") { p.receive(PageState(title: title, artist: "A", time: time, duration: 200, paused: true)) }
    at(80); let first = p.lap
    at(82); p.seek(0); at(0.2); #expect(p.lap == first)
    at(90); at(0.1); #expect(p.lap == first + 1)
    at(0.3, "Two"); #expect(p.lap == first + 2)
}

@MainActor @Test func theBarStartsAnewWithTheSecondAdToo() {
    let p = player()
    func ad(_ time: Double) { p.receive(PageState(title: "Detergent", artist: "Company", time: time, duration: 15, ad: true, next: .init(title: "One", artist: "A", art: ""))) }
    ad(2); ad(14.8); let first = p.lap
    ad(0); #expect(p.lap == first + 1)
    ad(1); #expect(p.lap == first + 1)
}

@Test func aSmallCorrectionDoesNotBringTheLastLineBack() {
    let lines = (0..<5).map { LyricLine(start: 10 + Double($0) * 5, end: 14 + Double($0) * 5, text: "la la") }
    func line(_ time: Double, now: Int?) -> Int? { Player.line(at: time, in: lines, now: now) }
    #expect(line(3, now: nil) == nil && line(10, now: nil) == 0 && line(15.1, now: 0) == 1 && line(99, now: 1) == 4)
    #expect(line(14.8, now: 1) == 1 && line(9.8, now: 0) == 0)
    #expect(line(14.2, now: 1) == 0 && line(3, now: 0) == nil && line(12, now: 4) == 0)   // a jump
}

@MainActor @Test func theBarKeepsItsLengthWhileAClipLoadsAgain() {
    let p = player()
    var s = PageState(title: "One", artist: "A", time: 90, duration: 240, paused: false)
    p.receive(s); let lap = p.lap
    (s.time, s.duration, s.rate) = (90, 0, 0); p.receive(s)
    #expect(p.duration == 240 && p.position == 90 && p.lap == lap)
    (s.title, s.time) = ("Two", 0); p.receive(s)
    #expect(p.duration == 0 && p.lap == lap + 1)   // nobody knows the length of this one yet
}

@MainActor @Test func upNextWaitsForTheWholeList() async {
    func row(_ i: Int, _ video: String) -> CatalogItem { var s = CatalogItem(id: i, title: video); (s.video, s.selected) = (video, i == 0); return s }
    let p = player()
    p.receive(queue: [row(0, "old"), row(1, "older")])
    p.start("endpoint")
    #expect(p.queueWaits)
    p.receive(queue: [row(0, "old"), row(1, "older")])
    var s = PageState(title: "New", artist: "A", duration: 100, paused: false); s.video = "new"
    p.receive(s)
    p.receive(queue: [row(0, "new")])   // the new song comes first, alone
    #expect(p.queueWaits && p.queue.map(\.item.video) == ["old", "older"])
    p.receive(queue: [row(0, "new"), row(1, "b"), row(2, "c")])
    for _ in 0..<100 where p.queueWaits { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(!p.queueWaits && p.queue.map(\.item.video) == ["new", "b", "c"])
}

@MainActor @Test func songPlayedWithoutItsClipStillHasVideo() {
    let p = player()
    var s = PageState(title: "Song", artist: "A", duration: 100, paused: false, hasVideo: true); s.video = "alone"; s.board = "a still picture"
    p.receive(s)
    #expect(!p.hasVideo)
    s.paired = true
    p.receive(s)
    #expect(p.hasVideo && p.modes.contains(.video))
}

@MainActor @Test func upNextDoesNotWaitForTheEndOfAnAd() async {
    func row(_ i: Int, _ title: String, now: Bool = false) -> CatalogItem { var s = CatalogItem(id: i, title: title); (s.video, s.selected) = ("video of \(title)", now); return s }
    let p = player()
    p.receive(queue: [row(0, "Old", now: true), row(1, "Older")])
    p.start("endpoint")
    var ad = PageState(title: "Shoes", time: 1, duration: 15, paused: false); (ad.ad, ad.next) = (true, .init(title: "New", artist: "A", art: ""))
    p.receive(ad)
    p.receive(queue: [row(0, "Old", now: true), row(1, "Older")])
    #expect(p.queueWaits)
    p.receive(queue: [row(0, "New", now: true), row(1, "Next")])
    for _ in 0..<100 where p.queueWaits { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(!p.queueWaits && p.isAd && p.queue.map(\.item.title) == ["New", "Next"])
}
@MainActor @Test func aSongThatYouTubeMovesDoesNotPassOverTheOthers() {
    func list(_ songs: String) -> [CatalogItem] { songs.enumerated().map { n, c in var i = CatalogItem(id: n, title: "\(c)"); i.video = "\(c)"; return i } }
    #expect(Player.strays(["a", "b", "c", "d", "e"], ["a", "d", "b", "c", "e"]) == ["d"])
    #expect(Player.strays(["a", "b", "c"], ["b", "c", "x"]).isEmpty)   // one left and one came
    let p = player()
    p.receive(queue: list("abcdefgh"))
    p.receive(queue: list("afbcdegh"))
    #expect(p.queue.map(\.id) == ["a 1", "f 1, 1", "b 1", "c 1", "d 1", "e 1", "g 1", "h 1"])   // only this one fades
    p.receive(queue: list("afbcdegh"))
    #expect(p.queue[1].id == "f 1, 1")
    p.receive(queue: list("ahgedcbf"))   // shuffled: whoever has the same place stays, the others fade
    #expect(p.queue.filter { $0.moved == 0 }.map(\.song) == ["a 1", "d 1"])
}

@MainActor @Test func videoStaysWhileThePageLooksForTheClip() {
    let p = player()
    p.receive(PageState(title: "One", artist: "A", time: 9, duration: 100, paused: false, hasVideo: true, video: "1", aspect: 1.8))
    p.mode = .video
    var s = PageState(title: "Two", artist: "B", time: 0, duration: 100, paused: false, video: "2"); s.unsure = true
    p.receive(s)
    #expect(p.mode == .video && p.hasVideo)
    s.unsure = false; p.receive(s)   // now it knows
    #expect(p.mode == .lyrics && !p.hasVideo)
}
@MainActor @Test func videoWaitsForTheClipOfANewSong() {
    let p = player()
    var s = PageState(title: "One", artist: "A", time: 9, duration: 100, paused: false, hasVideo: true, video: "1", aspect: 1.8)
    p.receive(s)
    #expect(!p.videoWaits)
    p.expect(.init(title: "Two", artist: "B", art: ""))
    #expect(p.videoWaits)
    (s.title, s.artist, s.video, s.time, s.aspect) = ("Two", "B", "2", 0, 0); p.receive(s)
    #expect(p.videoWaits)
    (s.time, s.aspect) = (0.5, 1.8); p.receive(s)
    #expect(!p.videoWaits)
    p.expect(.init(title: "Three", artist: "C", art: ""))
    (s.title, s.artist, s.video, s.time, s.aspect) = ("Three", "C", "3", 0.4, 0); p.receive(s)
    #expect(p.videoWaits)
    s.paused = true; p.receive(s)
    #expect(!p.videoWaits)   // nothing more loads while the song is paused
    p.mode = .video; p.expect(.init(title: "Four", artist: "D", art: ""))
    #expect(!p.videoWaits)   // from one clip to the next you never wait
}

@MainActor @Test func theCoverComesAtOnceWhenTheNextSongHasNoClip() {
    let p = player()
    var s = PageState(title: "One", artist: "A", time: 9, duration: 100, paused: false, hasVideo: true, video: "1", aspect: 1.8)
    p.receive(s); p.mode = .video
    p.expect(.init(title: "Two", artist: "B", art: "", clip: false, video: "2"))
    #expect(p.mode == .lyrics && !p.modes.contains(.video) && p.title == "Two")
    p.receive(s)   // the page still talks about the last clip
    #expect(!p.modes.contains(.video))
    (s.title, s.artist, s.video, s.hasVideo, s.aspect) = ("Two", "B", "2", false, 0); p.receive(s)
    #expect(p.mode == .lyrics && !p.hasVideo)
    p.expect(.init(title: "Three", artist: "C", art: ""))
    #expect(!p.hasVideo)   // nobody knows yet
}
@MainActor @Test func upNextMarksTheSongAfterTheAd() {
    func row(_ i: Int, now: Int) -> CatalogItem { var s = CatalogItem(id: i, title: "\(i)"); (s.video, s.selected) = ("\(i)", i == now); return s }
    let p = player()
    var s = PageState(title: "0", artist: "A", time: 9, duration: 100, paused: false, video: "0")
    p.receive(s); p.receive(queue: [row(0, now: 0), row(1, now: 0)])
    #expect(p.queue.first { $0.id == p.inQueue }?.item.title == "0")
    (s.ad, s.title, s.video) = (true, "An ad", "1"); p.receive(s); p.receive(queue: [row(0, now: 1), row(1, now: 1)])
    #expect(p.queue.first { $0.id == p.inQueue }?.item.title == "1")
}
@MainActor @Test func upNextNeverGoesEmptyWhileASongPlays() {
    let p = player()
    p.receive(PageState(title: "One", artist: "A", time: 9, duration: 100, paused: false, video: "1"))
    p.receive(queue: [CatalogItem(id: 0, title: "One"), CatalogItem(id: 1, title: "Two")])
    p.receive(queue: [])   // the page loads again
    #expect(p.queue.count == 2)
}

@MainActor @Test func aJumpNeverTakesTheLyricsBack() {
    let p = player()
    var s = PageState(title: "Song", artist: "A", time: 10, duration: 200, paused: false); s.video = "v"
    p.receive(s)
    p.seek(60)
    s.time = 10.4; p.receive(s)
    #expect(p.elapsed == 60)
    s.time = 59.97; p.receive(s)   // there, just a little short
    #expect(p.elapsed >= 60)
    s.time = 63; p.receive(s)
    #expect(p.elapsed >= 63)
    s.time = 20; p.receive(s)
    #expect(abs(p.elapsed - 20) < 0.5)
}

@MainActor @Test func oneSkipEachSecond() async throws {
    let p = player()
    p.receive(PageState(title: "A", artist: "B", time: 60, duration: 200, paused: true))
    p.next()
    #expect(p.elapsed == 0)
    p.seek(60); p.next()
    #expect(p.elapsed == 60)   // too soon
    p.previous()
    #expect(p.elapsed == 0)   // back to the start of the song, which is always allowed
    try await Task.sleep(for: .seconds(1))
    p.seek(60); p.next()
    #expect(p.elapsed == 0)
}

@MainActor @Test func aPickedQualityLastsOneStayInVideo() async {
    let p = player()
    p.receive(PageState(title: "A", artist: "B", duration: 100, paused: false, hasVideo: true))
    p.mode = .video
    p.pickQuality(2160)
    p.mode = .lyrics; p.mode = .video
    try? await Task.sleep(for: .seconds(1))
    #expect(p.pickedLines == 2160)
    p.mode = .lyrics
    for _ in 0..<150 where p.pickedLines != 0 { try? await Task.sleep(for: .milliseconds(20)) }
    #expect(p.pickedLines == 0)
}

/// A sheet of five by five frames, each with a gray picture in the middle.
private func frames(_ picture: CGRect, title: Bool = false, line: Bool = false) -> Data {
    let c = CGContext(data: nil, width: 800, height: 450, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    for i in 0..<25 {
        let at = CGPoint(x: i % 5 * 160, y: i / 5 * 90)
        c.setFillColor(gray: 0.6, alpha: 1); c.fill((title && i == 3 ? CGRect(x: 0, y: 0, width: 160, height: 90) : picture).offsetBy(dx: at.x, dy: at.y))
        if line { c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: at.x + 159, y: at.y, width: 1, height: 90)) }
    }
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}
@Test func onlyThePictureOfAClipIsShown() async {
    let size = (w: 160, h: 90)
    #expect(await Player.bars([frames(CGRect(x: 0, y: 0, width: 160, height: 90))], frame: size) == .zero)
    let wide = await Player.bars([frames(CGRect(x: 0, y: 11, width: 160, height: 68))], frame: size)
    #expect(wide.width == 0 && abs(wide.height - 11.5 / 90) < 0.001)
    let tall = await Player.bars([frames(CGRect(x: 53, y: 0, width: 54, height: 90), title: true, line: true)], frame: size)   // with a title over the whole frame and a bright line at the edge
    #expect(tall.height == 0 && abs(tall.width - 53.5 / 160) < 0.001)
    #expect(await Player.bars([frames(CGRect(x: 40, y: 0, width: 120, height: 90))], frame: size) == .zero)   // dark on one side only
}

@MainActor @Test func aCardThatIsPlayedIsTheSongAtOnce() {
    let p = player()
    var s = PageState(title: "Old", artist: "A", time: 50, duration: 100, paused: false); s.video = "old"
    p.receive(s)
    var card = CatalogItem(id: 0, title: "New"); card.subtitle = "B • 2M views"; card.art = "its own"; card.video = "new"; card.play = "endpoint"
    p.launch(card, .idle)
    #expect(p.mode == .lyrics && p.carded && p.title == "New" && p.artist == "B" && p.elapsed == 0)
    p.receive(s)   // the page still talks about the old song
    #expect(p.title == "New" && p.queueWaits)
    s = PageState(title: "New", artist: "B", time: 1, duration: 200, paused: false); s.video = "new"
    s.art = "another picture"
    p.receive(s)
    #expect(p.title == "New" && p.duration == 200 && p.carded && p.artURL == "its own")
    s.video = "its clip"   // with Premium, the same song may go on as its clip
    p.receive(s)
    #expect(p.artURL == "its own")
    s.title = "Next"; s.video = "next"
    p.receive(s)
    #expect(p.artURL == "another picture")
}
@MainActor @Test func aSongPickedFromAListShowsAtOnce() {
    let p = player()
    p.receive(PageState(title: "Old", artist: "A", time: 50, duration: 100, paused: false))
    var row = CatalogItem(id: 0, title: "New"); (row.subtitle, row.artist, row.art, row.video, row.play) = ("Song • B & C • 3:20", "B & C", "cover", "new", "endpoint")
    p.start(row)
    #expect(p.title == "New" && p.artist == "B & C" && p.artURL == "cover" && p.current == "new" && p.elapsed == 0)
    var album = CatalogItem(id: 1, title: "Album"); album.open = "page"
    p.open(album); p.top?.page = CatalogPage(header: .init(title: "Album", art: "album", by: "D"))
    (row.title, row.subtitle, row.artist, row.art, row.video) = ("Third", "2M plays", "", "", "third")   // the rows of an album do not say these
    p.start(row)
    #expect(p.title == "Third" && p.artist == "D" && p.artURL == "album")
    (row.title, row.open) = ("A playlist", "page")   // not a song, so its name waits for the first one
    p.start(row)
    #expect(p.title == "Third")
}
@MainActor @Test func aSongPickedDuringAnAdIsNamedToo() {
    let p = player()
    var ad = PageState(title: "Shoes", artist: "", time: 3, duration: 15, paused: false); (ad.ad, ad.next) = (true, .init(title: "Old", artist: "A", art: ""))
    p.receive(ad)
    #expect(p.title == "Old")
    var row = CatalogItem(id: 0, title: "New"); (row.artist, row.video, row.play) = ("B", "new", "endpoint")
    p.start(row); p.receive(ad)
    #expect(p.isAd && p.title == "New" && p.artist == "B")
    p.receive(PageState(title: "New", artist: "B", time: 0.2, duration: 200, paused: false))
    #expect(!p.isAd && p.title == "New" && p.duration == 200)
}
@MainActor @Test func aSongFromDiscoverStaysOnItsCard() {
    let p = player()
    var card = CatalogItem(id: 0, title: "One"); card.subtitle = "A"; card.art = "card"; card.video = "1"; card.play = "endpoint"
    var s = PageState(title: "One", artist: "A", time: 40, duration: 100, paused: false); s.video = "1"
    p.launch(card, .idle); p.receive(s); p.lower()
    #expect(p.mode == .discover && p.carded)
    p.launch(card, .idle)   // a click opens the song and does not start it again
    #expect(p.mode == .lyrics && p.elapsed >= 40 && p.isPlaying)
    p.lower(); p.leaveCard()
    #expect(!p.carded)
    p.launch(card, .idle); p.lower(); p.mode = .search
    #expect(!p.carded)
    p.mode = .discover; p.launch(card, .idle)
    p.expect(.init(title: "Two", artist: "B", art: "other"))
    #expect(!p.carded)
}
@MainActor @Test func aPageKeepsThePictureOfItsCard() {
    var card = CatalogItem(id: 0, title: "Mix"); card.art = "card"
    let tapped = CatalogEntry(endpoint: "x", title: "Mix", origin: card), typed = CatalogEntry(endpoint: "x", title: "Mix")
    #expect(tapped.header?.art == "card")
    for e in [tapped, typed] { e.page = CatalogPage(header: .init(title: "Mix", subtitle: "60 songs", art: "page")) }
    #expect(tapped.header?.art == "card" && tapped.header?.subtitle == "60 songs" && typed.header?.art == "page")
}
@MainActor @Test func aSongKeepsTheCoverItCameWith() {
    let p = player()
    var s = PageState(title: "One", artist: "A", time: 0, duration: 100, paused: true); s.video = "1"; s.art = "album"
    p.receive(s)
    s.art = "picture of the clip"
    p.receive(s)
    #expect(p.artURL == "album")
    p.expect(.init(title: "Two", artist: "B", art: "from Up Next"))
    s.title = "Two (Official Video)"; s.artist = "B"; s.video = "2"; s.art = "another"
    p.receive(s)
    #expect(p.artURL == "from Up Next" && p.title == "Two (Official Video)")
    p.expect(.init(title: "Three", artist: "C", art: "from Up Next too"))
    s.title = "Something else"; s.video = "4"; s.art = "its own"   // not the song that was expected
    p.receive(s)
    #expect(p.artURL == "its own")
}
@MainActor @Test func aSongAfterAnAdHasItsOwnNameAndCover() {
    let p = player()
    var ad = PageState(title: "Shoes", artist: "Shop", art: "shoes", time: 3, duration: 15, paused: false); (ad.ad, ad.next) = (true, .init(title: "Song", artist: "A", art: "cover"))
    p.receive(ad)
    #expect(p.title == "Song" && p.artURL == "cover")
    ad.ad = false; ad.next = nil; ad.video = "song"   // the ad is over, but the page still has its name and its picture
    p.receive(ad)
    #expect(p.title == "Song" && p.artist == "A" && p.artURL == "cover")
    var s = PageState(title: "Song", artist: "A", art: "large cover", time: 0.1, duration: 200, paused: false); s.video = "song"
    p.receive(s)
    #expect(p.title == "Song" && p.artURL == "cover" && p.duration == 200)
}
@MainActor @Test func theCoverOfTheLastSongDoesNotStay() {
    let p = player()
    func say(_ title: String, _ video: String, _ art: String) { p.receive(PageState(title: title, artist: "A", art: art, time: 9, duration: 100, paused: false, video: video)) }
    say("One (Official Video)", "1", "one"); say("One", "1", "one")   // the page has found a better name
    say("One", "2", "one")   // the ID of the next song comes first
    say("Two", "2", "two")
    #expect(p.title == "Two" && p.artURL == "two")
}
@MainActor @Test func theFirstSongShowsBeforeThePageSpeaks() {
    let p = player()
    var card = CatalogItem(id: 0, title: "First"); card.subtitle = "A"; card.art = "its own"; card.video = "v"; card.play = "endpoint"
    p.launch(card, .idle)
    #expect(p.hasTrack && p.title == "First")
    var s = PageState(title: "", artist: "", time: 0, duration: 15, paused: false); s.ad = true   // an ad comes first and the cover stays
    p.receive(s)
    s = PageState(title: "First", artist: "A", time: 0, duration: 200, paused: false); s.video = "v"; s.art = "another picture"
    p.receive(s)
    #expect(p.artURL == card.art)
}
@MainActor @Test func aRefusedSongStaysAtRestAndPetuniaSaysWhy() {
    let p = player()
    p.receive(PageState(title: "Old", artist: "A", time: 50, duration: 100, paused: false, video: "old"))
    var row = CatalogItem(id: 0, title: "New"); (row.artist, row.art, row.video, row.play) = ("B", "cover", "new", "endpoint")
    p.start(row)
    #expect(p.isPlaying && p.starting && p.trouble == nil)
    p.refuse("new", account: true, why: "")
    #expect(p.trouble == .account && !p.isPlaying && !p.starting && p.elapsed == 0)
    #expect(p.title == "New" && p.artist == "B" && p.artURL == "cover" && p.videoID == "new")
    p.trouble = nil; p.toggle(); p.refuse("new", account: true, why: "")   // Play asks again
    #expect(p.trouble == .account && !p.isPlaying && p.title == "New")
    var ad = PageState(title: "Shoes", artist: "Shop", time: 3, duration: 15, paused: false, ad: true); ad.next = .init(title: "New", artist: "B", art: "")
    p.receive(ad); (row.title, row.video) = ("Third", "3"); p.start(row)
    p.refuse("3", account: false, why: "Video unavailable")   // it was picked during an ad
    #expect(!p.isAd && p.title == "Third" && p.trouble == .refused("Video unavailable"))
    let member = player()
    member.open(with: LastVisit(shelves: [], signedIn: true, avatar: ""))
    member.refuse("new", account: true, why: "This video is private")
    #expect(member.trouble == .refused("This video is private"))   // with an account, signing in is not the answer
    p.receive(PageState(title: "Next", artist: "C", time: 0.1, duration: 100, paused: false, video: "next"))
    #expect(p.trouble == nil && p.isPlaying)   // the music plays, so there is nothing to say
}
@MainActor @Test func petuniaSaysWhenNothingComes() async throws {
    let p = player(); p.patience = .milliseconds(300)
    var row = CatalogItem(id: 0, title: "New"); (row.artist, row.video, row.play) = ("B", "new", #"{"watchEndpoint":{"videoId":"new","playlistId":"mix"}}"#)
    p.start(row)
    try await Task.sleep(for: .milliseconds(700))
    #expect(p.trouble == nil && p.starting)   // it may only be slow
    for _ in 0..<100 where p.trouble == nil { try await Task.sleep(for: .milliseconds(100)) }   // a busy Mac says it later
    #expect(p.trouble == .silence && !p.starting && p.title == "New")
    p.receive(PageState(title: "New", artist: "B", time: 0.1, duration: 100, paused: false, video: "new"))
    #expect(p.trouble == nil && !p.waits)   // it came after all
    p.start("a list")
    try await Task.sleep(for: .milliseconds(500))
    #expect(p.trouble == nil && !p.starting)   // the last song still plays
    p.toggle(); p.start("a list")
    try await Task.sleep(for: .milliseconds(500))
    #expect(p.trouble == .silence)
    #expect(Player.origin(of: row.play) == ["new", "mix"] && Player.origin(of: "a list") == ["", ""])
}
@MainActor @Test func theClockWaitsForTheSound() async throws {
    let p = player()
    var s = PageState(title: "A", artist: "B", time: 50, duration: 200, paused: false)
    p.receive(s)
    try await Task.sleep(for: .milliseconds(500))
    #expect(p.elapsed > 50 && !p.waits)
    (s.time, s.rate) = (p.elapsed, 0)   // the network has stopped
    p.receive(s)
    let stopped = p.elapsed
    #expect(!p.waits)   // a short wait does not show
    try await Task.sleep(for: .milliseconds(1300))
    #expect(p.elapsed == stopped && p.waits)
    s.rate = 1; p.receive(s)
    #expect(!p.waits)
    s.rate = 0; s.paused = true; p.receive(s)   // you stopped it yourself
    try await Task.sleep(for: .milliseconds(1300))
    #expect(!p.waits)
}
@MainActor @Test func anAdDoesNotBringTheOldSongBack() {
    let p = player()
    p.receive(PageState(title: "Old", artist: "A", time: 50, duration: 100, paused: false))
    p.expect(.init(title: "New", artist: "B", art: ""))
    var ad = PageState(title: "Shoes", artist: "", time: 0, duration: 15, paused: false); ad.ad = true
    ad.next = .init(title: "Old", artist: "A", art: "")   // the page is a little late
    p.receive(ad)
    #expect(p.isAd && p.title == "New")
    p.receive(ad)
    #expect(p.title == "New")
    ad.next = .init(title: "New (Live)", artist: "B", art: "")
    p.receive(ad)
    #expect(p.title == "New (Live)")
}
@Test func lyricsAreLaidOnTheClip() {
    func line(_ t: Double) -> LyricLine { LyricLine(start: t, end: t + 3, words: [.init(text: "a", start: t), .init(text: "b", start: t + 1)]) }
    let late = SongMap(length: 233, parts: [.init(here: 36.4, there: 0, lasts: 228)])
    #expect(late.lay([line(10), line(230)]).map(\.start) == [46.4, 266.4])   // and it goes on after the last known part
    #expect(late.lay([line(10)])[0].words.map(\.start) == [46.4, 47.4] && late.lay([line(10)])[0].end == 49.4)
    let cut = SongMap(length: 200, parts: [.init(here: 0, there: 9, lasts: 50), .init(here: 50, there: 120, lasts: 80)])   // this one leaves out the beginning and a verse
    #expect(cut.lay([line(2), line(20), line(80), line(130)]).map(\.start) == [11, 60])
}
@Test(arguments: [("Dani Mocanu - Germania 🇩🇪 Official Video", "Dani Mocanu", "Germania", "Dani Mocanu"), ("ADI x Alexandra Stan - Aer | Official Video", "Adi Istrate", "Aer", "ADI"),
                  ("Give It To Me (feat. Justin Timberlake)", "Timbaland", "Give It To Me", "Timbaland"), ("Curaj", "Satoshi, magnat, & feoctist", "Curaj", "Satoshi")])
func aSongIsLookedForUnderItsBareName(_ title: String, _ artist: String, _ bare: String, _ first: String) {
    let all = LyricsService.names(title, artist: artist)
    #expect(all.contains(.init(title: bare, artist: first)) && all[0].artist == artist && all.count <= 3, "\(all)")
}
private let verse = ["I had a dream last night", "You were there with me", "Walking down the line", "Nothing left to say", "Every road is long", "Take me to the sea", "Hold on to the light", "Morning never comes"]
private func sung(_ from: Double) -> [LyricLine] { verse.enumerated().map { LyricLine(start: from + Double($0) * 5, end: from + Double($0) * 5 + 4, text: $1) } }
private func captions(_ from: Double, written: Bool = true, _ texts: [String] = verse) -> Captions { Captions(written: written, events: texts.enumerated().map { .init(start: from + Double($0) * 5, pieces: [(0, "♪ " + $1.uppercased() + " ♪")]) }) }
@Test func lyricsFindTheirPlaceByTheCaptions() {
    func start(_ r: LyricsService.Result) -> Double? { if case .synced(let l) = r { l.first?.start } else { nil } }
    var f = LyricsService.Found(); f.synced = [(200, sung(10))]; f.plain = "words"
    #expect(start(f.fit(200)) == 10)
    #expect(start(f.fit(235, clip: true, captions: captions(45))) == 45)
    #expect(start(f.fit(200, clip: true, captions: captions(27))) == 27)   // the same for a clip as long as the song
    #expect(start(f.fit(200, map: SongMap(length: 200, parts: [.init(here: 30, there: 0, lasts: 200)]), clip: true, captions: captions(42))) == 42)   // the map, corrected by the captions
    #expect(start(f.fit(200, map: SongMap(length: 200, parts: [.init(here: 30, there: 0, lasts: 200)]), clip: true, captions: captions(40.2))) == 40)
    if case .plain = f.fit(235, clip: true) {} else { Issue.record("lines that cannot be placed are shown as plain text") }
    let other = captions(45, ["Something else is said here", "By people in a room", "Who never sing a word", "Of what the song is about", "And so it goes on", "Until the end of it", "With nothing in common", "At any place at all"])
    #expect(other.shift(of: sung(10)) == nil)
    #expect(start(LyricsService.Found().fit(235, clip: true, captions: captions(45))) == 45)   // no lyrics, so the captions are used
    if case .none = LyricsService.Found().fit(235, clip: true, captions: captions(45, written: false)) {} else { Issue.record("what YouTube heard by itself is no lyrics") }
}
@Test func namesThatAreWholeAreAskedForOnce() {
    #expect(LyricsService.names("Dancing Queen", artist: "ABBA") == [.init(title: "Dancing Queen", artist: "ABBA")])
    #expect(LyricsService.names("September", artist: "Earth, Wind & Fire")[0] == .init(title: "September", artist: "Earth, Wind & Fire"))
}
@MainActor @Test func lyricsAreLookedForWithTheLengthOfTheirSong() async {
    let p = player()
    func asked(_ length: Double) async -> Bool {
        for _ in 0..<100 where p.timed != length { try? await Task.sleep(for: .milliseconds(20)) }
        return p.timed == length
    }
    var s = PageState(title: "One", artist: "A", time: 0, duration: 70, paused: false); s.video = "1"   // still the length of the old song
    p.receive(s)
    #expect(await asked(70))
    s.duration = 149.5
    p.receive(s)
    #expect(await asked(149.5))
    s.duration = 150   // rounded, but the same
    p.receive(s)
    #expect(p.timed == 149.5)
}
@MainActor @Test func aSongWithoutItsArtistWaitsForItsLyrics() {
    let p = player()
    var card = CatalogItem(id: 0, title: "First"); card.video = "v"; card.play = "endpoint"   // Speed dial gives only this
    p.launch(card, .idle)
    #expect(p.lyricsState == .idle)
    var s = PageState(title: "First", artist: "A", time: 0, duration: 200, paused: false); s.video = "v"
    p.receive(s)
    #expect(p.lyricsState == .loading && p.artist == "A")
}

@Test func aCoverIsTakenOutOfItsBlurredFrame() {
    func wide(framed: Bool) -> CGImage {
        let c = CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for x in 0..<1280 { c.setFillColor(gray: 0.15 + 0.1 * Double(x) / 1280, alpha: 1); c.fill(CGRect(x: x, y: 0, width: 1, height: 720)) }
        let r = framed ? CGRect(x: 325, y: 45, width: 630, height: 630) : CGRect(x: 0, y: 0, width: 1280, height: 720)
        c.setFillColor(gray: 0.7, alpha: 1); c.fill(r)
        for i in 0..<60 { c.setFillColor(gray: 0.4, alpha: 1); c.fill(CGRect(x: r.minX + Double(i * 83 % 560), y: r.minY + Double(i * 47 % 560), width: 40, height: 22)) }
        return c.makeImage()!
    }
    let r = ImageLoader.cover(in: wide(framed: true))
    #expect(r.map { abs($0.minX - 325) < 10 && abs($0.minY - 45) < 10 && $0.minX >= 325 && abs($0.width - $0.height) < 2 } == true)
    #expect(ImageLoader.cover(in: wide(framed: false)) == nil)
}
/// The pictures of older clips have black bars, which would show on a square cover.
@Test func blackBarsAreCutOffACover() {
    func picture(_ width: Int, _ height: Int, bars: Bool, gray: Double = 0.5) -> CGImage {
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(gray: gray, alpha: 1)); c.fill(CGRect(x: 0, y: bars ? height / 8 : 0, width: width, height: bars ? height * 3 / 4 : height))
        return c.makeImage()!
    }
    let r = ImageLoader.unbarred(picture(480, 360, bars: true))
    #expect(r.map { abs($0.width / $0.height - 16.0 / 9) < 0.03 } == true)
    #expect(ImageLoader.unbarred(picture(480, 360, bars: false)) == nil)   // the clip itself is 4:3
    #expect(ImageLoader.unbarred(picture(1280, 720, bars: false)) == nil && ImageLoader.unbarred(picture(480, 360, bars: false, gray: 0)) == nil)
}
