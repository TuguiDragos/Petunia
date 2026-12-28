import SwiftUI

enum Mode: String, CaseIterable, Identifiable {
    case discover = "Discover", search = "Search", library = "Library", profile = "Your Profile", settings = "Settings", lyrics = "Lyrics", video = "Video"
    var id: Self { self }
    var isStage: Bool { self == .lyrics || self == .video }
}

enum LyricsState: Equatable { case idle, loading, synced, plain(String), instrumental, missing }

func clock(_ seconds: Double) -> String {
    let s = Int(max(0, seconds))
    return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}

@MainActor @Observable final class Player {
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var duration = 0.0
    /// The exact time, for the lyrics. All the other views read `position`.
    private(set) var elapsed = 0.0
    private(set) var position = 0.0
    var scrub: Double?
    var shownPosition: Double { scrub ?? position }
    /// Goes up each time a song starts.
    private(set) var lap = 0
    private(set) var lineIndex: Int?
    private(set) var videoID = ""
    private(set) var isPlaying = false
    private(set) var isAd = false
    private(set) var adPlaced = false
    /// The last picture before an ad starts or ends.
    @ObservationIgnored private(set) var still: NSImage?
    private(set) var clipLate = false
    /// The song has just started, and its clip is not ready.
    private(set) var early = false
    /// From one clip to the next there is nothing to wait for.
    var videoWaits: Bool { early && mode != .video && !isAd }
    /// The same clip is loading again, in another quality.
    private(set) var sharpens = false
    /// Goes up when the clip is back in its place after an ad.
    private(set) var clipReturns = 0
    private(set) var reloads = 0
    /// True until the clip has a picture.
    @ObservationIgnored private var awaitsClip = false
    func clipIsHere() { awaitsClip = false; clipMoves() }
    private(set) var liked = false
    private(set) var repeats = RepeatMode.off
    private(set) var hasVideo = false
    @ObservationIgnored private(set) var pictured = false
    private(set) var videoAspect = 16.0 / 9
    private(set) var videoLines: [Int] = []
    /// The quality picked by hand. 0 means Auto.
    private(set) var pickedLines = 0
    private(set) var shownLines = 0
    private(set) var art = Artwork.empty
    private(set) var palette = Palette.idle
    private(set) var lyrics: [LyricLine] = []
    private(set) var lyricsState = LyricsState.idle
    private(set) var shelves: [CatalogSection] = []
    private(set) var moreShelves = true
    /// The new shelves, while Discover still shows the ones of last time.
    private(set) var fresh: [CatalogSection]?
    private(set) var answered = false
    private var old = false
    private(set) var stacks: [Mode: [CatalogEntry]] = [:]
    private(set) var results: CatalogEntry?
    /// A search without an answer yet. Until it comes, the old results stay.
    private(set) var searching: CatalogEntry?
    private(set) var genres: CatalogEntry?
    private(set) var genreCovers: [String: GenreArt] = [:]
    private(set) var profile: CatalogEntry?
    private(set) var libraryTab = LibraryTab.all
    private(set) var libraryPages: [LibraryTab: CatalogEntry] = [:]
    var showQueue = false
    /// Up Next closes during ads, so that Skip is always visible.
    /// Up Next is made first, and then it slides in, so nothing heavy happens while it moves.
    var queueTakesRoom: Bool { showQueue && hasTrack && !isAd }
    private(set) var queueOpen = false
    func moveQueue() async {
        try? await Task.sleep(for: .milliseconds(30))
        if !Task.isCancelled { withAnimation(.spring(duration: 0.55, bounce: 0.12)) { queueOpen = queueTakesRoom } }
    }
    /// Keeps the last answer while the next lyrics are looked for, so the screen does not jump.
    private(set) var hasLyrics = false
    private(set) var hasSynced = false
    /// Over a clip only synced lyrics can run, so for the others there is no button.
    var offersLyrics: Bool { hasLyrics && (mode != .video || hasSynced) }
    /// A song always opens without lyrics. Once they are turned on, they stay until you leave the song.
    private(set) var lyricsShown = false
    var showsLyrics: Bool { hasLyrics && mode.isStage && lyricsShown }
    /// After an ad, the screen stays as it is until the lyrics are found.
    private(set) var settling = false
    var query = ""
    private(set) var searchFocus = 0
    var visible = true
    /// What it was last time, until the page answers. The first time it is nil.
    private(set) var signedIn: Bool?
    private(set) var avatar: NSImage?
    @ObservationIgnored private var avatarURL = ""
    var login: LoginSession?
    var saving: Saving?
    var needsConsent: Bool { engine?.page.url?.host()?.hasPrefix("consent.") == true }
    var volume = 1.0 { didSet { if volume != oldValue, !receiving { engine?.send("volume", volume) } } }
    @ObservationIgnored var loud = 0.5   // the volume before it was muted
    var volumeKeys = 0   // goes up when a key or the speaker changes the volume
    var mode = Mode.discover { didSet { if mode != oldValue { modeChanged(from: oldValue) } } }

    private var catalog = Mode.discover
    var place: Mode { mode.isStage ? catalog : mode }
    var wayBack: String { "Back to \(catalog.rawValue)" }

    var showsPage: Bool { !minimized && (isAd || (mode == .video && hasVideo)) }
    var minimized = false { didSet { if minimized != oldValue { showClip() } } }
    @ObservationIgnored private var parting: Task<Void, Never>?
    /// The screens of the song need a song, and Video needs a clip. The current screen stays while the next song loads.
    var modes: [Mode] {
        [.discover, .search, .library] + [Mode.lyrics, .video].filter { $0 == mode || hasTrack && ($0 == .lyrics || hasVideo && preferences.video) }
    }
    /// Without lyrics, the same screen is called Now Playing.
    func name(of mode: Mode) -> String { mode == .lyrics && !preferences.lyrics ? "Now Playing" : mode.rawValue }
    private(set) var starting = false

    /// Discover has shown its covers. Until then, a flower turns there.
    var opened = false
    /// Another account gets a new Discover. The covers of the last one would still move away under the flower.
    private(set) var arrivals = 0

    let engine: WebEngine?
    let preferences: Preferences
    var hasTrack: Bool { !title.isEmpty }
    /// The player has all it needs to show the first song.
    var dressed: Bool { !art.isEmpty && (mode.isStage || clipKnown && lyricsState != .loading) }

