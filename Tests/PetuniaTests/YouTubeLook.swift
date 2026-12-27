import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Petunia

/// Opens the real YouTube Music as a guest, with the code of Petunia itself.
@MainActor final class Look {
    let engine = WebEngine(store: .nonPersistent())
    private(set) var reached = false, tried: Set<Part> = [], cannot: Set<Part> = [], seen: [Part: Set<String>] = [:]
    private var ready = false, shelves: [CatalogSection] = [], pages: [String: CatalogPage] = [:], answered: Set<String> = [], queue: [CatalogItem] = [], state = PageState(), window: NSWindow?

    init() {
        engine.onAccount = { [weak self] _, _ in self?.ready = true }
        engine.onShelves = { [weak self] s, _ in self?.shelves = s }
        engine.onPage = { [weak self] id, p in self?.pages[id] = p; self?.answered.insert(id) }
        engine.onMore = { [weak self] id, p, _ in self?.pages[id] = p; self?.answered.insert(id) }
        engine.onQueue = { [weak self] in self?.queue = $0 }
        engine.onState = { [weak self] in self?.state = $0 }
    }

    func run(searching query: String, playing: Bool) async {
        if playing { show() }
        engine.start()
        guard await open() else { return }
        reached = true
        await check(.home) { await self.until(30) { self.shelves.count >= 3 && self.shelves.allSatisfy { $0.items.count > 2 } } }
        seen[.home] = await names(of: #"{"browseEndpoint":{"browseId":"FEmusic_home"}}"#).union(await parts())

        let ask = String(decoding: try! JSONSerialization.data(withJSONObject: ["searchEndpoint": ["query": query]]), as: UTF8.self)
        let found = await visit(ask), items = found?.sections.flatMap(\.items) ?? []
        await check(.search) { items.count { !$0.play.isEmpty } > 3 && found?.chips.isEmpty == false }
        seen[.search] = await names(of: ask)
        await check(.cover) { await self.covers(items.map(\.art)) }
        // The list after a song looks the same when nothing plays.
        if let song = items.first(where: { !$0.video.isEmpty })?.video { seen[.queue] = await names(of: #"{"watchEndpoint":{"videoId":"\#(song)","playlistId":"RDAMVM\#(song)"}}"#) }

        // The kind of a page is in its address, which is the same in every language.
        for (part, mark) in [(Part.album, #""MPRE"#), (.artist, #""UC"#), (.playlist, #""VL"#)] {
            var open = items.first { $0.open.contains(mark) }?.open
            for chip in found?.chips ?? [] where open == nil { open = await visit(chip.open)?.sections.flatMap(\.items).first { $0.open.contains(mark) }?.open }
            guard let open else { continue }
            let page = await visit(open)
            await check(part) { page?.header?.title.isEmpty == false && (page?.sections.flatMap(\.items) ?? []).count { !$0.play.isEmpty || !$0.open.isEmpty } > (part == .album ? 0 : 2) }
            seen[part] = await names(of: open)
        }

        let genres = #"{"browseEndpoint":{"browseId":"FEmusic_moods_and_genres"}}"#, tiles = await visit(genres)?.sections.flatMap(\.items) ?? []
        await check(.moods) { guard tiles.count > 10 else { return false }; return await !self.engine.covers(of: tiles[0].open).isEmpty }
        seen[.moods] = await names(of: genres)

        if let next = found?.chips.dropFirst().first, let long = await visit(next.open), let rest = long.next.first {
            await check(.more) { self.engine.send("more", "rest", rest); return await self.until(20) { self.answered.contains("rest") } && self.pages["rest"]?.sections.isEmpty == false }
        }
        await check(.lyrics) { await LyricsService.find(title: "Hello", artist: "Adele", length: 295)?.synced.isEmpty == false }
        if playing { await play() }
    }

    /// Plays a clip without sound. An ad is skipped once YouTube offers the button for it.
    private func play() async {
        let skip = Task {
            while !Task.isCancelled {
                _ = try? await self.engine.page.callJavaScript("document.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button-modern')?.click()", contentWorld: .page)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        defer { skip.cancel() }
        engine.send("volume", 0.0); engine.send("mode", "video")
        engine.send("start", #"{"watchEndpoint":{"videoId":"4NRXx6U8ABQ","playlistId":"RDAMVM4NRXx6U8ABQ"}}"#)
        let runs = { !self.state.ad && !self.state.paused && self.state.time > 2 && !self.state.title.isEmpty }
        await check(.song) { await self.until(120) { runs() } }
        guard !cannot.contains(.song) else { return }
        await check(.clip) { await self.until(20) { self.state.aspect > 0 && self.state.hasVideo } }
        await check(.queue) { await self.until(20) { self.queue.count > 5 && self.queue.first(where: \.selected)?.video == self.state.video } }
        seen[.song] = await player()
        await check(.quality) {   // the clip loads again, and goes on from the same second
            let from = self.state.time, other = self.state.lines.last { $0 != self.state.shown && $0 >= 360 } ?? 360
            var fell = false
            self.engine.send("quality", other)
            return await self.until(20) { fell = fell || self.state.time < from - 1; return self.state.shown == other && self.state.rate > 0 } && !fell
        }
        await check(.shuffle) {   // the song goes on, and the others change places
            let song = self.state.video, old = self.queue.map(\.video)
            self.engine.send("shuffle")
            let mixed = await self.until(5) { self.queue.count > 5 && self.queue.map(\.video) != old }
            try? await Task.sleep(for: .seconds(2))
            return mixed && self.state.video == song && Set(self.queue.map(\.video)) == Set(old)
        }
        let last = state
        engine.send("next")
        await check(.next) { await self.until(120) { runs() && self.state.title != last.title } }
        await check(.cover) { await self.until(10) { self.state.video != last.video && !self.state.art.isEmpty && self.state.art != last.art } }
        await check(.repeats) {   // a song that starts alone goes on to the next one
            let song = "JGwWNGJdvx8"
            self.engine.send("start", #"{"watchEndpoint":{"videoId":"\#(song)"}}"#)
            guard await self.until(120, { runs() && self.state.video == song && self.queue.count > 5 }) else { return false }
            self.engine.send("repeat")
            guard await self.until(5, { self.state.repeats == .all }) else { return false }
            self.engine.send("next")
            return await self.until(60) { runs() && self.state.video != song }
        }
        engine.send("pause")
    }

    /// Every cover comes, and a large one is sharper than a small one. Nothing is taken from the disk, where old covers would hide a change.
    private func covers(_ addresses: [String]) async -> Bool {
        ImageLoader.clear(); defer { ImageLoader.clear() }
        var sharp = 0
        let some = addresses.filter { !$0.isEmpty }.prefix(6)
        for a in some {
            guard let small = await ImageLoader.load(a, .row), let large = await ImageLoader.load(a, .large) else { return false }
            if large.size.width > small.size.width * 2 { sharp += 1 }
        }
        return some.count > 3 && sharp > some.count / 2
    }
    private func check(_ part: Part, _ works: () async -> Bool) async {
        tried.insert(part)
        if await !works() { cannot.insert(part) }
    }
    private func until(_ seconds: Double, _ done: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while !done() { if ContinuousClock.now > end { return false }; try? await Task.sleep(for: .milliseconds(200)) }
        return true
    }
    /// In Europe, YouTube asks about cookies first. The check refuses them all.
    private func open() async -> Bool {
        var refused = false
        return await until(60) {
            if !refused, engine.page.url?.host()?.hasPrefix("consent.") == true, !engine.page.isLoading {
                refused = true
                Task { _ = try? await engine.page.callJavaScript("document.querySelectorAll('form[action*=save] button')[0]?.click()") }
            }
            return ready
        }
    }
    private func visit(_ endpoint: String) async -> CatalogPage? {
        let id = UUID().uuidString
        engine.send("visit", id, endpoint)
        _ = await until(25) { answered.contains(id) }
        return pages[id]
    }
    /// macOS does not tell a test that its window can be seen, and the page would think it is hidden.
    private final class Seen: NSWindow { override var occlusionState: OcclusionState { .visible } }
    /// A video needs a window that can be seen. This one is small and almost clear.
    private func show() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let w = Seen(contentRect: NSRect(x: 0, y: 0, width: 480, height: 270), styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: WebView(engine.page)); w.alphaValue = 0.02; w.ignoresMouseEvents = true; w.level = .floating; w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; w.orderFrontRegardless(); window = w
    }
    func close() { window?.close(); window = nil }

    private func ask(_ script: String, _ value: String = "") async -> Set<String> {
        Set((try? await engine.page.callJavaScript(script, arguments: ["value": value], contentWorld: .page)) as? [String] ?? [])
    }
    /// Every kind of thing on a page, and the fields that Petunia reads.
    private func names(of endpoint: String) async -> Set<String> {
        await ask("""
            const server = document.querySelector('ytmusic-app').networkManager, e = JSON.parse(value), names = new Set();
            const r = e.searchEndpoint ? await server.fetch('/search', e.searchEndpoint) : e.watchEndpoint ? await server.fetch('/next', e.watchEndpoint) : await server.fetch('/browse', { browseId: e.browseEndpoint.browseId, params: e.browseEndpoint.params });
            const walk = o => { if (o && typeof o === 'object') for (const [k, v] of Object.entries(o)) {
                if (/^[a-z]\\w*(Renderer|ViewModel)$/.test(k) && v && typeof v === 'object') { names.add(k); Object.keys(v).forEach(f => names.add(k + '.' + f)); }
                if (k === 'musicVideoType') names.add(v);
                walk(v);
            } };
            walk([r.header, r.contents]);
            return [...names];
            """, endpoint).filter { !$0.contains(".") || Self.uses($0) }
    }
    /// The parts of the page that Petunia looks for by name.
    private func parts() async -> Set<String> {
        await ask("return value.split(' ').filter(n => customElements.get(n))", Self.elements.joined(separator: " "))
            .union(await ask("return ['INNERTUBE_CONTEXT', 'LOGGED_IN', 'YTMUSIC_INITIAL_DATA'].filter(n => window.ytcfg?.get?.(n) !== undefined)"))
    }
    private func player() async -> Set<String> {
        await ask("""
            const a = document.getElementById('movie_player'), q = document.querySelector('ytmusic-app').networkManager.store.getState().queue;
            const own = [...document.querySelectorAll('ytmusic-app, ytmusic-player-bar')].flatMap(e => [e, e.polymerController, e.inst]).find(e => e?.queue)?.queue;
            return [...value.split(' ').filter(n => typeof a[n] === 'function'), ...['items', 'automixItems', 'autoplay', 'playbackContentMode', 'repeatMode'].filter(n => n in q),
                ...['selectQueueItem', 'getItems', 'blockPlaybackAutostart'].filter(n => own && n in own)];
            """, Self.functions.joined(separator: " "))
            .union(await ask("return value.split(' ').filter(n => document.querySelector('#movie_player .' + n))", Self.classes.joined(separator: " ")))
            .union(await ask("return value.split(' ').filter(n => document.querySelector('[' + n + ']'))", Self.marks.joined(separator: " ")))
    }

    static let elements = Set(Bridge.script.matches(of: /ytmusic-[a-z-]+[a-z]/).map { String($0.output) })
    static let functions = Set(Bridge.script.matches(of: /api\(\)\??\.([a-zA-Z]+)/).map { String($0.1) }).subtracting(["classList"])
    /// What Petunia hides over a clip, and the marks it reads, for example the one on the song that plays.
    static let classes = Set(Bridge.script.matches(of: /\.(ytp-[a-z-]+[a-z]|iv-branding|branding-img-container)/).map { String($0.1) })
    static let marks = Set(Bridge.script.matches(of: /(?:get|has)Attribute\('([a-z-]+)'\)/).map { String($0.1) })
    static func uses(_ name: String) -> Bool { name.split(separator: ".").allSatisfy { n in Bridge.script.firstMatch(of: try! Regex("\\b\(n)\\b")) != nil } }
}

/// The weekly check. `PETUNIA_WATCH` is `catalog`, `play` for the music too, or `learn` to write down what is there now.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["PETUNIA_WATCH"] != nil), .timeLimit(.minutes(30))) func youTubeMusicStillFits() async throws {
    let env = ProcessInfo.processInfo.environment, mode = env["PETUNIA_WATCH"]!, plays = mode != "catalog"
    let here = URL(filePath: #filePath).deletingLastPathComponent(), file = here.appending(path: "youtube.json")
    let bridge = try String(contentsOf: here.appending(path: "../../Sources/Petunia/Bridge.swift"), encoding: .utf8).components(separatedBy: "\n")
    var baseline = (try? JSONDecoder().decode(Baseline.self, from: Data(contentsOf: file))) ?? Baseline()

    var tries: [Changes] = [], tried: Set<Part> = [], looks: [[Part: Set<String>]] = []
    let searches = ["adele hello", "queen bohemian rhapsody", "the weeknd blinding lights", "inna up", "daft punk one more time", "hans zimmer time"]
    for (n, query) in (mode == "learn" ? searches : Array(searches.shuffled().prefix(3))).enumerated() {
        if n > 0, mode != "learn" { try await Task.sleep(for: .seconds(20 * n)) }
        let look = Look()
        await look.run(searching: query, playing: plays)
        look.close()
        guard look.reached else { continue }
        tried.formUnion(look.tried)
        if mode == "learn" { looks.append(look.seen); print("looked at \(query), cannot: \(look.cannot.map(\.rawValue))"); continue }
        var c = baseline.changes(in: look.seen, uses: Look.uses)
        c.cannot = look.cannot
        tries.append(c)
        if c.isEmpty { break }
    }
    if mode == "learn" {
        try #require(looks.count > 3, "YouTube Music was not there often enough to learn from it")
        baseline.learn(looks)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(baseline).write(to: file)
    }
    let report = Report(.every(tries), reached: !tries.isEmpty, tried: tried) { name in
        let words = name.split(separator: ".").map(String.init)
        let line = bridge.firstIndex { l in words.allSatisfy(l.contains) } ?? bridge.firstIndex { $0.contains(words[0]) }
        return line.map { "Bridge.swift, line \($0 + 1)" }
    }
    if let path = env["PETUNIA_REPORT"] { try JSONEncoder().encode(report).write(to: URL(filePath: path)) }
    print(report.title)
    #expect(report.level != .broken, "\(report.text)")
}
