import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Petunia

/// Opens the real YouTube Music as a guest, with the code of Petunia itself.
@MainActor final class Look {
    let engine = WebEngine(store: .nonPersistent())
    private(set) var reached = false, tried: Set<Part> = [], cannot: [Part: Set<String>] = [:], seen: [Part: Set<String>] = [:]
    private var ready = false, shelves: [CatalogSection] = [], pages: [String: CatalogPage] = [:], answered: Set<String> = [], continued: Set<String> = [], queue: [CatalogItem] = [], state = PageState(), window: NSWindow?
    private var ad = false, adsCame = false, adsMissed = false, adFaults: Set<String> = [], adNames: Set<String> = []

    init() {
        engine.onAccount = { [weak self] _, _ in self?.ready = true }
        engine.onShelves = { [weak self] s, _ in self?.shelves = s }
        engine.onPage = { [weak self] id, p in self?.pages[id] = p; self?.answered.insert(id) }
        engine.onMore = { [weak self] id, p, same in self?.pages[id] = p; self?.answered.insert(id); if same { self?.continued.insert(id) } }
        engine.onQueue = { [weak self] in self?.queue = $0 }
        engine.onState = { [weak self] in self?.state = $0 }
    }

    func run(searching query: String, playing: Bool) async {
        if playing { show() }
        engine.start()
        guard await open() else { return }
        reached = true
        let filled = await until(30) { shelves.count >= 3 && shelves.allSatisfy { $0.items.count > 2 } }, home = shelves.flatMap(\.items)
        check(.home, misses: filled ? missing(from: home) : [])
        seen[.home] = await names(of: #"{"browseEndpoint":{"browseId":"FEmusic_home"}}"#).union(await parts())

        let ask = String(decoding: try! JSONSerialization.data(withJSONObject: ["searchEndpoint": ["query": query]]), as: UTF8.self)
        let found = await visit(ask), items = found?.sections.flatMap(\.items) ?? []
        check(.search, misses: items.count > 3 ? missing(from: items, others: found?.chips.isEmpty == false ? [] : ["filters"]) : [])
        seen[.search] = await names(of: ask)
        let pictures = (items + home).map(\.art).filter { !$0.isEmpty }
        if !pictures.isEmpty { await check(.cover) { await self.covers(pictures) } }
        // The list after a song looks the same when nothing plays.
        if let song = items.first(where: { !$0.video.isEmpty })?.video { seen[.queue] = await names(of: #"{"watchEndpoint":{"videoId":"\#(song)","playlistId":"RDAMVM\#(song)"}}"#) }

        // The kind of a page is in its address, which is the same in every language. When Search does not lead there, Discover may.
        for (part, mark) in [(Part.album, #""MPRE"#), (.artist, #""UC"#), (.playlist, #""VL"#)] {
            var open = items.first { $0.open.contains(mark) }?.open
            for chip in found?.chips ?? [] where open == nil { open = await visit(chip.open)?.sections.flatMap(\.items).first { $0.open.contains(mark) }?.open }
            open = open ?? home.first { $0.open.contains(mark) }?.open
            guard let open else { if cannot[.search] == nil { check(part, misses: []) }; continue }
            let page = await visit(open), songs = page?.sections.flatMap(\.items) ?? [], header = page?.header
            var gone = Set<String>()
            if header?.title.isEmpty != false { gone.insert("title") }
            if header?.art.isEmpty != false { gone.insert("cover") }
            if header?.play.isEmpty != false { gone.insert("Play button") }
            check(part, misses: songs.count > (part == .album ? 0 : 2) ? missing(from: songs, pictures: part != .album, others: gone) : [])
            seen[part] = await names(of: open)
        }

        let genres = #"{"browseEndpoint":{"browseId":"FEmusic_moods_and_genres"}}"#, tiles = await visit(genres)?.sections.flatMap(\.items) ?? []
        await check(.moods) { guard tiles.count > 10 else { return false }; return await !self.engine.covers(of: tiles[0].open).isEmpty }
        seen[.moods] = await names(of: genres)

        // The filters change places, and some find only a few results. One long list is enough.
        var opened = false, rest: String?
        for chip in found?.chips ?? [] where rest == nil {
            guard let list = await visit(chip.open), !list.sections.isEmpty else { continue }
            (opened, rest) = (true, list.next.first)
        }
        if opened {
            await check(.more) {
                guard let rest else { return false }
                self.engine.send("more", "rest", rest)
                return await self.until(20) { self.answered.contains("rest") } && self.continued.contains("rest") && self.pages["rest"]?.sections.isEmpty == false   // the same list, and not something else
            }
        }
        await check(.lyrics) { await LyricsService.find(title: "Hello", artist: "Adele", length: 295)?.synced.isEmpty == false }
        if playing { await play() }
    }

    /// Plays a clip without sound. Without an account, nearly every song begins with one or two ads.
    private func play() async {
        let watch = Task { await watchAds() }
        defer {
            watch.cancel()
            if adsCame { check(.ads, misses: adsMissed ? [] : adFaults.isEmpty ? nil : adFaults); seen[.ads] = adNames }
        }
        engine.send("volume", 0.0); engine.send("mode", "video")
        engine.send("start", #"{"watchEndpoint":{"videoId":"4NRXx6U8ABQ","playlistId":"RDAMVM4NRXx6U8ABQ"}}"#)
        let runs = { !self.ad && !self.state.ad && !self.state.paused && self.state.time > 2 && !self.state.title.isEmpty }
        await check(.song) { await self.music(runs) }
        guard cannot[.song] == nil else { return }
        await check(.clip) { await self.until(20) { self.state.aspect > 0 && self.state.hasVideo } }
        await check(.queue) { await self.until(20) { self.queue.count > 5 && self.queue.first(where: \.selected)?.video == self.state.video } }
        await check(.queue) {   // a click on a row moves nothing
            let old = self.queue
            guard old.count > 8, let row = old.last(where: { $0.id == old[0].id + 5 }) else { return false }
            self.engine.send("playQueue", row.id)
            guard await self.music({ runs() && self.state.video == row.video }) else { return false }
            self.engine.send("queue"); try? await Task.sleep(for: .seconds(1))
            return self.queue.prefix(old.count).map(\.video) == old.map(\.video)
        }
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
        await check(.next) { await self.music { runs() && self.state.title != last.title } }
        if cannot[.next] == nil { await check(.cover) { await self.until(10) { !self.state.art.isEmpty && self.state.art != last.art } } }
        await check(.repeats) {   // a song that starts alone goes on to the next one
            let song = "JGwWNGJdvx8"
            self.engine.send("start", #"{"watchEndpoint":{"videoId":"\#(song)"}}"#)
            guard await self.music({ runs() && self.state.video == song && self.queue.count > 5 }) else { return false }
            self.engine.send("repeat")
            guard await self.until(5, { self.state.repeats == .all }) else { return false }
            self.engine.send("next")
            return await self.music { runs() && self.state.video != song }
        }
        engine.send("pause")
    }
    /// The player knows on its own when it plays an ad, and what it plays then is not as long as the song. Petunia has to say the same.
    private func watchAds() async {
        var missed = 0, silent = 0, stuck = 0
        while !Task.isCancelled {
            let said = await ask("""
                const a = document.getElementById('movie_player'), v = document.querySelector('ytmusic-player video'), song = a?.getDuration?.() ?? 0, words = a?.querySelector('.video-ads');
                const ad = a?.getPresentingPlayerType?.() === 2 || v?.duration > 0 && song > 0 && Math.abs(v.duration - song) > 3;
                return [ad && 'an ad', v?.currentTime > 1 && 'it plays', a?.classList.contains('ad-showing') && 'ad-showing', words && 'video-ads', ...['ad-badge', 'pod-index'].filter(n => words?.querySelector(`[class*="${n}"]`)?.textContent)].filter(Boolean);
                """)
            ad = said.contains("an ad")
            if ad { adsCame = true; adNames.formUnion(said.subtracting(["an ad", "it plays"])) }
            missed = ad && !state.ad ? missed + 1 : 0
            silent = ad && state.ad && said.contains("it plays") && said.isDisjoint(with: ["ad-badge", "pod-index"]) ? silent + 1 : 0
            stuck = !ad && state.ad ? stuck + 1 : 0
            if missed > 5 { adsMissed = true }   // two seconds, and an ad begins or ends in much less
            if silent > 10 { adFaults.insert("“Sponsored” label") }
            if stuck > 10 { adFaults.insert("way back to the song") }
            if ad { await skip() }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
    /// Presses Skip when YouTube offers it, with a real click. The page ignores the clicks of a script.
    private func skip() async {
        func web(in v: NSView?) -> WKWebView? { v as? WKWebView ?? v?.subviews.lazy.compactMap { web(in: $0) }.first }
        guard let window, let web = web(in: window.contentView), let at = (try? await engine.page.callJavaScript("""
            const b = [...document.querySelectorAll('.video-ads [class*="skip-button"]')].find(b => b.tagName === 'BUTTON' && b.checkVisibility({ visibilityProperty: true }) && b.getBoundingClientRect().width > 5);
            const r = b?.getBoundingClientRect(); return r ? [r.x + r.width / 2, r.y + r.height / 2] : null;
            """, contentWorld: .page)) as? [Double], at.count == 2 else { return }
        let point = web.convert(NSPoint(x: at[0], y: web.isFlipped ? at[1] : web.bounds.height - at[1]), to: nil)
        for kind in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            guard let e = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            switch kind { case .leftMouseDown: web.mouseDown(with: e); try? await Task.sleep(for: .milliseconds(70)); case .leftMouseUp: web.mouseUp(with: e); default: web.mouseMoved(with: e) }
        }
    }
    /// Waits a minute for the music. The time of the ads does not count, but they have to end.
    private func music(_ plays: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(600)
        var left = 60.0
        while !plays() {
            if left < 0 || .now > end { return false }
            if !ad { left -= 0.2 }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return true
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
    private func check(_ part: Part, _ works: () async -> Bool) async { check(part, misses: await works() ? nil : []) }
    /// `nil` when it works, an empty list when nothing does.
    private func check(_ part: Part, misses: Set<String>?) {
        tried.insert(part)
        if let misses { cannot[part] = misses }
    }
    /// What most of these songs and covers do not have. A single one without a picture happens on YouTube too.
    private func missing(from items: [CatalogItem], pictures: Bool = true, others: Set<String> = []) -> Set<String>? {
        let few = { (has: (CatalogItem) -> Bool) in items.count(where: has) * 2 <= items.count }
        var gone = others
        if few({ !$0.title.isEmpty }) { gone.insert("names") }
        if pictures, few({ !$0.art.isEmpty }) { gone.insert("pictures") }
        if few({ !$0.play.isEmpty }) { gone.insert("Play button") }
        return gone.isEmpty ? nil : gone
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
            return [...value.split(' ').filter(n => typeof a[n] === 'function' && !(n in HTMLElement.prototype)), ...['items', 'automixItems', 'autoplay', 'playbackContentMode', 'repeatMode'].filter(n => n in q),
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

/// The file and the line of Petunia where a name is used.
func placeInPetunia(_ name: String) -> String? {
    let words = name.split(separator: ".").map(String.init), folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/Petunia")
    let files = ["Bridge.swift", "LyricsService.swift", "WebEngine.swift"].map { ($0, (try? String(contentsOf: folder.appending(path: $0), encoding: .utf8))?.components(separatedBy: "\n") ?? []) }
    for fits in [{ (l: String) in words.allSatisfy(l.contains) }, { $0.contains(words[0]) }] {
        for (file, lines) in files { if let n = lines.firstIndex(where: fits) { return "\(file), line \(n + 1)" } }
    }
    return nil
}

/// The weekly check. `PETUNIA_WATCH` is `catalog`, `play` for the music too, or `learn` to write down what is there now.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["PETUNIA_WATCH"] != nil), .timeLimit(.minutes(60))) func youTubeMusicStillFits() async throws {
    let env = ProcessInfo.processInfo.environment, mode = env["PETUNIA_WATCH"]!, plays = mode != "catalog"
    let here = URL(filePath: #filePath).deletingLastPathComponent(), file = here.appending(path: "youtube.json")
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
        if mode == "learn" { looks.append(look.seen); print("looked at \(query), cannot: \(look.cannot.keys.map(\.rawValue))"); continue }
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
    let report = Report(.every(tries), reached: !tries.isEmpty, tried: tried, place: placeInPetunia)
    if let path = env["PETUNIA_REPORT"] { try JSONEncoder().encode(report).write(to: URL(filePath: path)) }
    print(report.title)
    #expect(report.level != .broken, "\(report.text)")
}
