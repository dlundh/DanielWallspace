import SwiftUI

struct Playlist: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var items: [String] = []
}

/// Chooses which wallpapers the library shows, and which ones auto-change plays.
struct PlaylistBar: View {
    @ObservedObject var store = Store.shared
    @Binding var shown: String?
    @State private var naming = false
    @State private var renaming: Playlist?
    @State private var name = ""

    private var playlists: [Playlist] { store.state.playlists ?? [] }

    var body: some View {
        HStack(spacing: 10) {
            Picker("Show", selection: $shown) {
                Text("All wallpapers").tag(String?.none)
                ForEach(playlists) { Text($0.name).tag(Optional($0.id)) }
            }
            .fixedSize()
            Button("New playlist…") { name = ""; renaming = nil; naming = true }
            if let list = playlists.first(where: { $0.id == shown }) {
                if store.state.activePlaylist == list.id && store.state.rotate {
                    Button("Stop playlist") { store.play(nil) }
                } else {
                    Button("Play") { store.play(list.id) }.disabled(list.items.isEmpty)
                }
                Menu("Edit") {
                    Button("Rename…") { name = list.name; renaming = list; naming = true }
                    Button("Delete playlist", role: .destructive) { shown = nil; store.deletePlaylist(list.id) }
                }
                .fixedSize()
            }
            Spacer()
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .alert(renaming == nil ? "New playlist" : "Rename playlist", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let renaming { store.renamePlaylist(renaming.id, name) } else if let id = store.addPlaylist(name) { shown = id }
            }
        } message: { Text("Right-click a wallpaper to add it to a playlist.") }
    }
}
