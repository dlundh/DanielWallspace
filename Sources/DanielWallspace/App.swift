import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@main
enum Main {
    static func main() {
        // Developer check: DanielWallspace --render-scenes <folder>
        let a = CommandLine.arguments
        if a.count == 3, a[1] == "--render-scenes" {
            for (i, s) in Scenes.all.enumerated() {
                guard let cg = SceneRenderer.snapshot(scene: i, size: CGSize(width: 960, height: 600)),
                      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                    print("FAILED \(s.name)"); exit(1)
                }
                try? png.write(to: URL(fileURLWithPath: a[2]).appendingPathComponent("scene-\(i).png"))
                print("ok \(s.name)")
            }
            return
        }
        if a.count == 2, a[1] == "--self-test" { SelfTest.run(); return }
        WallspaceApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        Engine.shared.start()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didMiniaturizeNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                DispatchQueue.main.async { Self.updateDockIcon() }   // after a closing window is really gone
            }
        }
        Self.updateDockIcon()
        NSApp.activate(ignoringOtherApps: true)
        if ProcessInfo.processInfo.environment["DANIELWALLSPACE_SHOW_MENU"] != nil {   // for screenshots
            let w = NSWindow(contentViewController: NSHostingController(rootView: MenuPanel()))
            w.styleMask = [.borderless]
            w.isReleasedWhenClosed = false
            w.makeKeyAndOrderFront(nil)
            preview = w
        }
    }
    private var preview: NSWindow?

    /// In the Dock and app switcher while the library or settings window is open, menu bar only otherwise.
    private static func updateDockIcon() {
        let open = NSApp.windows.contains {
            $0.styleMask.contains(.titled) && !($0 is NSPanel) && ($0.isVisible || $0.isMiniaturized)
        }
        let policy: NSApplication.ActivationPolicy = open ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        if open, let icon = Bundle.main.image(forResource: "AppIcon") { NSApp.applicationIconImage = icon }
        if open { NSApp.activate(ignoringOtherApps: true) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
}

struct WallspaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Window("DanielWallspace", id: "library") { LibraryView() }
            .defaultSize(width: 860, height: 640)
        MenuBarExtra("DanielWallspace", systemImage: "square.stack.3d.down.right") { MenuPanel() }
            .menuBarExtraStyle(.window)
        Settings { SettingsView() }
    }
}