    @ObservationIgnored var onLight: ([UInt8]) -> Void = { _ in }
    @ObservationIgnored private var lit = false
    @ObservationIgnored private var heard: PageState?
    /// The first cover of a song is kept, because the page may send another one a moment later.
    @ObservationIgnored private var kept: (art: String, video: String, title: String)?
    /// The name of the last ad. The page keeps it, and its picture, for a moment after the ad.
    @ObservationIgnored private var sponsor: String?
    /// The song that was asked for, and the name of the one the page still talks about.
    @ObservationIgnored private var coming: (song: PageState.Next, whole: Bool, title: String, artist: String, until: Date)?
    @ObservationIgnored private var cut: (old: String, song: PageState.Next)?
    @ObservationIgnored private var slow: Task<Void, Never>?
    @ObservationIgnored private var receiving = false
    @ObservationIgnored private var anchor = (time: 0.0, date: Date.now, rate: 1.0)
    @ObservationIgnored private var sought: (time: Double, until: ContinuousClock.Instant, reached: Bool)?
    @ObservationIgnored private var trackKey = ""
    /// After a reload, the last messages of the old page are ignored.
    @ObservationIgnored private var stale = false
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var waiting: [(name: String, a: String, b: String?)] = []
    @ObservationIgnored private(set) var artURL = ""
    @ObservationIgnored private var clips: [String: Bool] = [:]
    @ObservationIgnored private var looking = ""
    @ObservationIgnored private var clipKnown = false
    @ObservationIgnored private var origin: [String] = []
    @ObservationIgnored private var unstuck = ""
    @ObservationIgnored private var returned = ContinuousClock.now
    @ObservationIgnored private var reloaded = ""
    @ObservationIgnored private var returning: (video: String, time: Double, inSong: Double, plays: Bool, volume: Double, repeats: RepeatMode)?
    @ObservationIgnored private var trimmed: Set<String> = []
    @ObservationIgnored private var fetching: Set<String> = []
    private let coverStore = CoverStore()
    @ObservationIgnored private var searched = ""
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// The length used to look for the lyrics.
    @ObservationIgnored private(set) var timed = 0.0
    /// How the song fits its clip, and the lyrics found for it.
    @ObservationIgnored private var under: SongMap?
    @ObservationIgnored private var sheet: LyricsService.Found?
    @ObservationIgnored private var fitted = ""
    @ObservationIgnored private var fitting: Task<Void, Never>?
    private var songLength: Double { under?.length ?? duration }

    init(engine: WebEngine?, preferences: Preferences) {
        self.preferences = preferences
        self.engine = engine
        engine?.onState = { [weak self] in self?.receive($0) }
        engine?.onShelves = { [weak self] in self?.receive(shelves: $0, more: $1) }
        engine?.onPage = { [weak self] in self?.receive(page: $1, for: $0) }
        engine?.onMore = { [weak self] in self?.receive(more: $1, toLast: $2, for: $0) }
        engine?.onQueue = { [weak self] in self?.receive(queue: $0) }
        engine?.onPlaced = { [weak self] in self?.adPlaced = true }
        engine?.onStill = { [weak self] in self?.still = $0 }
        engine?.onComing = { [weak self] in self?.expect($0) }
        engine?.onMoves = { [weak self] in self?.clipMoves() }
        engine?.onSkip = { [weak self] forward in forward ? self?.next() : self?.previous() }
        engine?.onStuck = { [weak self] in self?.unstick() }
        engine?.onRefused = { [weak self] in self?.refuse($0, account: $1, why: $2) }
        engine?.onSettled = { [weak self] in self?.clipReturns += 1 }
        engine?.onAuto = { [weak self] in self?.pickedLines = 0 }
        engine?.onLight = { [weak self] in self?.onLight($0) }
        engine?.onReload = { [weak self] in self?.ready = false }
        engine?.onAccount = { [weak self] in self?.pageReady(); self?.signedIn = $0; if !$0 { self?.avatar = nil }; self?.loadAvatar($1); self?.loadGenres() }
        engine?.onLogin = { [weak self] _ in self?.signIn() }
        if engine != nil, let last = LastVisit.load() { open(with: last) }
        Task { [weak self] in   // between two messages from the page, the time is worked out here
            while let self {
                self.tick()
                // Often only while a line lights up on screen.
                let fine = self.visible && self.lineIndex != nil && (self.mode == .lyrics || self.mode == .video)
                try? await Task.sleep(for: .milliseconds(fine ? 33 : 250))
            }
        }
    }

    func open(with last: LastVisit) {
        (shelves, moreShelves, old, signedIn) = (last.shelves, false, true, last.signedIn)
        loadAvatar(last.avatar)
    }
    func receive(shelves new: [CatalogSection], more: Bool) {
        (moreShelves, answered) = (more, true)
        if old { fresh = new } else { withAnimation(.smooth(duration: 0.35)) { put(new) } }
        remember()
    }
    /// The new shelves take the place of the old ones.
    func renew() { if let new = fresh { (fresh, old) = (nil, moreShelves); put(new) } }
    /// While more are coming, the ones after them stay.
    private func put(_ new: [CatalogSection]) { shelves = moreShelves ? new + shelves.dropFirst(new.count) : new }
    /// For the next launch.
    private func remember() {
        guard engine != nil, answered, !moreShelves, !stale else { return }
        let last = LastVisit(shelves: fresh ?? shelves, signedIn: signedIn == true, avatar: avatarURL)
        Task { await last.save() }
    }

    private func tick() {
        guard isPlaying else { return }
        let t = min(anchor.time + Date.now.timeIntervalSince(anchor.date) * anchor.rate, duration > 0 ? duration : .infinity)
        if visible || abs(t - elapsed) > 1 { setTime(t) }
    }
    private func setTime(_ t: Double) {
        elapsed = t
        if abs(t - position) >= 0.5 { position = t }
        let i = Self.line(at: t, in: lyrics, now: lineIndex)
        if i != lineIndex { lineIndex = i }
    }
    /// A small correction of the time does not bring the last line back.
    nonisolated static func line(at time: Double, in lyrics: [LyricLine], now: Int?) -> Int? {
        let i = lyrics.lastIndex { $0.start <= time }
        if let now, lyrics.indices.contains(now), (i ?? -1) == now - 1, lyrics[now].start - time < 0.4 { return now }
        return i
    }
    private func setAnchor(_ t: Double, rate: Double = 1) { anchor = (t, .now, rate); position = t; setTime(t); listen() }

