import Foundation

/// What Discover showed last time, so that it opens at once. Sign Out deletes it.
struct LastVisit: Codable, Equatable, Sendable {
    var shelves: [CatalogSection], signedIn: Bool, avatar: String

    static let file = URL.cachesDirectory.appending(path: "\(Bundle.main.bundleIdentifier ?? "Petunia")/Discover.json")
    static func load(from file: URL = file) -> LastVisit? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } }
    static func clear(_ file: URL = file) { try? FileManager.default.removeItem(at: file) }
    @concurrent func save(to file: URL = file) async {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
