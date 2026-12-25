import Foundation
import WallpaperTypes

/// Tells macOS to ask for the wallpaper list again: once shortly after launch, in case the list it saved is from
/// an older version, and then whenever the app changes the shared library.
final class LibraryWatcher: @unchecked Sendable {
    typealias Change = Set<WallpaperSettingsViewModel.ContentType>
    static let shared = LibraryWatcher()

    private let queue = DispatchQueue(label: "library-watcher")
    private var listeners: [UUID: AsyncStream<Change>.Continuation] = [:]
    private var source: DispatchSourceFileSystemObject?
    private var last = SharedLibrary.read()
    private var started = false

    func updates() -> AsyncStream<Change> {
        AsyncStream { continuation in
            let id = UUID()
            continuation.onTermination = { [weak self] _ in self?.queue.async { self?.listeners[id] = nil } }
            queue.async {
                self.listeners[id] = continuation
                self.start()
            }
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        queue.asyncAfter(deadline: .now() + 2) { self.announce() }
        guard let folder = SharedLibrary.folder else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { log.error("can't watch the shared folder"); return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        source.setEventHandler { [weak self] in
            // Wait a moment so the new video's thumbnail is written too.
            self?.queue.asyncAfter(deadline: .now() + 2) {
                guard let self else { return }
                let now = SharedLibrary.read()
                if now != self.last { self.last = now; self.announce() }
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    private func announce() {
        let all = Set((0...3).compactMap { WallpaperSettingsViewModel.ContentType(rawValue: $0) })
        log.notice("announcing a new list to \(self.listeners.count) listeners")
        for listener in listeners.values { listener.yield(all) }
    }
}
