import Foundation

/// The folder the app and the sandboxed lock screen extension can both read.
/// The app writes it; the extension only reads.
struct SharedLibrary: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var id: String
        var name: String
        var file: String?   // videos only
    }
    var entries: [Entry] = []
    var fit = false

    /// Missing in unsigned builds, which have no team and so no shared group.
    static let folder: URL? = (Bundle.main.object(forInfoDictionaryKey: "DWAppGroup") as? String).flatMap {
        $0.isEmpty ? nil : FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
    }
    private static var catalog: URL? { folder?.appendingPathComponent("catalog.json") }
    static var videos: URL? { folder?.appendingPathComponent("Videos") }
    static func thumbnail(_ id: String) -> URL? { folder?.appendingPathComponent("Thumbnails/\(id).png") }

    static func read() -> SharedLibrary {
        guard let catalog, let data = try? Data(contentsOf: catalog) else { return SharedLibrary() }
        return (try? JSONDecoder().decode(SharedLibrary.self, from: data)) ?? SharedLibrary()
    }

    /// Copies are APFS clones, so they take no extra disk space.
    func publish(from library: URL) throws {
        guard let folder = Self.folder, let videos = Self.videos, let catalog = Self.catalog else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: videos, withIntermediateDirectories: true)
        try fm.createDirectory(at: folder.appendingPathComponent("Thumbnails"), withIntermediateDirectories: true)
        let wanted = Set(entries.compactMap(\.file))
        for file in wanted where !fm.fileExists(atPath: videos.appendingPathComponent(file).path) {
            try fm.copyItem(at: library.appendingPathComponent(file), to: videos.appendingPathComponent(file))
        }
        try JSONEncoder().encode(self).write(to: catalog, options: .atomic)
        for file in try fm.contentsOfDirectory(atPath: videos.path) where !wanted.contains(file) {
            try fm.removeItem(at: videos.appendingPathComponent(file))
        }
    }
}