    /// The song should play, but its sound takes longer than usual.
    private(set) var waits = false
    @ObservationIgnored private var silence: Task<Void, Never>?
    /// After this long without a sound, Petunia says so.
    @ObservationIgnored var patience = Duration.seconds(15)
    private func listen() {
        let silent = isPlaying && !isAd && anchor.rate == 0
        guard silent != (silence != nil) else { return }
        silence?.cancel(); silence = nil
        guard silent else {
            if waits { waits = false }
            if trouble == .silence { trouble = nil }
            return
        }
        silence = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { waits = true }
            try? await Task.sleep(for: patience, clock: .suspending)   // the time that the Mac sleeps does not count
            if !Task.isCancelled { hush() }
        }
    }

    /// Shows the name and the cover of the song right away, before the page does. `whole` is false for a mix, which may begin with another song.
    func expect(_ next: PageState.Next, whole: Bool = true) {
        let before = heard ?? PageState()   // the first song has nothing before it and takes longer
        guard !next.title.isEmpty, next.title != before.title || next.artist != before.artist else { return }
        if isAd { cut = (before.next?.title ?? "", next); return receive(before) }   // it comes after the ad
        together {
            leaveCard()
            coming = (next, whole, before.title, before.artist, .now + (heard == nil ? 12 : 6))
            early = true
            receive(before)
            if !next.clip { found(clip: false) }   // the list says so, and the cover does not have to wait for the song
        }
    }
    /// A song started from its card in Discover. The card itself flies to the place of the cover.
    func launch(_ item: CatalogItem, _ colors: Palette) {
        together(Self.sheet) {
            if hasTrack, !isAd, item.art == artURL, item.title == title || !item.video.isEmpty && item.video == videoID {
                if !isPlaying { toggle() }
            } else {
                art = ImageLoader.nearest(item.art, .large).map { .image($0) } ?? .empty   // never the cover of the last song
                palette = colors
                begin(item)
                expect(.init(title: item.title, artist: item.artist.isEmpty ? item.subtitle.components(separatedBy: " • ")[0] : item.artist, art: item.art, video: item.video), whole: !item.video.isEmpty)
                if coming == nil { kept = (item.art, videoID, title); artURL = item.art; loadArt(item.art) }
            }
            carded = true
            mode = .lyrics
        }
    }
    /// The song was started from its card and is still there, so the player does not show its cover too.
    private(set) var carded = false
    /// Another card, screen or song: from now on the song is shown in the player.
    func leaveCard() { if carded { animated(.spring(duration: 0.55, bounce: 0.22)) { carded = false } } }
    private func clipLeaves() {
        slow?.cancel()
        slow = Task {
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled, mode == .video else { return }
            if pictured, anchor.rate > 0, coming == nil { sharpens = false } else { withAnimation(.smooth(duration: 0.3)) { clipLate = true } }
        }
    }
    private func clipMoves() { slow?.cancel(); if clipLate || sharpens { animated(.smooth(duration: 0.3)) { (clipLate, sharpens) = (false, false) } } }

    /// Everything that changes with a song is drawn together. Animations of their own would draw the whole screen once for each change.
    @ObservationIgnored private var shared: Animation?
    private func together(_ a: Animation = .smooth(duration: 0.5), _ changes: () -> Void) {
        guard shared == nil else { return changes() }
        shared = a; defer { shared = nil }
        withAnimation(a, changes)
    }
    private func animated(_ own: Animation, _ change: () -> Void) { withAnimation(shared ?? own, change) }

    func receive(_ incoming: PageState) {
        guard !stale else { return }
        let last = heard
        heard = incoming
        if coming == nil, let last, last.title == incoming.title, last.video == incoming.video, last.ad == incoming.ad { take(incoming) } else { together { take(incoming) } }
    }
    private func take(_ incoming: PageState) {
        var s = incoming
        if let c = coming {
            if s.ad || .now > c.until || s.title != c.title || s.artist != c.artist {
                (coming, starting) = (nil, false)
                let came = s.title.localizedCaseInsensitiveContains(c.song.title) || c.song.title.localizedCaseInsensitiveContains(s.title)
                if c.whole, .now < c.until, s.ad || came { kept = (c.song.art, s.ad ? "" : s.video, s.ad ? c.song.title : s.title) }
                if s.ad { cut = (c.title, c.song) }
            }
            else { (s.title, s.artist, s.art, s.time, s.duration, s.rate, s.paused, s.liked) = (c.song.title, c.song.artist, c.song.art, 0, 0, 0, false, false) }   // its time waits until it starts
        }
        if s.ad { sponsor = s.title } else if s.title == sponsor { (s.title, s.artist, s.art) = (title, artist, artURL) } else { sponsor = nil }
        // When an ad comes first, the page still names the old song for a while.
        if !s.ad { cut = nil } else if let cut, s.next == nil || s.next?.title == cut.old { s.next = cut.song }
        receiving = true; defer { receiving = false }
        if s.ad != isAd { if s.ad { adPlaced = false }; animated(.smooth(duration: 0.5)) { isAd = s.ad; settling = !s.ad && preferences.lyrics }; trackKey = ""; scrub = nil }
        if s.ad {   // an ad has no song name, so we show the song that comes after it
            (s.title, s.artist, s.art) = s.next.map { ($0.title, $0.artist, $0.art) } ?? (title.isEmpty ? "Starting soon" : title, artist, artURL)
        }
        if coming == nil {
            if let k = kept, !k.art.isEmpty, k.title == s.title || !s.ad && !k.video.isEmpty && k.video == s.video { s.art = k.art }
            else { kept = (s.art, s.ad || s.video != videoID && s.title == title ? "" : s.video, s.title) }   // the ID of the next song comes before its name
        }
        comeBack(&s)
        // Changes only what is new, or everything would be drawn again every second.
        if isPlaying == s.paused { isPlaying = !s.paused }
        if liked != s.liked { liked = s.liked }
        if repeats != s.repeats { repeats = s.repeats }
        if !s.ad, coming?.song.clip != false { look(at: s) }
        if !s.ad { trim(s) }
        if videoID != s.video, !s.ad {
            animated(Self.turn) { videoID = s.video; picked = "" }
            early = true
            prepare()
            if queueWaits { engine?.send("queue") }
        }
        if !s.lines.isEmpty, videoLines != s.lines { videoLines = s.lines }
        if !s.ad, shownLines != s.shown { shownLines = s.shown }
        pictured = s.aspect > 0
        if !starting, s.origin.count == 2 { origin = s.origin }
        if !s.ad, let id = s.origin.first, listed != id { listed = id }
        if s.aspect > 0, !s.ad, abs(videoAspect - s.aspect) > 0.01 { animated(.smooth) { videoAspect = s.aspect } }
        if abs(volume - s.volume) > 0.005 { volume = s.volume }
        if s.duration == 0, s.title + "\n" + s.artist == trackKey { s.duration = duration }   // while a clip loads again, its length is not known
        // The length changes together with the time, or the bar would show the wrong place for a moment.
        if duration != s.duration { duration = s.duration }
        if s.time < 1.5, elapsed > 3, s.title + "\n" + s.artist == trackKey { lap += 1 }
        if s.ad || s.title + "\n" + s.artist != trackKey { sought = nil }
        if let time = reached(s.time) { s.time = time } else if let sought { (s.time, s.rate) = (sought.time, 0) }
        // Very small corrections would make the text shake.
        if s.paused || abs(elapsed - s.time) > 0.15 || anchor.rate != s.rate { setAnchor(s.time, rate: s.rate) }

        let key = s.title + "\n" + s.artist
        if key != trackKey {
            trackKey = key; title = s.title; artist = s.artist; lap += 1
            if !s.paused, trouble != nil { trouble = nil }
            if coming == nil { starting = false }
            setAnchor(s.time, rate: s.rate)
            loadLyrics(skip: s.ad || coming.map { !$0.whole || $0.song.artist.isEmpty } == true)   // the name alone could find the lyrics of another song
        }
        if !s.ad, coming == nil, under != s.under || fitted != s.video && s.duration > 0 { (under, fitted) = (s.under, s.video); fitLyrics() }
        // The length has changed, so the lyrics may belong to another recording.
        if !s.ad, coming == nil, timed > 0, songLength > 0, abs(songLength - timed) > 2 { loadLyrics(skip: false) }
        if s.art != artURL { artURL = s.art; leaveCard(); loadArt(s.art) }
        if clipLate, !awaitsClip, coming == nil, pictured, s.paused || s.time > 0.3 { clipMoves() }
        if early, !s.ad, coming == nil, s.aspect > 0 && (s.paused || s.rate > 0) || s.time > (s.paused ? 0 : 2) { early = false }
        listen()
    }

    /// Many songs have a still picture in the place of a clip. They get no Video button.
    private func look(at s: PageState) {
        if s.paired { return found(clip: true) }   // this picture may belong to the song, not to its clip
        if returned > .now, s.title == reloaded { return }   // a page that has just loaded does not know yet if there is a clip
        if !s.hasVideo { if !s.unsure || s.time > 4 { found(clip: false) }; return }
        if let moves = clips[s.video] { return found(clip: moves) }
        guard !s.board.isEmpty else { if s.video.isEmpty || s.time > 3 { found(clip: true) }; return }
        guard s.video != looking else { return }
        looking = s.video
        Task {
            let moves = await ImageLoader.data(s.board, .row).map(Self.moves) ?? true
            clips[s.video] = moves
            if videoID == s.video, !isAd { found(clip: moves) }
        }
    }
    /// Finds the black bars inside a clip, so the page can leave them out.
    private func trim(_ s: PageState) {
        guard s.sheets.count > 2, let w = Int(s.sheets[0]), let h = Int(s.sheets[1]), trimmed.insert(s.video).inserted else { return }
        Task {
            var sheets: [Data] = []
            for a in s.sheets.dropFirst(2) { if let d = await ImageLoader.data(a, .row) { sheets.append(d) } }
            let bars = await Self.bars(sheets, frame: (w, h))
            if bars != .zero { engine?.send("cut", s.video, "\(bars.height) \(bars.width)") }
        }
    }
    /// How much of the picture is black on each side during the whole clip. Bars always come in pairs.
    @concurrent nonisolated static func bars(_ sheets: [Data], frame: (w: Int, h: Int)) async -> CGSize {
        let (w, h) = frame
        guard w > 40, h > 40 else { return .zero }
        var lit = (rows: Array(repeating: 0, count: h), columns: Array(repeating: 0, count: w)), frames = 0
        for sheet in sheets {
            guard let source = CGImageSourceCreateWithData(sheet as CFData, nil), let i = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            let px = i.gray(i.width, i.height)
            for top in stride(from: 0, through: i.height - h, by: h) { for left in stride(from: 0, through: i.width - w, by: w) {
                var bright = (rows: Array(repeating: 0, count: h), columns: Array(repeating: 0, count: w))
                for y in 0..<h { for x in 0..<w where px[(top + y) * i.width + left + x] > 32 { bright.rows[y] += 1; bright.columns[x] += 1 } }
                for y in 0..<h where bright.rows[y] > w / 50 { lit.rows[y] += 1 }   // fewer than this is only noise from a small picture
                for x in 0..<w where bright.columns[x] > h / 50 { lit.columns[x] += 1 }
                frames += 1
            } }
        }
        func bar(_ lit: [Int], most: Double) -> Double {
            let edge = max(2, lit.count / 50)   // some clips have a bright line at the very edge
            let black = { (n: Int, line: Int) in n < edge || line * 20 <= frames }   // a title may sometimes cover the bars
            let one = lit.enumerated().prefix { black($0, $1) }.count, other = lit.reversed().enumerated().prefix { black($0, $1) }.count, n = min(one, other)
            guard n > edge, abs(one - other) <= max(2, lit.count / 40), Double(n) < Double(lit.count) * most else { return 0 }
            return (Double(n) + 0.5) / Double(lit.count)   // half a line more, where black meets the picture
        }
        return frames == 0 ? .zero : CGSize(width: bar(lit.columns, most: 0.4), height: bar(lit.rows, most: 0.3))
    }
    private func found(clip: Bool) {
        clipKnown = true
        guard hasVideo != clip || !clip && mode == .video else { return }
        animated(.smooth) {
            hasVideo = clip
            if !clip, mode == .video { mode = .lyrics }
        }
    }
    /// Whether anything moves in a sheet of ten by ten frames.
    nonisolated static func moves(_ sheet: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(sheet as CFData, nil), let i = CGImageSourceCreateImageAtIndex(source, 0, nil), i.width >= 100, i.height >= 100 else { return true }
        let (w, h) = (i.width, i.height), (fw, fh) = (w / 10, h / 10)
        let px = i.gray(w, h)
        func change(_ a: Int, _ b: Int) -> Int {
            func at(_ n: Int, _ x: Int, _ y: Int) -> Int { Int(px[((n / 10) * fh + y) * w + (n % 10) * fw + x]) }
            return (0..<fw * fh).count { abs(at(a, $0 % fw, $0 / fw) - at(b, $0 % fw, $0 / fw)) > 24 }
        }
        return (1..<100).count { change($0 - 1, $0) > fw * fh / 250 } > 20   // even a still picture has around ten changes, at the ends of the rows
    }

    private func loadLyrics(skip: Bool) {
        loading?.cancel(); fitting?.cancel(); lyrics = []; lineIndex = nil; timed = 0; sheet = nil
        guard preferences.lyrics else { lyricsState = .idle; return found(false) }
        guard !skip else { lyricsState = .idle; return }
        lyricsState = .loading
        let (t, a, key) = (title, artist, trackKey)
        loading = Task {
            // The length sometimes comes a little after the title.
            for _ in 0..<20 where songLength <= 0 { try? await Task.sleep(for: .milliseconds(150)) }
            timed = songLength
            let all = await LyricsService.find(title: t, artist: a, length: timed)
            guard !Task.isCancelled, key == trackKey else { return }
            sheet = all
            if all == nil { lyricsState = .idle; found(false) } else { fitLyrics() }
        }
    }
    /// Fits the lyrics to what is playing, and again when the song and its clip change places.
    private func fitLyrics() {
        guard let sheet else { return }
        fitting?.cancel()
        let (length, map, video, key) = (timed, under, videoID, trackKey), clip = map != nil || hasVideo && pictured
        fitting = Task {
            let captions = clip ? await engine?.captions(of: video) : nil
            let r = await Task.detached { sheet.fit(length, map: map, clip: clip, captions: captions) }.value
            guard !Task.isCancelled, key == trackKey else { return }
            switch r {
            case .synced(let l): lyrics = l; lyricsState = .synced; setTime(elapsed); found(true, synced: true)
            case .plain(let p): lyrics = []; lineIndex = nil; lyricsState = .plain(p); found(true)
            case .instrumental: lyricsState = .instrumental; found(false)
            case .none: lyricsState = .missing; found(false)
            }
        }
    }

    func found(_ lyrics: Bool, synced: Bool = false) {
        if hasLyrics != lyrics || hasSynced != synced || settling { animated(.smooth(duration: 0.6)) { (hasLyrics, hasSynced, settling) = (lyrics, synced, false) } }
    }

    func applyPreferences() {
        withAnimation(.smooth) { if mode == .video, !preferences.video { mode = .lyrics } }
        if hasTrack { loadLyrics(skip: isAd) }
        askQuality()
    }

    private func loadAvatar(_ url: String) {
        guard !url.isEmpty else { return }
        avatarURL = url
        remember()   // it can come after the shelves
        Task {
            let picture = await ImageLoader.load(url, .row)
            if signedIn == true { avatar = picture }
        }
    }

    private func loadArt(_ url: String) {
        // It changes together with the name. A small copy from a list is better than the cover of the last song.
        let small = ImageLoader.nearest(url, .large)
        if let small { art = .image(small) }   // the covers fade by themselves. An animation here would draw everything twice
        Task {
            if let small { await show(small, of: url) }
            if let i = await ImageLoader.load(url, .large) { if i !== small { await show(i, of: url) } }
            else if small == nil, url == artURL { art = .empty; withAnimation(.recolor) { palette = .idle } }
        }
    }
    private func show(_ i: NSImage, of url: String) async {
        if url == artURL, art != .image(i) { art = .image(i) }
        let p = await Palette.of(i)
        if url == artURL { withAnimation(.recolor) { palette = p } }
    }
    /// The cover of the next song is loaded early, so it is there when you press Next.
    private func prepare() {
        guard engine != nil, let now = queue.firstIndex(where: { $0.id == inQueue }), now + 1 < queue.count else { return }
        let next = queue[now + 1].item.art
        Task { await ImageLoader.load(next, .large) }
    }

    private func modeChanged(from old: Mode) {
        if !old.isStage { catalog = old; lyricsShown = false }
        if !mode.isStage, mode != .discover { leaveCard() }
        parting?.cancel()
        guard old == .video else {
            if mode == .video, !pictured { awaitsClip = true; clipLeaves() }
            return showClip()
        }
        guard !minimized else { return leaveClip() }
        parting = Task {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { leaveClip() }
        }
    }
    /// The card of the ad moves with the screen and shows again once its picture is there.
    func placeAd() { adPlaced = false; engine?.send("place") }
    func clearAd() { engine?.send("cleared") }
    func pickQuality(_ lines: Int) { pickedLines = lines; if mode == .video, hasTrack, !isAd { sharpens = true; clipLeaves() }; askQuality() }
    /// 0 is Auto. 1 is the lowest, for when the clip is never on screen.
    private func askQuality() { engine?.send("quality", preferences.video ? pickedLines : 1) }
    func light(_ on: Bool) { lit = on; engine?.send("light", on) }
    private func leaveClip() { showClip(); if pickedLines != 0 { pickQuality(0) } }
    private func showClip() { engine?.send("mode", mode == .video && !minimized ? "video" : "") }

    /// A song that is stuck only asks for its data again. If that does not help, or you press again, the whole page loads. Not during an ad, because that would hide it.
    func reload() {
        guard let engine, !isAd else { return }
        let first = waking == nil
        waking?.cancel(); waking = nil
        guard first, ready, hasTrack, isPlaying, anchor.rate == 0 else { return loadPage() }
        engine.send("wake", coming?.song.video ?? "")
        waking = Task {
            let end = ContinuousClock.now + .seconds(3)
            while isPlaying, anchor.rate == 0, ContinuousClock.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            waking = nil
            if isPlaying, anchor.rate == 0, !isAd { loadPage() }
        }
    }
    @ObservationIgnored private var waking: Task<Void, Never>?
    /// The page opens again and goes on from the same second.
    private func loadPage() {
        guard let engine, !isAd else { return }
        let next = coming?.song.video ?? "", song = next.isEmpty ? origin.first ?? videoID : next, list = origin.last ?? ""
        stale = true; ready = false; coming = nil; silence?.cancel(); silence = nil
        for e in entries where e.page == nil { visit(e) }
        guard !(song + list).isEmpty, !shelves.isEmpty else { opened = shelves.isEmpty ? false : opened; return engine.start() }
        returning = (next.isEmpty ? videoID : next, elapsed, under?.song(at: elapsed) ?? elapsed, isPlaying, volume, repeats); (returned, reloaded) = (.now + .seconds(10), title)
        setAnchor(elapsed, rate: 0)
        if mode == .video { (pictured, awaitsClip, reloads) = (false, true, reloads + 1); slow?.cancel(); withAnimation(.smooth(duration: 0.3)) { clipLate = true } }
        waiting.removeAll { $0.name == "start" }   // the page opens with it
        engine.open(song, in: list)
    }
    /// Reloads when the clip does not start. Only once for each song.
    private func unstick() {
        guard mode == .video, unstuck != videoID else { return }
        unstuck = videoID
        loadPage()
    }
    /// Puts the song back where it was before the reload.
    private func comeBack(_ s: inout PageState) {
        guard let r = returning, !s.ad else { return }
        returning = nil
        guard s.title == title || s.video == r.video else { return }
        if r.time > 3 { seek(s.video == r.video ? r.time : r.inSong) }   // the song can come back before the clip
        s.volume = r.volume; engine?.send("volume", r.volume)
        if s.repeats != r.repeats { s.repeats = r.repeats; engine?.send("repeat", r.repeats.rawValue) }
        if r.plays == s.paused { engine?.send(r.plays ? "play" : "pause"); s.paused = !r.plays }
    }
    func signIn() {
        present(LoginSession.address)
    }
    func reviewConsent() { if needsConsent, let u = engine?.page.url { present(u) } }
    private func present(_ url: URL) {
        guard login == nil else { return }
        login = engine?.loginSession(url) { [weak self] in
            guard let self else { return }
            login = nil; reset(); engine?.start()
            withAnimation(.smooth) { mode = .discover }
        }
    }
    func signOut() {
        reset(); mode = .discover
        coverStore.clear(); ImageLoader.clear(); LastVisit.clear(); genreCovers = [:]
        URLCache.shared.removeAllCachedResponses()   // the lyrics it has looked for
        Task { await engine?.signOut() }
    }
    private func reset() {
        stale = true; ready = false; waiting = []; starting = false; arrivals += 1
        if mode.isStage { mode = .discover }
        loading?.cancel()
        (title, artist, trackKey, artURL, videoID, listed, searched, origin) = ("", "", "", "", "", "", "", [])
        (duration, elapsed, position, isPlaying, isAd, hasVideo) = (0, 0, 0, false, false, false)
        (stacks, results, genres, profile, libraryTab, libraryPages, queue, showQueue, hasLyrics, hasSynced) = ([:], nil, nil, nil, .all, [:], [], false, false, false)
        (searching, fresh, answered, old, avatarURL) = (nil, nil, false, false, ""); shelves = []; moreShelves = true; opened = false; clipKnown = false; kept = nil; carded = false; lyrics = []; lyricsState = .idle; signedIn = nil; avatar = nil; art = .empty; palette = .idle
        listen()
    }

    func toggle() {
        isPlaying.toggle(); setAnchor(elapsed, rate: engine == nil ? 1 : 0)   // the time waits for the sound
        engine?.send(isPlaying ? "play" : "pause")
    }
    @ObservationIgnored private var skipped: ContinuousClock.Instant?
    /// One skip each second, no matter how fast you press.
    private func maySkip() -> Bool {
        if let skipped, .now - skipped < .seconds(1) { return false }
        skipped = .now
        return true
    }
    func next() {
        guard !isAd, maySkip() else { return }
        engine == nil ? setAnchor(0) : engine!.send("next"); clipLeaves()
    }
    func previous() {
        guard !isAd, elapsed >= 2.5 || maySkip() else { return }   // later than this, it only goes back to the start of the song
        engine == nil ? setAnchor(0) : engine!.send("previous"); clipLeaves()
    }
    func seek(_ t: Double) {
        guard !isAd else { return }
        sought = (t, .now + .seconds(4), false)
        setAnchor(t, rate: 0)
        engine?.send("seek", t)
    }
    /// Where a long jump on the bar goes. The words get ready for it first, so that they can scroll there.
    private(set) var aim: Double?
    func jump(to t: Double) {
        guard mode == .lyrics, lyricsShown, !lyrics.isEmpty else { scrub = nil; return seek(t) }
        aim = t
        Task { try? await Task.sleep(for: .milliseconds(24)); (aim, scrub) = (nil, nil); seek(t) }
    }
    /// After a jump, the page still sends the old time for a moment. This keeps the lyrics from going back.
    private func reached(_ time: Double) -> Double? {
        guard let s = sought else { return time }
        if abs(time - s.time) < 1 { sought?.reached = true; return max(time, s.time) }
        if !s.reached, .now < s.until { return nil }
        sought = nil
        return time
    }
    func like() { liked.toggle(); likes += 1; engine?.send("like") }
    private(set) var likes = 0
    /// From the click until the new order is here.
    private(set) var shuffles = false
    func shuffle() {
        shuffles = true
        engine?.send("shuffle")
        Task { try? await Task.sleep(for: .seconds(1.5)); refreshQueue(); shuffles = false }
    }
    func toggleRepeat() { repeats = repeats.next; engine?.send("repeat") }

    func start(_ endpoint: String) { guard !endpoint.isEmpty else { return }
        starting = true; starts += 1; awaitQueue()
        origin = Self.origin(of: endpoint)
        mark("")
        ask("start", endpoint)
        Task { [starts] in
            try? await Task.sleep(for: patience, clock: .suspending)
            if starts == self.starts, starting, silence == nil { hush() }
        }
    }
    @ObservationIgnored private var starts = 0
    /// The song and the list of a link.
    nonisolated static func origin(of endpoint: String) -> [String] {
        let link = (try? JSONSerialization.jsonObject(with: Data(endpoint.utf8))) as? [String: Any], to = (link?["watchEndpoint"] ?? link?["watchPlaylistEndpoint"]) as? [String: Any]
        return ["videoId", "playlistId"].map { to?[$0] as? String ?? "" }
    }
    /// Nothing comes from YouTube. While the last song still plays, there is nothing to say.
    private func hush() {
        (starting, early) = (false, false); mark("")
        if login == nil, !isPlaying || anchor.rate == 0 { trouble = .silence }
    }
    var trouble: Trouble?
    /// A song that YouTube does not play stays on screen, at rest.
    func refuse(_ video: String, account: Bool, why: String) {
        var s = heard ?? PageState()
        if let c = coming?.song { s = PageState(title: c.title, artist: c.artist, art: c.art, volume: volume, repeats: repeats, video: video) }
        (s.ad, s.paused, s.rate) = (false, true, 0)
        (stale, starting, early, coming, returning) = (false, false, false, nil, nil)
        mark(""); clipMoves(); receive(s)
        guard login == nil else { return }   // you are already signing in
        trouble = account && signedIn != true ? .account : .refused(why)
    }
    func retry() { isPlaying = true; loadPage() }   // the same song, on a new page
    private func begin(_ item: CatalogItem) { start(item.play); if !item.play.isEmpty { mark(item.video) } }
    /// A click on a row. The song that plays does not start again. It takes a pause, as in Up Next.
    func press(_ item: CatalogItem) {
        guard hasTrack, plays(item) else { return start(item) }
        if picked.isEmpty, !isAd { toggle() }
    }
    /// A song shows at once, before YouTube starts it. In an album, its cover and its artist are those of the page.
    func start(_ item: CatalogItem) {
        together {
            begin(item)
            guard !item.play.isEmpty, !item.video.isEmpty, item.open.isEmpty else { return }
            let album = item.art.isEmpty ? top?.header : nil
            expect(.init(title: item.title, artist: item.artist.isEmpty ? album?.by ?? "" : item.artist, art: album?.art ?? item.art, video: item.video))
        }
    }
    static let turn = Animation.spring(duration: 0.5, bounce: 0.16)
    /// The song just picked, so that its row answers right away.
    private(set) var picked = ""
    var current: String { picked.isEmpty ? videoID : picked }
    /// The ID that the lists have for the song. With Premium its clip can play, which has another one.
    private var listed = ""
    func plays(_ item: CatalogItem) -> Bool { !item.video.isEmpty && (item.video == current || picked.isEmpty && item.video == listed) }
    var inQueue: String? {
        let marked = queue.first(where: \.item.selected), same = queue.filter { $0.item.video == current && !current.isEmpty }
        if isAd, picked.isEmpty, let marked { return marked.id }   // the song that comes after the ad
        return (same.first(where: \.item.selected) ?? same.first ?? marked)?.id
    }
    /// A song that YouTube moves gets a new identity, so it fades out and in. If it slid, its name would pass over the others.
    struct QueueRow: Identifiable, Equatable {
        let song: String, moved: Int, item: CatalogItem
        var id: String { moved == 0 ? song : "\(song), \(moved)" }
    }
    private(set) var queue: [QueueRow] = []
    @ObservationIgnored private var moves: [String: Int] = [:]
    private func rows(_ list: [CatalogItem]) -> [QueueRow] {
        var seen: [String: Int] = [:]
        return list.map { i in
            seen[i.video, default: 0] += 1
            let song = "\(i.video) \(seen[i.video]!)"
            return QueueRow(song: song, moved: moves[song] ?? 0, item: i)
        }
    }
    /// The songs that did not keep their place among the others.
    nonisolated static func strays(_ old: [String], _ new: [String]) -> Set<String> {
        let at = Dictionary(old.enumerated().map { ($1, $0) }) { first, _ in first }, both = new.filter { at[$0] != nil }
        var ends: [Int] = [], before = [Int?](repeating: nil, count: both.count)   // the longest run that is still in order
        for (n, song) in both.enumerated() {
            let i = ends.firstIndex { at[both[$0]]! >= at[song]! } ?? ends.count
            if i > 0 { before[n] = ends[i - 1] }
            if i == ends.count { ends.append(n) } else { ends[i] = n }
        }
        var strays = Set(both), last = ends.last
        while let n = last { strays.remove(both[n]); last = before[n] }
        return strays
    }
    private func change(to list: [CatalogItem]) {
        let new = rows(list), strays = Self.strays(queue.map(\.song), new.map(\.song))
        guard new != queue else { return }
        // After Shuffle every song has another place, so nobody slides.
        let place = Dictionary(queue.enumerated().map { ($1.song, $0) }) { first, _ in first }
        for (n, r) in new.enumerated() where strays.count > 3 ? place[r.song].map({ $0 != n }) == true : strays.contains(r.song) { moves[r.song, default: 0] += 1 }
        withAnimation(queue.isEmpty ? nil : Self.turn) { queue = rows(list); shuffles = false }
    }
    /// Another song was picked and the list after it is not known yet.
    private(set) var queueWaits = false
    @ObservationIgnored private var queuePatience: Task<Void, Never>?
    private func awaitQueue() {
        withAnimation(.smooth(duration: 0.25)) { queueWaits = true }
        queuePatience?.cancel()
        queuePatience = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.35)) { queueWaits = false }
            engine?.send("queue")
        }
    }
    func receive(queue new: [CatalogItem]) {
        // While the page loads again its list is empty. The one on screen stays until the new one is here.
        if hasTrack, new.count < min(queue.count, returned > .now ? 2 : 1) { return }
        defer { prepare() }
        guard queueWaits else { return change(to: new) }
        // The new list marks the song that was picked, even during an ad. Anything else is still the old list, or only its first song.
        guard new.count > 1, let now = new.firstIndex(where: \.selected), new[now].video == current || new[now].title == title else { return }
        moves = [:]
        let rows = rows(new)
        queuePatience?.cancel()
        queuePatience = Task {
            let covers = rows[now...].prefix(10).map(\.item.art).filter { !$0.isEmpty }, end = ContinuousClock.now + .seconds(0.6)
            for c in covers { Task { await ImageLoader.load(c, .row) } }
            while ContinuousClock.now < end, !Task.isCancelled, !covers.allSatisfy({ ImageLoader.ready($0, .row) != nil }) { try? await Task.sleep(for: .milliseconds(30)) }
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.35)) { queue = rows; queueWaits = false } }
        }
    }
    private func mark(_ video: String) { if picked != video { animated(Self.turn) { picked = video } } }
    var top: CatalogEntry? { stacks[mode]?.last }

    var link: URL? { isAd || videoID.isEmpty ? nil : WebEngine.home.appending(path: "watch").appending(queryItems: [.init(name: "v", value: videoID)]) }
    func canSave(_ item: CatalogItem) -> Bool { signedIn == true && !item.video.isEmpty }
    func saveSong() { saving = Saving(video: videoID, title: title) }
    func save(_ item: CatalogItem) { saving = Saving(video: item.video, title: item.title) }

    func open(_ item: CatalogItem) {
        guard !item.open.isEmpty else { return start(item) }
        leaveCard()
        let e = CatalogEntry(endpoint: item.open, title: item.title, origin: item)
        withAnimation(.smooth(duration: 0.35)) { stacks[mode, default: []].append(e) }
        visit(e)
    }
    func back() { withAnimation(.smooth(duration: 0.35)) { _ = stacks[mode]?.popLast() } }
    func reload(_ e: CatalogEntry) { visit(e) }

    /// Requests wait until the page is ready. Of the songs picked meanwhile, only the last one starts.
    private func ask(_ name: String, _ a: String, _ b: String? = nil) {
        if ready { engine?.send(name, a, b); return }
        waiting.removeAll { $0.name == "start" && name == "start" }
        waiting.append((name, a, b))
    }
    private func pageReady() {
        stale = false; ready = true
        askQuality(); light(lit); showClip()
        if volume < 1 { engine?.send("volume", volume) }   // set while the page was not there
        for w in waiting where w.name == "start" || entry(w.a) != nil { engine?.send(w.name, w.a, w.b) }   // not the ones that were asked again
        waiting = []
    }
    private func visit(_ e: CatalogEntry, _ address: String? = nil) {
        e.turn += 1; e.loading = true
        ask("visit", e.call, address ?? e.address)
        wait(for: e)
    }
    /// When the time is over, the list can ask again.
    private func wait(for e: CatalogEntry, _ seconds: Double = 15) {
        let call = e.call
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if e.call == call, e.loading { settle(e) }
        }
    }
    /// New results show up only now. If there was no answer, the page says so.
    private func settle(_ e: CatalogEntry) {
        e.loading = false
        if e === searching { (results, searching) = (e, nil) }
    }
    private var entries: [CatalogEntry] { [results, searching, genres, profile].compactMap { $0 } + Array(libraryPages.values) + stacks.values.flatMap { $0 } }
    private func entry(_ call: String) -> CatalogEntry? { entries.first { $0.call == call } }
    func receive(page: CatalogPage?, for call: String) {
        guard let e = entry(call) else { return }
        settle(e)
        guard var page else { return }
        page.remove(deleted)
        if let old = e.page {
            if old.begins(with: page) { return }   // keeps a list that was already loaded further
            if page.sort == nil, e.sorting != nil { (page.header, page.chips, page.shuffle, page.sort) = (old.header, old.chips, old.shuffle, old.sort) }   // a new order brings only the lists
        }
        if let title = e.sorting { page.sort?.title = title; e.sorting = nil }
        e.page = page
        if e === genres { loadCovers() }
    }
    func receive(more: CatalogPage?, toLast: Bool, for call: String) {
        guard let e = entry(call) else { return }
        guard var more, let page = e.page else { return wait(for: e, 3) }   // without a connection, the answer comes at once
        more.remove(deleted)
        if e.address.contains("searchEndpoint") { more.leaveOut(page) }
        e.page?.add(more, toLast: toLast)
        e.loading = false
    }

    func runSearch() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q != searched else { return }
        searched = q
        guard q.count > 1 else { return (results, searching) = (nil, nil) }
        let e = CatalogEntry(endpoint: Endpoint.search(q), title: q)
        searching = e; stacks[.search] = []
        visit(e)
    }
    func search() { withAnimation(.smooth) { mode = .search; stacks[.search] = [] }; searchFocus += 1 }
    func loadGenres() {
        if genres?.page != nil { return loadCovers() }
        guard results == nil else { return }
        let e = CatalogEntry(endpoint: Endpoint.genres, title: "Genres"); genres = e; visit(e)
    }
    /// Saved covers show at once. Missing ones are loaded early, and old ones are replaced in the background.
    private func loadCovers() {
        let all = genres?.page?.sections.flatMap(\.items) ?? [], missing = all.map(\.title).filter { genreCovers[$0] == nil }
        if !missing.isEmpty {
            Task {
                let saved = await GenreArt.saved(missing, in: coverStore)
                withAnimation(.smooth(duration: 0.3)) { genreCovers.merge(saved.mapValues(GenreArt.init)) { now, _ in now } }
            }
        }
        for genre in all {
            let title = genre.title
            guard let engine, coverStore.needsUpdate(title), fetching.insert(title).inserted else { continue }
            Task {
                defer { fetching.remove(title) }
                var found: [Data] = []
                for a in await engine.covers(of: genre.open) { if let d = await ImageLoader.data(a, .tile) { found.append(d) } }
                guard !found.isEmpty else { return }
                coverStore.save(found, for: title)
                if let art = await GenreArt.ready(found) { withAnimation(.smooth(duration: 0.4)) { genreCovers[title] = GenreArt(art) } }
            }
        }
    }
    func loadLibrary() {
        let e = libraryPages[libraryTab] ?? CatalogEntry(endpoint: Endpoint.browse(libraryTab.rawValue), title: libraryTab.title)
        libraryPages[libraryTab] = e
        visit(e)
    }
    func playlistsChanged() {
        for tab in [LibraryTab.playlists, .all] { if let e = libraryPages[tab] { visit(e) } }
    }
    struct Deletion: Equatable { let id, title: String }
    var deletion: Deletion?
    var deletionFailed = false
    /// YouTube may still show a deleted playlist for a while.
    @ObservationIgnored private var deleted: Set<String> = []
    func delete(_ d: Deletion) {
        Task {
            if await engine?.deletePlaylist(d.id) == true { forget(playlist: d.id) } else { deletionFailed = true }
        }
    }
    func forget(playlist id: String) {
        deleted.insert(id)
        withAnimation(.smooth(duration: 0.4)) {
            for m in stacks.keys { stacks[m]?.removeAll { $0.header?.own == id } }
            for e in entries { e.page?.remove(deleted) }
        }
    }
    func loadProfile() {
        let e = profile ?? CatalogEntry(endpoint: Endpoint.channel, title: Mode.profile.rawValue)
        profile = e
        visit(e)
    }
    func show(_ tab: LibraryTab) {
        let load = place == .library && tab != libraryTab
        turnPage(to: .library, tab)
        withAnimation(mode.isStage ? Self.sheet : .smooth(duration: 0.35)) {
            libraryTab = tab; mode = .library; stacks[.library] = []
            if load { loadLibrary() }   // in here, or the new page would be drawn twice
        }
    }
    @ObservationIgnored private(set) var forward = true
    private func turnPage(to mode: Mode, _ tab: LibraryTab) {
        func along(_ m: Mode, _ t: LibraryTab) -> Int { (m == .library ? 100 + (LibraryTab.bar.firstIndex(of: t.place) ?? 0) : [.profile: 0, .discover: 1, .search: 2, .settings: 200][m]) ?? 0 }
        forward = along(mode, tab) >= along(place, libraryTab)
    }
    /// A second press goes back: from the clip to the song, and from the song to the catalog.
    func look(_ at: Mode) { withAnimation(Self.sheet) { mode = mode != at ? at : at == .lyrics ? catalog : .lyrics } }
    func toggleLyrics() {
        withAnimation(mode.isStage ? .smooth(duration: 0.5) : Self.sheet) {
            if mode.isStage { lyricsShown.toggle() } else { mode = .lyrics; lyricsShown = true }
        }
    }
    func lower() { withAnimation(Self.sheet) { mode = catalog } }
    static let sheet = Animation.spring(duration: 0.55, bounce: 0.08)
    func go(_ to: Mode) { turnPage(to: to, libraryTab); withAnimation(mode.isStage ? Self.sheet : .smooth(duration: 0.35)) { if mode == to { stacks[to] = [] } else { mode = to } } }
    func refine(_ e: CatalogEntry, _ chip: CatalogPage.Chip) {
        guard !chip.selected else { return }
        e.filter = chip.open.isEmpty ? nil : chip.open
        visit(e)
    }
    func sort(_ e: CatalogEntry, by title: String) {
        guard let o = e.page?.sort?.options.first(where: { $0.title == title }) else { return }
        e.sorting = title
        visit(e, o.open)
    }
    func loadMore(_ e: CatalogEntry) {
        guard !e.loading, let next = e.page?.next.first else { return }
        e.turn += 1; e.loading = true   // a turn of its own, or the same songs could be added twice
        ask("more", e.call, next)
        wait(for: e)
    }

    func toggleQueue() { showQueue.toggle(); refreshQueue() }
    func refreshQueue() {
        if showQueue { engine?.send("queue") }
    }
    func playQueue(_ i: CatalogItem) {
        together {
            mark(i.video)
            expect(.init(title: i.title, artist: i.subtitle, art: i.art, video: i.video))
        }
        engine?.send("playQueue", i.id)
        Task { try? await Task.sleep(for: .seconds(1)); refreshQueue() }
    }
}
