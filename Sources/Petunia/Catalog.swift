import SwiftUI

struct CatalogItem: Identifiable, Hashable, Codable, Sendable {
    var id: Int
    var title: String
    var subtitle: String = ""
    var art: String = ""
    var play: String = "", open: String = ""   // links that go back to the page exactly as they came
    var length: String = "", video: String = "", artist: String = ""
    /// Set only for playlists this account made and can delete.
    var own: String = ""
    var round = false, wide = false, selected = false
    var color: Double = 0
    /// For episodes: the start of the description, and how much was heard, in percent.
    var about: String = ""
    var played: Double = 0

    private enum Keys: String, CodingKey { case id, title, subtitle, art, play, open, length, video, artist, own, round, wide, selected, color, about, played }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        func s(_ k: Keys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
        func b(_ k: Keys) -> Bool { (try? c.decodeIfPresent(Bool.self, forKey: k)) ?? false }
        id = try c.decode(Int.self, forKey: .id)
        (title, subtitle, art, play, open, length, video, artist, own) = (s(.title), s(.subtitle), s(.art), s(.play), s(.open), s(.length), s(.video), s(.artist), s(.own))
        (round, wide, selected) = (b(.round), b(.wide), b(.selected))
        color = (try? c.decodeIfPresent(Double.self, forKey: .color)) ?? 0
        (about, played) = (s(.about), (try? c.decodeIfPresent(Double.self, forKey: .played)) ?? 0)
    }
    init(id: Int, title: String, art: String = "", round: Bool = false) { (self.id, self.title, self.art, self.round) = (id, title, art, round) }
    /// The song, or the page that it opens. The rest of an address is new in every answer.
    var key: String {
        guard video.isEmpty, let id = open.range(of: #""browseId":""#) else { return video }
        return String(open[id.upperBound...].prefix { $0 != "\"" })
    }
    /// The color comes as one ARGB number.
    var tint: Color? { color == 0 ? nil : RGB(hex: UInt32(truncatingIfNeeded: Int64(color)) & 0xFFFFFF).color }
}

struct CatalogSection: Identifiable, Hashable, Codable, Sendable {
    enum Style: String, Codable, Sendable { case top, tracks, episodes, cards, grid, buttons }
    var id: Int
    var title: String
    var style: Style
    var items: [CatalogItem]
    var people: Bool { style == .tracks && items.allSatisfy(\.round) }
}

struct CatalogPage: Hashable, Decodable, Sendable {
    struct Header: Hashable, Decodable, Sendable { var title = "", subtitle = "", about = "", art = "", play = "", own = "", by = ""; var artist = false }
    struct Chip: Identifiable, Hashable, Decodable, Sendable { var id: Int; var title: String; var selected: Bool; var open: String }
    struct Sort: Hashable, Decodable, Sendable {
        struct Option: Hashable, Decodable, Sendable { var title: String; var open: String }
        var title: String; var options: [Option]
    }
    var header: Header?
    var chips: [Chip] = []
    var sort: Sort?
    var shuffle: String?
    var sections: [CatalogSection] = []
    /// What to ask for next: first the rest of the last list, then more lists.
    var next: [String] = []
    mutating func add(_ more: CatalogPage, toLast: Bool) {
        next = more.next + next.dropFirst()
        if toLast, let last = sections.indices.last {
            for var i in more.sections.flatMap(\.items) { i.id = (sections[last].items.last?.id ?? -1) + 1; sections[last].items.append(i) }   // the same number twice would leave a hole in the grid
        } else {
            for var s in more.sections { s.id = sections.count; sections.append(s) }
        }
    }
    mutating func remove(_ playlists: Set<String>) { for s in sections.indices { sections[s].items.removeAll { playlists.contains($0.own) } } }
    /// For Search, which sends some results again. A playlist can really have a song twice.
    mutating func leaveOut(_ old: CatalogPage) {
        var seen = Set(old.sections.flatMap(\.items).map(\.key))
        for s in sections.indices { sections[s].items.removeAll { !$0.key.isEmpty && !seen.insert($0.key).inserted } }
        if sections.allSatisfy(\.items.isEmpty) { next = [] }   // nothing new comes any more
    }
    /// True when the first part of a page is still the same, so the rest does not have to be read again.
    func begins(with p: CatalogPage) -> Bool {
        func names(_ s: CatalogSection) -> [String] { s.items.map { "\($0.title) \($0.subtitle)" } }
        return !p.next.isEmpty && header?.title == p.header?.title && sort?.title == p.sort?.title && filters.map(\.title) == p.filters.map(\.title)
            && sections.count >= p.sections.count && zip(sections, p.sections).allSatisfy { $0.title == $1.title && names($0).starts(with: names($1)) }
    }
    /// YouTube has no way back from a filter, so there is always an All in front.
    var filters: [Chip] { chips.isEmpty ? [] : [Chip(id: -1, title: "All", selected: !chips.contains(where: \.selected), open: "")] + chips }
}

enum LibraryTab: String, CaseIterable, Identifiable {
    case all = "FEmusic_library_landing", playlists = "FEmusic_liked_playlists", songs = "FEmusic_liked_videos", albums = "FEmusic_liked_albums"
    case artists = "FEmusic_library_corpus_track_artists", subscriptions = "FEmusic_library_corpus_artists"
    var id: Self { self }
    var title: String { self == .all ? "Library" : "\(self)".capitalized }
    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .playlists: "music.note.list"
        case .songs: "music.note"
        case .albums: "square.stack"
        case .artists, .subscriptions: "music.mic"
        }
    }
    /// Subscriptions share a page with Artists.
    var place: LibraryTab { self == .subscriptions ? .artists : self }
    static let bar: [LibraryTab] = [.all, .playlists, .songs, .albums, .artists]
    var empty: EmptyNote {
        switch self {
        case .all: .init("Your library is empty", "What you save on YouTube Music shows up here.")
        case .playlists: .init("No playlists yet", "Make your first one with New Playlist.")
        case .songs, .albums: .init("No \(self) yet", "What you save on YouTube Music shows up here.")
        case .artists: .init("No artists yet", "They come from the songs in your library.")
        case .subscriptions: .init("No subscriptions yet", "The artists you subscribe to show up here.")
        }
    }
}

