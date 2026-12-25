import ExtensionFoundation
import Foundation
import MetalKit
import OSLog
import WallpaperExtensionKit
import WallpaperTypes

let log = Logger(subsystem: "com.dlundh.DanielWallspace", category: "extension")

/// Lets macOS itself draw the scenes, which is what makes them live on the lock screen.
@main
final class DanielWallpaperExtension: WallpaperExtension, WallpaperExtensionSettingsProvider {
    required init() { log.notice("extension started") }

    nonisolated func makeWallpaper(request: WallpaperCreationRequest, host: any WallpaperHostProxy) async throws -> any Wallpaper {
        let id = String(decoding: request.descriptor.configuration, as: UTF8.self)
        let library = SharedLibrary.read()
        if let file = library.entries.first(where: { $0.id == id })?.file, let url = SharedLibrary.videos?.appendingPathComponent(file),
           FileManager.default.isReadableFile(atPath: url.path) {
            log.notice("making video, preview \(request.isPreview)")
            let video = Video(url: url, videoGravity: library.fit ? .resizeAspectFit : .resizeAspectFill)
            return try await VideoWallpaper(request: request, host: host, configuration: .init(videos: [video]), shouldLoop: true)
        }
        let scene = SceneWallpaperRenderer.scene(from: request.descriptor.configuration)
        let fps = Float(Scenes.all[scene].fps)
        log.notice("making scene \(scene), preview \(request.isPreview)")
        return try await MetalWallpaper(request: request, rendererType: SceneWallpaperRenderer.self,
                                        preferredFrameRateRange: CAFrameRateRange(minimum: fps / 2, maximum: fps, preferred: fps))
    }

    nonisolated var settingsViewModelUpdates: (any AsyncSequence<Set<WallpaperSettingsViewModel.ContentType>, Never>)? {
        LibraryWatcher.shared.updates()
    }

    nonisolated func settingsViewModel(for contentType: WallpaperSettingsViewModel.ContentType) async throws -> WallpaperSettingsViewModel {
        log.notice("settings requested")
        let library = SharedLibrary.read()
        let scenes = Scenes.all.enumerated().compactMap { i, scene -> WallpaperSettingsItem? in
            let id = "scene-\(i)"
            let entry = library.entries.first { $0.id == id }
            guard entry != nil || library.entries.isEmpty,   // removed in the app
                  let thumb = Bundle.main.url(forResource: id, withExtension: "png") else { return nil }
            return item(id, entry?.name ?? scene.name, thumb)
        }
        let videos = library.entries.compactMap { entry -> WallpaperSettingsItem? in
            guard entry.file != nil, let thumb = SharedLibrary.thumbnail(entry.id) else { return nil }
            return item(entry.id, entry.name, thumb)
        }
        log.notice("settings ready, \(scenes.count) scenes, \(videos.count) videos, shared folder \(SharedLibrary.folder != nil)")
        var groups: [WallpaperSettingsGroup] = []
        if !scenes.isEmpty {
            groups.append(WallpaperSettingsGroup(id: .init("com.dlundh.DanielWallspace.scenes"), localizedName: "DanielWallspace",
                                                 systemImageName: nil, items: scenes))
        }
        if !videos.isEmpty {
            groups.append(WallpaperSettingsGroup(id: .init("com.dlundh.DanielWallspace.videos"), localizedName: "DanielWallspace Videos",
                                                 systemImageName: nil, items: videos))
        }
        // With .default, macOS saves this list to disk and keeps using it, even across versions of the app.
        return WallpaperSettingsViewModel(groups: groups, refreshPolicy: .discretionary)
    }

    private nonisolated func item(_ id: String, _ name: String, _ thumbnail: URL) -> WallpaperSettingsItem {
        WallpaperSettingsItem(id: .init(id), localizedName: name, thumbnail: .image(url: thumbnail),
                              configurationData: Data(id.utf8), isDownloaded: true, options: { [] })
    }
}

final class SceneWallpaperRenderer: MetalWallpaper.Renderer {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let library: MTLLibrary
    private var pipeline: (format: MTLPixelFormat, state: MTLRenderPipelineState)?
    private let scene: Int
    private var time: Double = 20

    static func scene(from data: Data) -> Int {
        let id = String(decoding: data, as: UTF8.self)
        return Scenes.all.indices.first { "scene-\($0)" == id } ?? 0
    }

    init(device: any MTLDevice, descriptor: WallpaperDescriptor) throws {
        guard let queue = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        self.device = device
        self.queue = queue
        library = try device.makeLibrary(source: Scenes.shader, options: nil)
        scene = Self.scene(from: descriptor.configuration)
    }

    func setSize(pixelWidth: Int, pixelHeight: Int, pointScale: CGFloat) throws {}

    func update(_ state: MetalWallpaper.WallpaperUpdateState) {
        time += min(state.realDeltaTime, 0.25) * state.movementSpeed
    }

    func draw(in texture: any MTLTexture, applyCommit: (any MTLCommandBuffer) -> Void) throws {
        if pipeline?.format != texture.pixelFormat {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "vmain")
            d.fragmentFunction = library.makeFunction(name: "fmain")
            d.colorAttachments[0].pixelFormat = texture.pixelFormat
            pipeline = (texture.pixelFormat, try device.makeRenderPipelineState(descriptor: d))
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let pipeline, let buffer = queue.makeCommandBuffer(),
              let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { throw CocoaError(.featureUnsupported) }
        var u = Uniforms(res: [Float(texture.width), Float(texture.height)], time: Float(time), scene: Int32(scene))
        e.setRenderPipelineState(pipeline.state)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        applyCommit(buffer)
    }
}
