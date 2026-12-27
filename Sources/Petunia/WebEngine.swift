import SwiftUI
import ImageIO
import VideoToolbox
import WebKit

enum RepeatMode: String, Sendable {
    case off = "NONE", all = "ALL", one = "ONE"
    var next: RepeatMode { self == .off ? .all : self == .all ? .one : .off }
}

struct PageState: Equatable {
    var title = "", artist = "", art = ""
    var time = 0.0, duration = 0.0, rate = 1.0, volume = 1.0
    var paused = true, ad = false, liked = false, hasVideo = false
    var repeats = RepeatMode.off
    var video = "", aspect = 0.0
    /// The song and the list to open after a reload.
    var origin: [String] = []
    /// Whether YouTube has both the song and its clip.
    var paired = false
    /// The page does not know yet if there is a clip.
    var unsure = false
    /// The address of an image with a hundred small frames of the clip.
    var board = ""
    /// The size of a frame on a larger image, then the addresses of a few of them.
    var sheets: [String] = []
    /// The qualities of the clip, best first, and the one on screen.
    var lines: [Int] = [], shown = 0
    var under: SongMap?
    var next: Next?
    struct Next: Equatable { var title, artist, art: String, clip = true, video = "" }
}

/// Only pages of YouTube and Google open here. Other links open in the browser.
struct Navigation: WebPage.NavigationDeciding {
    /// If you have a Safari web app for YouTube Music, macOS sends it links that come from another site, and the page here stops loading. This loads it again.
    let reload: @MainActor (URL) -> Bool
    /// "Sign in" on the page opens our own sheet, so the music does not stop.
    let login: @MainActor (URL) -> Void

    static func stays(_ url: URL) -> Bool {
        guard url.scheme == "https", let h = url.host() else { return url.scheme == "about" || url.scheme == "blob" }
        return h == "youtube.com" || h.hasSuffix(".youtube.com") || h == "google.com" || h.hasSuffix(".google.com") || h.wholeMatch(of: /(.+\.)?google\.(com\.)?[a-z]{2,3}/) != nil
    }
    mutating func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.target?.isMainFrame != false, url.host() == WebEngine.home.host(), reload(url) { return .cancel }
        if action.target?.isMainFrame != false, url.host() == "accounts.google.com" { login(url); return .cancel }
        if Self.stays(url) || action.target?.isMainFrame == false { return .allow }
        if action.navigationType == .linkActivated, url.scheme == "https" { NSWorkspace.shared.open(url) }
        return .cancel
    }
    mutating func decidePolicy(for response: WebPage.NavigationResponse) async -> WKNavigationResponsePolicy { .allow }
}

/// The hidden page of YouTube Music. It plays the music and gives us the catalog.
@MainActor final class WebEngine: NSObject, WKScriptMessageHandler {
    let page: WebPage
    var onState: (PageState) -> Void = { _ in }
    var onShelves: (_ shelves: [CatalogSection], _ more: Bool) -> Void = { _, _ in }
    var onPage: (String, CatalogPage?) -> Void = { _, _ in }
    var onMore: (_ id: String, CatalogPage?, _ toLast: Bool) -> Void = { _, _, _ in }
    var onPlaced: () -> Void = {}
    var onSettled: () -> Void = {}
    var onAuto: () -> Void = {}
    var onComing: (PageState.Next) -> Void = { _ in }
    var onMoves: () -> Void = {}
    var onSkip: (_ forward: Bool) -> Void = { _ in }
    /// The clip does not start.
    var onStuck: () -> Void = {}
    /// YouTube does not play this, or not without an account.
    var onRefused: (_ video: String, _ account: Bool, _ why: String) -> Void = { _, _, _ in }
    var onStill: (NSImage?) -> Void = { _ in }
    var onLight: ([UInt8]) -> Void = { _ in }
    var onQueue: ([CatalogItem]) -> Void = { _ in }
    var onAccount: (_ signedIn: Bool, _ avatar: String) -> Void = { _, _ in }
    var onLogin: (URL) -> Void = { _ in }
    /// The page is loading again and takes no commands until the next `account` message.
    var onReload: () -> Void = {}
    private let store: WKWebsiteDataStore
    private let agent: String
    static let home = URL(string: "https://music.youtube.com/")!