struct LibraryView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var engine = Engine.shared
    @State private var target: String?          // nil = all displays
    @State private var screens = NSScreen.screens
    @State private var importing = false
    @State private var busy = false
    @State private var editing: Item?
    @State private var query = ""
    @State private var removing: Item?
    @State private var shown: String?          // playlist id, nil = everything

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 16) {
                ForEach(screens, id: \.uuid) { display($0) }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    Text(engine.status).foregroundStyle(.secondary)
                    if target != nil { Button("Select all displays") { target = nil } }
                    Toggle("Live", isOn: $store.state.enabled).toggleStyle(.switch)
                }
            }
            .padding(20)
            .background(.quaternary.opacity(0.5))
            PlaylistBar(shown: $shown)
            Divider()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 18, alignment: .top)], spacing: 20) {
                    ForEach(visible) { tile($0) }
                }
                .padding(20)
                if visible.isEmpty {
                    Text(query.isEmpty ? (shown == nil ? "No wallpapers left. Add a video with +, or restore the scenes in Settings."
                         : "This playlist is empty. Show all wallpapers, then right-click one to add it.") : "No wallpapers match “\(query)”.")
                        .foregroundStyle(.secondary).padding(40)
                }
            }
        }
        .frame(minWidth: 620, minHeight: 460)
        .toolbar {
            if busy { ProgressView().controlSize(.small) }
            Button("Next wallpaper", systemImage: "forward.end") { store.advance(target) }
            Button("Add videos", systemImage: "plus") { importing = true }
        }
        .searchable(text: $query, prompt: "Search titles, descriptions or moods")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.movie], allowsMultipleSelection: true) {
            if case .success(let urls) = $0 { add(urls) }
        }
        .dropDestination(for: URL.self) { urls, _ in add(urls); return true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
            if let t = target, !screens.contains(where: { $0.uuid == t }) { target = nil }
        }
        .sheet(item: $editing) { EditDetailsView(item: $0) }
        .confirmationDialog("Remove “\(removing?.name ?? "")”?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            presenting: removing) { item in
            Button("Remove", role: .destructive) { store.remove(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            if case .video = item.source {
                Text("The app's copy moves to the Trash. The file you added it from isn't touched.")
            } else {
                Text("You can bring built-in scenes back in Settings.")
            }
        }
        .alert("DanielWallspace", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK") {}
        } message: { Text(store.message ?? "") }
    }

    private var visible: [Item] {
        let list = (store.state.playlists ?? []).first { $0.id == shown }
        let items = list.map { p in p.items.compactMap { id in store.state.items.first { $0.id == id } } } ?? store.listed
        return Search.run(query, in: items)
    }

    private func add(_ urls: [URL]) {
        busy = true
        Task { await store.importVideos(urls); busy = false }
    }

    private func display(_ screen: NSScreen) -> some View {
        let item = store.item(for: screen.uuid)
        let selected = target == nil || target == screen.uuid
        return Button { target = screen.uuid } label: {
            VStack(spacing: 6) {
                thumb(item).frame(width: 88 * screen.frame.width / screen.frame.height, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? Color.accentColor : .secondary.opacity(0.4), lineWidth: selected ? 3 : 1))
                Text(screen.localizedName).font(.caption).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Display \(screen.localizedName), showing \(item?.name ?? "nothing")")
    }

    @ViewBuilder private func thumb(_ item: Item?) -> some View {
        if let item, let img = store.thumbnails[item.id] {
            Color.clear.overlay(Image(nsImage: img).resizable().scaledToFill()).clipped()
        } else { Rectangle().fill(.quaternary) }
    }

    private func tile(_ item: Item) -> some View {
        let active = screens.contains { (target == nil || target == $0.uuid) && store.item(for: $0.uuid)?.id == item.id }
        return VStack(alignment: .leading, spacing: 6) {
            Button { store.assign(item, to: target) } label: {
                thumb(item).aspectRatio(1.6, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Color.accentColor : .clear, lineWidth: 3))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Use \(item.name)")
            HStack {
                Text(item.name).lineLimit(1)
                Spacer()
                if item.tone != .any {
                    Image(systemName: item.tone == .light ? "sun.max" : "moon").foregroundStyle(.secondary)
                }
                if !item.inRotation { Image(systemName: "pin.slash").foregroundStyle(.secondary) }
                Button { editing = item } label: { Image(systemName: "pencil") }
                    .buttonStyle(.borderless)
                    .help("Edit title and description")
                    .accessibilityLabel("Edit title and description of \(item.name)")
                Button { removing = item } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Remove from the library")
                    .accessibilityLabel("Remove \(item.name)")
            }
            if let details = item.details {
                Text(details).font(.callout).foregroundStyle(.secondary).lineLimit(2).help(details)
            }
        }
        .contextMenu {
            Button("Edit title and description…") { editing = item }
            Divider()
            if let lists = store.state.playlists, !lists.isEmpty {
                Menu("Playlists") {
                    ForEach(lists) { list in
                        Toggle(list.name, isOn: Binding(get: { list.items.contains(item.id) }, set: { _ in store.toggle(item, in: list.id) }))
                    }
                }
            }
            Toggle("Include in auto-change", isOn: field(item, \.inRotation))
            Picker("Use in", selection: field(item, \.tone)) {
                Text("Light and dark mode").tag(Tone.any)
                Text("Light mode only").tag(Tone.light)
                Text("Dark mode only").tag(Tone.dark)
            }
            Divider()
            Button("Remove…", role: .destructive) { removing = item }
        }
    }

    private func field<T>(_ item: Item, _ key: WritableKeyPath<Item, T>) -> Binding<T> {
        Binding(get: { (store.state.items.first { $0.id == item.id } ?? item)[keyPath: key] },
                set: { v in
                    if let i = store.state.items.firstIndex(where: { $0.id == item.id }) { store.state.items[i][keyPath: key] = v }
                })
    }
}

struct EditDetailsView: View {
    let item: Item
    @State private var name: String
    @State private var details: String
    @Environment(\.dismiss) private var dismiss

    init(item: Item) {
        self.item = item
        _name = State(initialValue: item.name)
        _details = State(initialValue: item.details ?? "")
    }

    private var builtInName: String? {
        if case .scene(let i) = item.source, Scenes.all.indices.contains(i) { return Scenes.all[i].name }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Title", text: $name)
                TextField("Description", text: $details, prompt: Text("Optional"), axis: .vertical).lineLimit(3...6)
            }
            .formStyle(.grouped)
            HStack {
                if let builtInName, name != builtInName { Button("Use original title") { name = builtInName } }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    Store.shared.setDetails(item.id, name: name, details: details)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
    }
}

struct SettingsView: View {
    @ObservedObject var store = Store.shared
    @State private var login = SMAppService.mainApp.status == .enabled
    var body: some View {
        Form {
            Section("Auto-change") {
                Toggle("Change wallpaper automatically", isOn: $store.state.rotate)
                Picker("Every", selection: $store.state.rotateMinutes) {
                    ForEach([5, 15, 30, 60, 180, 1440], id: \.self) { m in
                        Text(m < 60 ? "\(m) minutes" : m == 60 ? "1 hour" : m == 1440 ? "1 day" : "\(m / 60) hours").tag(m)
                    }
                }.disabled(!store.state.rotate)
                Toggle("Shuffle", isOn: $store.state.shuffle)
            }
            Section("Look") {
                Picker("Frame", selection: Binding(get: { store.state.frame ?? .none }, set: { store.state.frame = $0 })) {
                    ForEach(FrameStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            if let count = store.state.hidden?.count, count > 0 {
                Section { Button("Restore \(count) removed \(count == 1 ? "scene" : "scenes")") { store.restoreScenes() } }
            }
            Section("Playback") {
                Toggle("Pause on battery", isOn: $store.state.pauseOnBattery)
                Toggle("Pause in Low Power Mode", isOn: $store.state.pauseInLowPower)
                Toggle("Pause when the Mac is busy or hot", isOn: Binding(get: { store.state.pauseWhenBusy ?? true },
                                                                          set: { store.state.pauseWhenBusy = $0 }))
                Toggle("Fit whole video on screen", isOn: $store.state.fit)
            }
            Section {
                Toggle("Match desktop picture and lock screen", isOn: $store.state.matchStill)
                    .onChange(of: store.state.matchStill) { _, on in if !on { Engine.shared.restoreStills() } }
            } footer: {
                Text("Sets a still frame as your desktop picture. Turning this off restores your previous picture.")
            }
            if #available(macOS 26, *) {
                Section {
                    Button("Choose a live lock screen…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension")!)
                    }
                } footer: {
                    Text("Pick a scene or one of your videos under DanielWallspace in System Settings.")
                }
            }
            Section {
                Toggle("Open at login", isOn: $login).onChange(of: login) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { store.message = error.localizedDescription; login = SMAppService.mainApp.status == .enabled }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 500)
    }
}
