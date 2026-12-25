import AppKit
import AVFoundation
import SwiftUI

enum Source: Codable, Equatable {
    case scene(Int)
    case video(String)   // file name inside the library folder
}

struct Item: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var source: Source
    var tone: Tone = .any
    var inRotation = true
    var details: String?   // optional, so libraries saved by older versions still load
}

struct SavedState: Codable {
    var items: [Item] = []
    var assignments: [String: String] = [:]   // display UUID -> item id
    var enabled = true
    var rotate = false
    var rotateMinutes = 30
    var shuffle = true
    var pauseOnBattery = true
    var pauseInLowPower = true
    var fit = false
    var matchStill = false
    var originalDesktops: [String: String] = [:]
    // Added later: optional, so libraries saved by older versions still load.
    var paused: Bool?
    var speed: Double?
    var energySaver: Bool?
    var recents: [String]?
    var playlists: [Playlist]?
    var activePlaylist: String?
    var frame: FrameStyle?
    var pauseWhenBusy: Bool?   // nil means on
    var hidden: [String]?   // removed built-in scenes
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var state: SavedState { didSet { save(); share(); onChange?() } }
    @Published var thumbnails: [String: NSImage] = [:]
    @Published var message: String?
    var onChange: (() -> Void)?
    @Published private(set) var history: [[String: String]] = []

    let folder: URL
    var library: URL { folder.appendingPathComponent("Library") }
    private var stateFile: URL { folder.appendingPathComponent("state.json") }

    private init() {
        // DANIELWALLSPACE_HOME points the app at another library, for screenshots and testing.
        folder = ProcessInfo.processInfo.environment["DANIELWALLSPACE_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("DanielWallspace")
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("Library"),
                                                 withIntermediateDirectories: true)
        let data = try? Data(contentsOf: folder.appendingPathComponent("state.json"))
        var loaded = data.flatMap { try? JSONDecoder().decode(SavedState.self, from: $0) } ?? SavedState()
        for (i, scene) in Scenes.all.enumerated() where !loaded.items.contains(where: { $0.id == "scene-\(i)" }) {
            loaded.items.append(Item(id: "scene-\(i)", name: scene.name, source: .scene(i), tone: scene.tone))
        }
        state = loaded
        for item in state.items { loadThumbnail(item) }
        share()
    }

    private var shared: SharedLibrary?
    private let shareQueue = DispatchQueue(label: "share")