    private final class Relay: NSObject, WKScriptMessageHandler {   // so that WebKit does not keep the engine alive forever
        weak var target: WebEngine?
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
    }

    private final class Box { weak var engine: WebEngine? }
    private var own: URL?

    /// Returns true when the app loads the page itself.
    private func takeOver(_ url: URL) -> Bool {
        // `page.url` is already the new address, so the page we are on is the last one in the history.
        if own == url || page.backForwardList.currentItem?.url.host() == Self.home.host() { own = nil; return false }
        Task { load(url) }
        return true
    }
    private func load(_ url: URL) { own = url; onReload(); page.load(url) }

    init(store: WKWebsiteDataStore = .default()) {
        self.store = store
        let relay = Relay(), content = WKUserContentController()
        content.addUserScript(WKUserScript(source: Bridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        if #unavailable(macOS 27) { content.addUserScript(WKUserScript(source: Bridge.release, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)) }
        content.add(relay, contentWorld: .page, name: "petunia")
        var c = WebPage.Configuration()
        c.websiteDataStore = store
        c.userContentController = content
        // Without a version, YouTube Music says the browser is too old. We give the real version and the name of the app.
        let safari = Bundle(path: "/Applications/Safari.app")?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "26.0"
        agent = "Version/\(safari) Safari/605.1.15 Petunia/0.1"
        c.applicationNameForUserAgent = agent
        let box = Box()
        page = WebPage(configuration: c, navigationDecider: Navigation(reload: { box.engine?.takeOver($0) ?? false }, login: { box.engine?.onLogin($0) }))
        super.init()
        relay.target = self
        box.engine = self
    }

    func start() { load(Self.home) }
    func open(_ video: String, in list: String) {
        load(Self.home.appending(path: "watch").appending(queryItems: [("v", video), ("list", list)].filter { !$0.1.isEmpty }.map { .init(name: $0.0, value: $0.1) }))
    }

    func loginSession(_ url: URL, onFinish: @escaping @MainActor () -> Void) -> LoginSession {
        var c = WebPage.Configuration()
        c.websiteDataStore = store
        c.applicationNameForUserAgent = agent
        // macOS allows passkeys only in browsers approved by Apple. Without this, Google offers one and then fails.
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: "Object.defineProperty(window, 'PublicKeyCredential', { value: undefined });",
                                           injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        c.userContentController = content
        return LoginSession(url: url, configuration: c, onFinish: onFinish)
    }
    func signOut() async {
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        start()
    }

    func send(_ name: String, _ a: Any? = nil, _ b: Any? = nil) {
        Task {
            _ = try? await page.callJavaScript("return await window.__petunia?.(name, a, b)", arguments: ["name": name, "a": a ?? NSNull(), "b": b ?? NSNull()], contentWorld: .page)
        }
    }

    private func ask(_ name: String, _ a: String, _ b: String = "") async -> Any? {
        try? await page.callJavaScript("return await window.__petunia?.(name, a, b)", arguments: ["name": name, "a": a, "b": b], contentWorld: .page)
    }
    func covers(of genre: String) async -> [String] { await ask("covers", genre) as? [String] ?? [] }

    /// The playlists a song can be added to. `play` holds the ID of the playlist.
    func playlists(for video: String) async -> [CatalogItem] { decode(await ask("playlists", video)) ?? [] }
    enum Answer: String { case done, alreadyThere, failed }
    func save(_ video: String, in playlist: String, _ on: Bool) async -> Answer {
        let to = String(decoding: (try? JSONSerialization.data(withJSONObject: [playlist, on])) ?? Data(), as: UTF8.self)
        return (await ask("save", video, to) as? String).flatMap(Answer.init) ?? .failed
    }
    func createPlaylist(_ title: String, with video: String) async -> String { await ask("createPlaylist", title, video) as? String ?? "" }
    func captions(of video: String) async -> Captions? { (await ask("captions", video) as? String).flatMap { try? JSONDecoder().decode(Captions.self, from: Data($0.utf8)) } }
    func deletePlaylist(_ id: String) async -> Bool { await ask("deletePlaylist", id) as? Bool ?? false }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.securityOrigin.host == "music.youtube.com", let d = m.body as? [String: Any] else { return }
        func s(_ k: String, _ d: [String: Any]) -> String { d[k] as? String ?? "" }
        func n(_ k: String) -> Double { (d[k] as? NSNumber)?.doubleValue ?? 0 }
        func f(_ k: String) -> Bool { (d[k] as? NSNumber)?.boolValue ?? false }
        switch s("kind", d) {
        case "state":
            onState(PageState(title: s("title", d), artist: s("artist", d), art: s("art", d), time: n("time"), duration: n("duration"), rate: n("rate"),
                              volume: n("volume"), paused: f("paused"), ad: f("ad"), liked: f("liked"), hasVideo: f("hasVideo"), repeats: RepeatMode(rawValue: s("repeat", d)) ?? .off, video: s("video", d), aspect: n("aspect"), origin: d["origin"] as? [String] ?? [], paired: f("paired"), unsure: f("unsure"), board: s("board", d), sheets: d["sheets"] as? [String] ?? [], lines: (d["lines"] as? [NSNumber])?.map(\.intValue) ?? [], shown: Int(n("shown")),
                              under: (d["under"] as? [String: Any]).map { u in SongMap(length: (u["length"] as? NSNumber)?.doubleValue ?? 0, parts: (u["parts"] as? [[NSNumber]] ?? []).filter { $0.count == 3 }.map { .init(here: $0[0].doubleValue, there: $0[1].doubleValue, lasts: $0[2].doubleValue) }) },
                              next: (d["next"] as? [String: Any]).map { .init(title: s("title", $0), artist: s("artist", $0), art: s("art", $0)) }))
        case "placed": onPlaced()
        case "settled": onSettled()
        case "auto": onAuto()
        case "coming": onComing(.init(title: s("title", d), artist: s("artist", d), art: s("art", d), clip: f("clip"), video: s("video", d)))
        case "moves": onMoves()
        case "skip": onSkip(n("way") > 0)
        case "stuck": onStuck()
        case "refused": onRefused(s("video", d), f("account"), s("why", d))
        case "still": onStill(Data(base64Encoded: s("jpeg", d)).flatMap(NSImage.init(data:)))
        case "light": if let p = Data(base64Encoded: s("points", d)) { onLight([UInt8](p)) }
        case "account": onAccount(f("signedIn"), s("avatar", d))
        case "shelves": if let v: [CatalogSection] = decode(d["sections"]) { onShelves(v, f("more")) }
        case "page": onPage(s("id", d), decode(d["page"]))
        case "more": onMore(s("id", d), decode(d["page"]), f("same"))
        case "queue": if let v: [CatalogItem] = decode(d["items"]) { onQueue(v) }
        default: break
        }
    }
}

@MainActor private func decode<T: Decodable>(_ o: Any?) -> T? {
    guard let o, JSONSerialization.isValidJSONObject(o), let data = try? JSONSerialization.data(withJSONObject: o) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
}

enum ArtSize: Int, Sendable { case row = 160, tile = 240, card = 640, large = 1200 }   // the largest cover on screen has 903 pixels

/// Covers are kept in memory and on disk, up to 200 MB. Each place asks for the size it needs.
@MainActor enum ImageLoader {
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.totalCostLimit = 96 << 20; return c }()
    /// The covers that are still on screen when there is no more room for them above.
    private static let shown = NSMapTable<NSString, NSImage>.strongToWeakObjects()
    nonisolated private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 200 << 20, directory: .cachesDirectory.appending(path: "\(Bundle.main.bundleIdentifier ?? "Petunia")/Covers"))
        c.requestCachePolicy = .returnCacheDataElseLoad   // a new picture always has a new address
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()
    static func clear() { cache.removeAllObjects(); shown.removeAllObjects(); session.configuration.urlCache?.removeAllCachedResponses() }

    nonisolated static func candidates(_ address: String, _ size: ArtSize) -> [String] {
        if address.contains("googleusercontent.com") || address.contains("ggpht.com") {
            let n = size.rawValue
            let sized = address.replacing(/=w\d+(-c)?-h\d+/) { "=w\(n)\($0.1 ?? "")-h\(n)" }.replacing(/=s\d+/, with: "=s\(n)")
            return sized == address ? [address] : [sized, address]
        }
        // Clips come with a small picture. The large one is 1280×720, when it exists.
        if size.rawValue > 320, let m = address.firstMatch(of: /^https:\/\/i\d*\.ytimg\.com\/vi(?:_webp)?\/([\w-]{11})\//) {
            let base = "https://i.ytimg.com/vi/\(m.1)/"
            return (size == .card ? ["hq720.jpg"] : ["maxresdefault.jpg", "hq720.jpg"]).map { base + $0 } + [address]
        }
        return [address]
    }

    private static func key(_ address: String, _ size: ArtSize) -> String { "\(size.rawValue) \(address)" }
    private static var loading: [String: Task<NSImage?, Never>] = [:]
    static func ready(_ address: String, _ size: ArtSize) -> NSImage? {
        let key = key(address, size) as NSString
        return address.isEmpty ? nil : cache.object(forKey: key) ?? shown.object(forKey: key)
    }
    /// The picture in this size, or the largest copy that is in memory.
    static func nearest(_ address: String, _ size: ArtSize) -> NSImage? { ready(address, size) ?? [.large, .card, .tile, .row].lazy.compactMap { ready(address, $0) }.first }
    @discardableResult static func load(_ address: String, _ size: ArtSize) async -> NSImage? {
        if let i = ready(address, size) { return i }
        let key = key(address, size)
        if let task = loading[key] { return await task.value }
        let task = Task { () -> NSImage? in
            guard let data = await data(address, size), let p = await unpacked(data, size) else { return nil }
            let i = NSImage(cgImage: p, size: .zero)
            cache.setObject(i, forKey: key as NSString, cost: p.bytesPerRow * p.height); shown.setObject(i, forKey: key as NSString)
            return i
        }
        loading[key] = task
        defer { loading[key] = nil }
        return await task.value
    }
    /// Prepared away from the main thread, so nothing on screen has to wait.
    @concurrent nonisolated static func unpacked(_ data: Data, _ size: ArtSize) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = about[kCGImagePropertyPixelWidth] as? Double, let h = about[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else { return nil }
        let long = min(Double(size.rawValue) * max(w, h) / min(w, h), max(w, h))
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                               kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: long] as CFDictionary)
            .map { i in shared((size == .large ? cover(in: i) : nil).flatMap(i.cropping) ?? unbarred(i).flatMap(i.cropping) ?? i) }
    }
    /// The pictures of older clips are 4:3, with black bars above and below a wide clip. This finds what is between them.
    nonisolated static func unbarred(_ image: CGImage) -> CGRect? {
        guard abs(Double(image.width) / Double(image.height) - 4 / 3) < 0.02 else { return nil }
        let (w, h) = (64, 48), px = image.gray(w, h)   // each bar is an eighth of the height, so six rows here
        func black(_ rows: Range<Int>) -> Bool { rows.allSatisfy { y in (0..<w).allSatisfy { px[y * w + $0] < 24 } } }
        guard black(0..<5), black(43..<48), !black(6..<42) else { return nil }
        return CGRect(x: 0, y: Double(image.height) / 8, width: Double(image.width), height: Double(image.height) * 0.75).insetBy(dx: 0, dy: 1).integral
    }
    /// Some wide pictures are a square cover over a blurred copy of itself. This finds the cover.
    nonisolated static func cover(in image: CGImage) -> CGRect? {
        guard Double(image.width) > Double(image.height) * 1.6 else { return nil }
        let h = 180, w = image.width * h / image.height, middle = w / 2
        let px = image.gray(w, h)
        func step(_ x: Int, _ y: Int, _ x2: Int, _ y2: Int) -> Int { abs(Int(px[y * w + x]) - Int(px[y2 * w + x2])) }
        var best = (edge: 0.0, inset: 0)
        for d in 4...36 {   // the edges of the cover are sharp on all four sides
            let half = h / 2 - d, l = middle - half, r = middle + half - 1, t = d, b = h - 1 - d, n = Double(2 * half)
            let sides = [(t...b).reduce(0) { $0 + step(l + 1, $1, l - 2, $1) }, (t...b).reduce(0) { $0 + step(r - 1, $1, r + 2, $1) },
                         (l...r).reduce(0) { $0 + step($1, t + 1, $1, t - 2) }, (l...r).reduce(0) { $0 + step($1, b - 1, $1, b + 2) }]
            let edge = Double(sides.min()!) / n
            if edge > best.edge { best = (edge, d) }
        }
        guard best.edge > 24 else { return nil }
        var rough = 0, points = 0
        for y in 0..<h - 1 { for x in middle - h / 2..<middle + h / 2 where max(abs(x - middle), abs(y - h / 2)) > h / 2 - best.inset + 3 { rough += step(x, y, x + 1, y) + step(x, y, x, y + 1); points += 2 } }
        guard points > 0, Double(rough) / Double(points) < 3.3 else { return nil }
        let scale = Double(image.height) / Double(h), side = Double(h - 2 * best.inset - 2) * scale
        return CGRect(x: Double(image.width) / 2 - side / 2, y: Double(image.height) / 2 - side / 2, width: side, height: side).integral
    }
    /// A copy the screen can read directly. Otherwise Core Animation keeps a second one.
    nonisolated private static func shared(_ image: CGImage) -> CGImage {
        let solid = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo), info = (solid ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        var buffer: CVPixelBuffer?, copy: CGImage?
        CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        guard let buffer, let space = CGColorSpace(name: CGColorSpace.sRGB), CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return image }
        CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, space, .shouldPropagate)
        let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space, bitmapInfo: info)
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        c?.clear(whole); c?.draw(image, in: whole)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard c != nil, VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &copy) == noErr else { return image }
        return copy ?? image
    }
    nonisolated static func data(_ address: String, _ size: ArtSize) async -> Data? {
        for c in candidates(address, size) {
            guard let url = URL(string: c), url.scheme == "https" else { continue }
            for pause in [0, 0.5, 2] {   // a lost connection does not mean there is no picture
                try? await Task.sleep(for: .seconds(pause))
                guard let (data, r) = try? await session.data(from: url), let code = (r as? HTTPURLResponse)?.statusCode else { continue }
                if code == 200, !data.isEmpty { return data }
                if code < 500, code != 429 { break }
            }
        }
        return nil
    }
}

extension CGImage {
    /// The picture in shades of gray, one byte for each point. The drawing has to stay inside the closure, where the memory is still ours.
    nonisolated func gray(_ width: Int, _ height: Int) -> [UInt8] {
        var points = [UInt8](repeating: 0, count: width * height)
        points.withUnsafeMutableBytes {
            let c = CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            c?.interpolationQuality = .high
            c?.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return points
    }
}
