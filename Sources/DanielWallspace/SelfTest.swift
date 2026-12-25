import AppKit

/// DANIELWALLSPACE_HOME=<empty folder> DanielWallspace --self-test
@MainActor
enum SelfTest {
    static func run() {
        guard ProcessInfo.processInfo.environment["DANIELWALLSPACE_HOME"] != nil else { print("set DANIELWALLSPACE_HOME"); exit(1) }
        _ = NSApplication.shared
        var failed = 0
        func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { failed += 1 } }
        let store = Store.shared
        let names = { (q: String) in Search.run(q, in: store.listed).map(\.name) }
        check("all scenes listed", store.listed.count == Scenes.all.count)
        for q in ["tide", "storm", "ocean", "mountain", "aurora", "fire", "desert"] { print("     search", q, "->", names(q).joined(separator: ", ")) }
        check("search by title", names("tide").first == "Tidepool")
        check("search by meaning", names("storm").contains("Far Rain") && names("mountain").contains("Ridge at Dusk"))
        check("search without matches", names("xqzv").isEmpty)
        let id = store.addPlaylist(" Evening ")!
        check("playlist name trimmed", store.state.playlists?.first?.name == "Evening")
        check("blank playlist refused", store.addPlaylist("  ") == nil)
        store.state.shuffle = false
        for i in [6, 2] { store.toggle(store.state.items[i], in: id) }
        for i in [6, 2] { let k = store.state.items.firstIndex { $0.id == "scene-\(i)" }!; store.state.items[k].tone = .any }
        store.play(id)
        let screen = NSScreen.screens[0].uuid
        let first = store.item(for: screen)?.id; store.advance(); let second = store.item(for: screen)?.id
        check("playlist plays its own order", first == "scene-6" && second == "scene-2")
        store.advance(); check("playlist wraps round", store.item(for: screen)?.id == "scene-6")
        store.previous(); check("previous goes back", store.item(for: screen)?.id == "scene-2")
        store.toggle(store.state.items[6], in: id)
        check("removed from playlist", store.state.playlists?.first?.items == ["scene-2"])
        store.deletePlaylist(id); check("deleted playlist stops playing", store.state.activePlaylist == nil && store.state.playlists?.isEmpty == true)
        let playlist = store.addPlaylist("Test")!
        let veil = store.state.items.first { $0.id == "scene-6" }!
        store.toggle(veil, in: playlist); store.assign(veil, to: nil); store.remove(veil)
        check("removed scene leaves list, playlists and display", !store.listed.contains { $0.id == veil.id }
              && store.state.playlists?.first?.items.isEmpty == true && store.item(for: screen)?.id != veil.id)
        for item in store.listed { store.remove(item) }
        check("everything can be removed", store.listed.isEmpty && store.item(for: screen) == nil)
        store.advance(); store.previous()
        store.restoreScenes(); check("scenes restored", store.listed.count == Scenes.all.count)
        var rule = BusyRule()
        for load in [0.9, 0.9, 0.9, 0.2, 0.9, 0.9, 0.9] { rule.add(load) }
        check("short spikes don't count as busy", !rule.busy)
        rule.add(0.9); check("sustained load is busy", rule.busy)
        for _ in 0..<8 { rule.add(0.6) }
        check("stays paused while load is moderate", rule.busy)
        for _ in 0..<4 { rule.add(0.2) }
        check("resumes once calm", !rule.busy)
        print(failed == 0 ? "all passed" : "\(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
