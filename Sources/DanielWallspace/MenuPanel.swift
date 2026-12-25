import AppKit
import ServiceManagement
import SwiftUI

/// CPU and memory used by this app.
struct Usage {
    var cpu = 0.0
    var memory: Int64 = 0

    static func cpuSeconds() -> Double {
        var r = rusage()
        getrusage(RUSAGE_SELF, &r)
        return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
    }

    static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return ok == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}

struct MenuPanel: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var engine = Engine.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var usage: Usage?
    @State private var librarySize: Int64 = 0
    @State private var login = SMAppService.mainApp.status == .enabled

    private var current: Item? { NSScreen.screens.first.flatMap { store.item(for: $0.uuid) } }
    private var paused: Bool { store.state.paused == true || !store.state.enabled }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            nowShowing
            transport
            Picker("Speed", selection: Binding(get: { store.state.speed ?? 1 }, set: { store.state.speed = $0 })) {
                Text("½×").tag(0.5); Text("1×").tag(1.0); Text("1½×").tag(1.5); Text("2×").tag(2.0)
            }
            .pickerStyle(.segmented)
            if store.recentItems.count > 1 { recents }
            Divider()
            VStack(spacing: 8) {
                row("Change automatically", $store.state.rotate)
                if let lists = store.state.playlists, !lists.isEmpty {
                    Picker("Play from", selection: Binding(get: { store.state.activePlaylist }, set: { store.state.activePlaylist = $0 })) {
                        Text("All wallpapers").tag(String?.none)
                        ForEach(lists) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                row("Energy saver", Binding(get: { store.state.energySaver ?? false }, set: { store.state.energySaver = $0 }))
                    .help("Draws animated scenes at half the frame rate. Videos are not affected.")
                row("Open at login", Binding(get: { login }, set: setLogin))
            }
            Divider()
            HStack {
                Button("Library") { openWindow(id: "library"); NSApp.activate(ignoringOtherApps: true) }
                Button("Settings") { openSettings(); NSApp.activate(ignoringOtherApps: true) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            Text(usageText).font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 320)
        .task {
            login = SMAppService.mainApp.status == .enabled
            librarySize = store.libraryBytes
            var cpu = Usage.cpuSeconds(), clock = CACurrentMediaTime()
            while !Task.isCancelled {   // runs only while the panel is open
                try? await Task.sleep(for: .seconds(2))
                let c = Usage.cpuSeconds(), t = CACurrentMediaTime()
                usage = Usage(cpu: (c - cpu) / max(t - clock, 0.01) * 100, memory: Usage.footprint())
                cpu = c; clock = t
            }
        }
    }

    private var nowShowing: some View {
        HStack(spacing: 12) {
            thumb(current).frame(width: 112, height: 70).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(current?.name ?? "No wallpaper").font(.headline).lineLimit(1)
                if let details = current?.details {
                    Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(engine.status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var transport: some View {
        HStack(spacing: 10) {
            control("backward.end.fill", "Previous wallpaper") { store.previous() }.disabled(store.history.isEmpty)
            control(paused ? "play.fill" : "pause.fill", paused ? "Play" : "Pause") {
                var s = store.state
                s.paused = !paused
                s.enabled = true
                store.state = s
            }
            control("forward.end.fill", "Next wallpaper") { store.advance() }
            Spacer()
            Toggle(isOn: $store.state.shuffle) { Label("Shuffle", systemImage: "shuffle") }.toggleStyle(.button)
        }
        .controlSize(.large)
    }

    private var recents: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(store.recentItems.prefix(4)) { item in
                    Button { store.assign(item, to: nil) } label: {
                        thumb(item).frame(width: 66, height: 42).clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain).help(item.name).accessibilityLabel("Use \(item.name)")
                }
            }
        }
    }

    private var usageText: String {
        let size = ByteCountFormatter.string(fromByteCount: librarySize, countStyle: .file)
        guard let usage else { return "Measuring…  Library \(size)" }
        let mem = ByteCountFormatter.string(fromByteCount: usage.memory, countStyle: .memory)
        return "CPU \(String(format: "%.1f", usage.cpu))%   Memory \(mem)   Library \(size)"
    }

    private func control(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 26) }.help(label).accessibilityLabel(label)
    }

    private func row(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.small)
    }

    @ViewBuilder private func thumb(_ item: Item?) -> some View {
        if let item, let img = store.thumbnails[item.id] {
            Color.clear.overlay(Image(nsImage: img).resizable().scaledToFill()).clipped()
        } else { Rectangle().fill(.quaternary) }
    }

    private func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { store.message = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
}