    /// Keeps the lock screen extension's copy of the library up to date.
    private func share() {
        let next = SharedLibrary(entries: listed.map {
            if case .video(let file) = $0.source { return .init(id: $0.id, name: $0.name, file: file) }
            return .init(id: $0.id, name: $0.name, file: nil)
        }, fit: state.fit)
        guard next != shared else { return }
        shared = next
        let library = library
        shareQueue.async {
            do { try next.publish(from: library) } catch { NSLog("DanielWallspace couldn't share the library: \(error)") }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: stateFile, options: .atomic) }
    }

    func url(_ file: String) -> URL { library.appendingPathComponent(file) }

    func item(for display: String) -> Item? {
        let id = state.assignments[display]
        return state.items.first { $0.id == id && !isHidden($0) } ?? state.items.first { !isHidden($0) }
    }

    func assign(_ item: Item, to display: String?) {
        var next = state
        for d in display.map({ [$0] }) ?? NSScreen.screens.map(\.uuid) { next.assignments[d] = item.id }
        next.enabled = true
        show(next)
    }

    func importVideos(_ urls: [URL]) async {
        var failed: [String] = []
        for url in urls {
            let playable = (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
            let hasVideo = ((try? await AVURLAsset(url: url).loadTracks(withMediaType: .video)) ?? []).isEmpty == false
            guard playable, hasVideo else { failed.append(url.lastPathComponent); continue }
            let id = UUID().uuidString
            let file = id + "." + url.pathExtension
            let target = self.url(file)
            do {
                try await Task.detached { try FileManager.default.copyItem(at: url, to: target) }.value
                let item = Item(id: id, name: url.deletingPathExtension().lastPathComponent, source: .video(file))
                state.items.append(item)
                loadThumbnail(item)
            } catch { failed.append(url.lastPathComponent) }
        }
        if !failed.isEmpty { message = "Couldn't import: " + failed.joined(separator: ", ") }
    }

    func setDetails(_ id: String, name: String, details: String) {
        guard let i = state.items.firstIndex(where: { $0.id == id }) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var item = state.items[i]
        item.name = name
        item.details = details.isEmpty ? nil : details
        state.items[i] = item
    }

    /// Videos go to the Trash. Built-in scenes are only hidden, so they can be restored.
    func remove(_ item: Item) {
        var next = state
        next.assignments = next.assignments.filter { $0.value != item.id }
        next.playlists = next.playlists?.map { var p = $0; p.items.removeAll { $0 == item.id }; return p }
        next.recents?.removeAll { $0 == item.id }
        history = history.map { $0.filter { $0.value != item.id } }
        switch item.source {
        case .scene:
            next.hidden = (next.hidden ?? []).filter { $0 != item.id } + [item.id]
            state = next
        case .video(let file):
            do { try FileManager.default.trashItem(at: url(file), resultingItemURL: nil) }
            catch where FileManager.default.fileExists(atPath: url(file).path) {
                message = "Couldn't remove \(item.name): \(error.localizedDescription)"
                return
            } catch {}   // the file was already gone
            next.items.removeAll { $0.id == item.id }
            state = next
            thumbnails[item.id] = nil
            if let url = SharedLibrary.thumbnail(item.id) { try? FileManager.default.removeItem(at: url) }
        }
    }

    func isHidden(_ item: Item) -> Bool { state.hidden?.contains(item.id) == true }
    func restoreScenes() { state.hidden = nil }

    /// Applies new assignments, remembering the old ones for "previous" and the recents strip.
    private func show(_ next: SavedState) {
        var next = next
        let changed = NSScreen.screens.map(\.uuid).filter { next.assignments[$0] != state.assignments[$0] }
        if !changed.isEmpty {
            history = Array((history + [state.assignments]).suffix(50))
            let shown = changed.compactMap { item(for: $0)?.id } + (next.recents ?? [])
            var seen = Set<String>()
            next.recents = Array(shown.filter { seen.insert($0).inserted }.prefix(8))
        }
        state = next
    }

    func previous() {
        guard let last = history.popLast() else { return }
        state.assignments = last
    }

    // MARK: Playlists

    func addPlaylist(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let list = Playlist(name: name)
        state.playlists = (state.playlists ?? []) + [list]
        return list.id
    }

    func renamePlaylist(_ id: String, _ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = state.playlists?.firstIndex(where: { $0.id == id }) else { return }
        state.playlists?[i].name = name
    }

    func deletePlaylist(_ id: String) {
        var next = state
        next.playlists?.removeAll { $0.id == id }
        if next.activePlaylist == id { next.activePlaylist = nil }
        state = next
    }

    func toggle(_ item: Item, in playlist: String) {
        guard let i = state.playlists?.firstIndex(where: { $0.id == playlist }) else { return }
        var list = state.playlists![i]
        if let j = list.items.firstIndex(of: item.id) { list.items.remove(at: j) } else { list.items.append(item.id) }
        state.playlists![i] = list
    }

    /// Plays a playlist with auto-change, or stops and goes back to every included wallpaper when nil.
    func play(_ id: String?) {
        var next = state
        next.activePlaylist = id
        next.rotate = id != nil
        state = next
        if id != nil { advance() }
    }

    /// Display order: imported videos, newest first, then the built-in scenes. New imports are appended to `items`.
    var listed: [Item] {
        let isVideo: (Item) -> Bool = { if case .video = $0.source { return true } else { return false } }
        return state.items.filter(isVideo).reversed() + state.items.filter { !isVideo($0) && !isHidden($0) }
    }

    var recentItems: [Item] { (state.recents ?? []).compactMap { id in state.items.first { $0.id == id } } }

    var libraryBytes: Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// Next wallpaper for a display, honouring light/dark tags.
    func advance(_ display: String? = nil) {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let playlist = (state.playlists ?? []).first { $0.id == state.activePlaylist }
        let candidates = playlist.map { p in p.items.compactMap { id in state.items.first { $0.id == id } } }
            ?? listed.filter(\.inRotation)
        let pool = candidates.filter { ($0.tone == .any || $0.tone == (dark ? .dark : .light)) }
        guard !pool.isEmpty else { return }
        var next = state
        for d in display.map({ [$0] }) ?? NSScreen.screens.map(\.uuid) {
            let current = item(for: d)?.id
            if state.shuffle {
                if let pick = pool.filter({ $0.id != current }).randomElement() ?? pool.first {
                    next.assignments[d] = pick.id
                }
            } else {
                let i = pool.firstIndex { $0.id == current }.map { ($0 + 1) % pool.count } ?? 0
                next.assignments[d] = pool[i].id
            }
        }
        show(next)
    }

    func loadThumbnail(_ item: Item) {
        Task {
            if let cg = await still(item, size: CGSize(width: 480, height: 300)) {
                thumbnails[item.id] = NSImage(cgImage: cg, size: .zero)
                if case .video = item.source, let url = SharedLibrary.thumbnail(item.id) {
                    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: url)
                }
            }
        }
    }

    func still(_ item: Item, size: CGSize) async -> CGImage? {
        switch item.source {
        case .scene(let i): return SceneRenderer.snapshot(scene: i, size: size)
        case .video(let file):
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url(file)))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = size
            return try? await gen.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    var uuid: String {
        guard let u = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return "\(displayID)" }
        return CFUUIDCreateString(nil, u) as String
    }
}
