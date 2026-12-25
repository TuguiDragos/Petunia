import AppKit
import SwiftUI

/// Two small covers for each genre, kept on disk so they show at once next time. Never more than `limit` pictures.
struct CoverStore: Sendable {
    static let perGenre = 2, limit = 160
    static let week: TimeInterval = 7 * 24 * 3600
    var folder = URL.cachesDirectory.appending(path: "\(Bundle.main.bundleIdentifier ?? "Petunia")/Genres")

    private func files(_ genre: String) -> [URL] {
        let name = genre.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return (0..<Self.perGenre).map { folder.appending(path: "\(name)-\($0)") }
    }
    private func date(_ file: URL) -> Date? { (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date }

    func pictures(_ genre: String) -> [Data] { files(genre).compactMap { try? Data(contentsOf: $0) } }
    func needsUpdate(_ genre: String, now: Date = .now) -> Bool { date(files(genre)[0]).map { now.timeIntervalSince($0) > Self.week } ?? true }

    func save(_ pictures: [Data], for genre: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (file, data) in zip(files(genre), pictures) { try? data.write(to: file, options: .atomic) }
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard all.count > Self.limit else { return }
        for old in all.sorted(by: { date($0) ?? .distantPast > date($1) ?? .distantPast }).dropFirst(Self.limit) { try? FileManager.default.removeItem(at: old) }
    }
    func clear() { try? FileManager.default.removeItem(at: folder) }
}

struct GenreArt {
    let covers: [NSImage], color: Color
    init(_ ready: Ready) { covers = ready.covers.map { NSImage(cgImage: $0, size: .zero) }; color = ready.color }

    struct Ready: Sendable { let covers: [CGImage], color: Color }
    @concurrent static func ready(_ data: [Data]) async -> Ready? {
        var covers: [CGImage] = []
        for d in data { if let i = await ImageLoader.unpacked(d, .tile) { covers.append(i) } }
        return covers.first.map { Ready(covers: covers, color: Palette(image: $0).accent) }
    }
    @concurrent static func saved(_ genres: [String], in store: CoverStore) async -> [String: Ready] {
        await withTaskGroup(of: (String, Ready?).self) { group in
            for g in genres { group.addTask { (g, await ready(store.pictures(g))) } }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }
}
