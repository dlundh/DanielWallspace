import AppKit
import AVFoundation
import IOKit.ps
import MetalKit
import OSLog

protocol Playable: NSView {
    func setPlaying(_ on: Bool)
    func tune(speed: Double, energySaver: Bool)
}

final class VideoView: NSView, Playable {
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private let playerLayer = AVPlayerLayer()

    init(url: URL, fit: Bool) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .black
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        playerLayer.player = player
        playerLayer.videoGravity = fit ? .resizeAspect : .resizeAspectFill
        layer?.addSublayer(playerLayer)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
    func setPlaying(_ on: Bool) {
        if !on { player.pause() } else if player.rate != player.defaultRate { player.play() }
    }
    func tune(speed: Double, energySaver: Bool) { player.defaultRate = Float(speed) }
}

final class SceneView: MTKView, Playable {
    private let renderer: SceneRenderer
    init(scene: Int) {
        renderer = SceneRenderer(scene: scene)
        super.init(frame: .zero, device: SceneRenderer.device)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = Scenes.all[scene].fps
        autoResizeDrawable = false
        delegate = renderer
    }
    required init(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        // One pixel per point is plenty for soft scenes and costs a quarter of Retina.
        drawableSize = CGSize(width: max(bounds.width, 1), height: max(bounds.height, 1))
    }
    func setPlaying(_ on: Bool) { if isPaused == on { isPaused = !on } }
    func tune(speed: Double, energySaver: Bool) {
        renderer.speed = Float(speed)
        let fps = Scenes.all[renderer.scene].fps / (energySaver ? 2 : 1)
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }
    }
}

@MainActor
final class Engine: ObservableObject {
    static let shared = Engine()
    @Published private(set) var status = "Starting"

    private struct Desk { let window: NSWindow; var key: String; var view: Playable? }
    private var desks: [String: Desk] = [:]
    private var asleep = false
    private let load = LoadMonitor()
    private let log = Logger(subsystem: "com.dlundh.DanielWallspace", category: "engine")
    private var timer: Timer?
    private var timerKey = ""
    private var appearance: NSKeyValueObservation?
    private var stills: [String: String] = [:]
    private let store = Store.shared

    func start() {
        load.onChange = { [weak self] in self?.refresh() }
        store.onChange = { [weak self] in DispatchQueue.main.async { self?.refresh() } }
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        for name in [NSApplication.didChangeScreenParametersNotification, NSWindow.didChangeOcclusionStateNotification,
                     Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        for (name, value) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                              (NSWorkspace.sessionDidResignActiveNotification, true),
                              (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.asleep = value; self?.refresh() }
            }
        }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stills = [:]; self?.refresh() }   // still images are set per Space
        }
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in Engine.shared.refresh() }
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        appearance = NSApp.observe(\.effectiveAppearance) { _, _ in
            Task { @MainActor in if Store.shared.state.rotate { Store.shared.advance() } }
        }
        refresh()
    }

    private var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == kIOPSBatteryPowerValue
    }

    func refresh() {
        let s = store.state
        let screens = s.enabled ? NSScreen.screens : []
        let live = Set(screens.map(\.uuid))
        for (id, desk) in desks where !live.contains(id) {
            desk.view?.setPlaying(false); desk.window.orderOut(nil); desks[id] = nil
        }
        for screen in screens {
            let id = screen.uuid
            guard let item = store.item(for: id) else {   // every wallpaper was removed
                desks[id]?.view?.setPlaying(false); desks[id]?.window.orderOut(nil); desks[id] = nil
                continue
            }
            var desk = desks[id] ?? Desk(window: makeWindow(), key: "", view: nil)
            if desk.window.frame != screen.frame { desk.window.setFrame(screen.frame, display: true) }
            let key = "\(item.id)|\(s.fit)"
            if desk.key != key {
                desk.view?.setPlaying(false)
                let view: Playable
                switch item.source {
                case .scene(let i): view = SceneView(scene: i)
                case .video(let f): view = VideoView(url: store.url(f), fit: s.fit)
                }
                desk.window.contentView = StageView(view)
                desk.view = view
                desk.key = key
            }
            (desk.window.contentView as? StageView)?.style = s.frame ?? .none
            desks[id] = desk
            if !desk.window.isVisible { desk.window.orderFront(nil) }
            if s.matchStill { applyStill(item, screen) }
        }

        let watchLoad = s.enabled && s.pauseWhenBusy ?? true && s.paused != true && !asleep
        load.run(watchLoad)
        var reason: String?
        if !s.enabled { reason = "Off" }
        else if s.paused == true { reason = "Paused" }
        else if asleep { reason = "Paused: display asleep" }
        else if s.pauseInLowPower && ProcessInfo.processInfo.isLowPowerModeEnabled { reason = "Paused: Low Power Mode" }
        else if s.pauseOnBattery && onBattery { reason = "Paused: on battery" }
        else if watchLoad && load.isHot { reason = "Paused: Mac is running hot" }
        else if watchLoad && load.rule.busy { reason = "Paused: Mac is busy" }
        for desk in desks.values {
            desk.view?.tune(speed: s.speed ?? 1, energySaver: s.energySaver ?? false)
            desk.view?.setPlaying(reason == nil && desk.window.occlusionState.contains(.visible))
        }
        let next = reason ?? "Playing"
        if status != next { status = next; log.notice("\(next, privacy: .public)") }

        let tk = "\(s.enabled && s.rotate)|\(s.rotateMinutes)"
        if tk != timerKey {
            timerKey = tk
            timer?.invalidate(); timer = nil
            if s.enabled && s.rotate {
                timer = .scheduledTimer(withTimeInterval: Double(max(s.rotateMinutes, 1)) * 60, repeats: true) { _ in
                    Task { @MainActor in Store.shared.advance() }
                }
            }
        }
    }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.hasShadow = false
        w.backgroundColor = .black
        w.title = "DanielWallspace Desktop"
        return w
    }

    // MARK: Matching still image (what the lock screen shows)

    private func applyStill(_ item: Item, _ screen: NSScreen) {
        let id = screen.uuid
        guard stills[id] != item.id else { return }
        stills[id] = item.id
        if store.state.originalDesktops[id] == nil, let u = NSWorkspace.shared.desktopImageURL(for: screen) {
            store.state.originalDesktops[id] = u.path
        }
        let size = CGSize(width: screen.frame.width * screen.backingScaleFactor,
                          height: screen.frame.height * screen.backingScaleFactor)
        Task {
            guard let cg = await store.still(item, size: size),
                  let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return }
            let dir = store.folder.appendingPathComponent("Stills")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("\(item.id)-\(Int(size.width))x\(Int(size.height)).png")
            do {
                try png.write(to: file)
                guard store.state.matchStill, stills[id] == item.id else { return }
                try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: [:])
            } catch { store.message = "Couldn't set the still image: \(error.localizedDescription)" }
        }
    }

    func restoreStills() {
        for screen in NSScreen.screens {
            if let p = store.state.originalDesktops[screen.uuid], FileManager.default.fileExists(atPath: p) {
                try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: p), for: screen, options: [:])
            }
        }
        stills = [:]
        store.state.originalDesktops = [:]
    }
}