/// An open page. Its content stays here, so going back is instant.
@MainActor @Observable final class CatalogEntry: Identifiable {
    let id = UUID().uuidString
    let endpoint: String
    let title: String
    let origin: CatalogItem?
    var page: CatalogPage?
    /// Keeps the picture that was clicked, so it does not load again.
    var header: CatalogPage.Header? {
        var h = page?.header ?? origin.map { .init(title: $0.title, subtitle: $0.subtitle, art: $0.art, own: $0.own, artist: $0.round) }
        if let art = origin?.art, !art.isEmpty { h?.art = art }
        return h
    }
    var loading = true
    var filter: String?
    var address: String { filter ?? endpoint }
    @ObservationIgnored var sorting: String?
    /// How far down you were. Every filter and order has a place of its own.
    @ObservationIgnored var places: [String: Double] = [:]
    var spot: String { address + (page?.sort?.title ?? "") }
    /// Tells the latest answer from older ones.
    @ObservationIgnored var turn = 0
    var call: String { "\(id) \(turn)" }
    init(endpoint: String, title: String, origin: CatalogItem? = nil) { (self.endpoint, self.title, self.origin) = (endpoint, title, origin) }
}

enum Endpoint {
    static func search(_ q: String) -> String { json(["searchEndpoint": ["query": q]]) }
    static func browse(_ id: String) -> String { json(["browseEndpoint": ["browseId": id]]) }
    static let genres = browse("FEmusic_moods_and_genres")
    static let channel = "channel"   // the page finds the real address in the account menu
    private static func json(_ o: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o, options: .sortedKeys), as: UTF8.self) }
}
