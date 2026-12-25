import MetalKit

enum Tone: String, Codable, CaseIterable { case any, light, dark }

/// Original procedural wallpapers, drawn on the GPU.
enum Scenes {
    /// `fps` follows how fast each scene moves; every frame costs a fixed amount of CPU.
    /// `keywords` only help search. Append new scenes at the end: saved libraries refer to them by position.
    static let all: [(name: String, tone: Tone, fps: Int, keywords: String)] = [
        ("Slow Drift", .any, 12, "abstract clouds smoke warm calm"), ("Tidepool", .light, 20, "water ocean sea blue teal"),
        ("Embers", .dark, 20, "fire sparks night orange"), ("Contour Lines", .light, 12, "map topographic minimal green"),
        ("Far Rain", .dark, 24, "storm weather gray"), ("Ridge at Dusk", .dark, 10, "mountains sunset evening purple stars"),
        ("Northern Veil", .dark, 15, "aurora sky night green stars"), ("Paper Dunes", .light, 10, "desert sand waves beige warm"),
        ("Lantern Drift", .dark, 15, "lights festival glow gold night bokeh"), ("Ink Bloom", .light, 12, "ink paper abstract blue minimal"),
    ]

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 res; float time; int scene; };
    struct V { float4 pos [[position]]; };
    vertex V vmain(uint i [[vertex_id]]) {
        float2 p = float2((i << 1) & 2, i & 2);
        V o; o.pos = float4(p * 2.0 - 1.0, 0, 1); return o;
    }
    static float hash(float2 p) {
        p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y);
    }
    static float noise(float2 p) {
        float2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + float2(1,0)), f.x),
                   mix(hash(i + float2(0,1)), hash(i + float2(1,1)), f.x), f.y);
    }
    static float fbm(float2 p) {
        float v = 0, a = 0.5;
        for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; }
        return v;
    }
    static float3 drift(float2 p, float t) {
        float a = fbm(p * 1.3 + float2(t * 0.03, -t * 0.02));
        float b = fbm(p * 1.1 + a * 1.8 - t * 0.025);
        float3 c = mix(float3(0.09,0.13,0.28), float3(0.75,0.36,0.42), smoothstep(0.25,0.75,b));
        return mix(c, float3(0.97,0.76,0.52), smoothstep(0.55,0.9,a + b * 0.3));
    }
    static float3 tidepool(float2 p, float t) {
        float2 q = p * 4.0; float m = 0;
        for (int i = 0; i < 3; i++) {
            q += 0.5 * float2(sin(q.y * 1.3 + t * 0.35 + i), cos(q.x * 1.2 - t * 0.3 + i * 2));
            m += pow(1.0 - abs(sin(q.x + q.y * 0.6)), 5.0);
        }
        float3 c = mix(float3(0.42,0.76,0.76), float3(0.12,0.48,0.60), smoothstep(-0.6,0.7,p.y));
        return c + m * 0.16;
    }
    static float3 embers(float2 p, float t) {
        float3 c = mix(float3(0.05,0.02,0.05), float3(0.28,0.08,0.05), smoothstep(-0.2,0.7,p.y + fbm(p*2.0+t*0.05)*0.3));
        for (int l = 1; l < 5; l++) {
            float s = 4.0 + l * 3.0;
            float2 q = p * s + float2(sin(t * 0.2 + l) * 0.5, t * (0.25 + 0.08 * l));
            float2 id = floor(q); float h = hash(id + l * 11.0);
            float2 o = 0.3 + 0.4 * float2(h, fract(h * 37.0));
            float d = length(fract(q) - o);
            float on = step(0.72, h) * (0.55 + 0.45 * sin(t * (0.6 + h) + h * 40.0));
            c += on * float3(1.0,0.45,0.15) * 0.0035 / (d * d + 0.004) * 0.5 * smoothstep(0.3, 0.05, d);
        }
        return c;
    }
    static float3 contour(float2 p, float t) {
        float h = fbm(p * 1.6 + float2(t * 0.015, t * 0.01)) * 14.0;
        float w = fwidth(h) * 1.2;
        float line = 1.0 - smoothstep(0.0, w, abs(fract(h - 0.5) - 0.5));
        float3 c = mix(float3(0.95,0.92,0.85), float3(0.86,0.89,0.80), h / 14.0);
        return mix(c, float3(0.33,0.42,0.36), line * 0.65);
    }
    static float3 rain(float2 p, float t) {
        float3 c = mix(float3(0.10,0.15,0.20), float3(0.22,0.29,0.34), fbm(p * 1.5 + t * 0.02));
        for (int l = 0; l < 4; l++) {
            float s = 22.0 + l * 14.0;
            float2 q = float2(p.x * s + p.y * 1.5, p.y * 2.2 - t * (1.1 + l * 0.25));
            float col = floor(q.x); q.y += hash(float2(col, l)) * 9.0;
            float h = hash(float2(col, floor(q.y)));
            float2 f = fract(q);
            c += step(0.7, h) * smoothstep(0.12, 0.0, abs(f.x - 0.5)) * smoothstep(0.0,0.5,f.y) * smoothstep(0.55,0.5,f.y) * 0.13;
        }
        return c;
    }
    static float3 ridge(float2 p, float t) {
        float3 c = mix(float3(0.16,0.15,0.34), float3(0.93,0.55,0.42), smoothstep(-0.5,0.25,p.y));
        float2 sp = p * 45.0; float h = hash(floor(sp));
        c += step(0.975,h) * smoothstep(0.12,0.0,length(fract(sp)-0.5)) * smoothstep(0.0,-0.4,p.y) * (0.6+0.4*sin(t+h*90.0));
        for (int l = 0; l < 5; l++) {
            float y = -0.02 + l * 0.11 - 0.24 * fbm(float2(p.x * (1.2 + l * 0.35) + l * 7.3 + t * 0.004 * (l + 1), l));
            float3 r = mix(float3(0.58,0.36,0.46), float3(0.06,0.06,0.13), l / 4.0);
            r += 0.10 * fbm(p * 2.5 + float2(t * 0.04, 0)) * (1.0 - l / 5.0);
            c = mix(c, r, smoothstep(0.0, 0.004, p.y - y));
        }
        return c;
    }
    static float3 veil(float2 p, float t) {
        float up = 0.5 - p.y;
        float3 c = mix(float3(0.05,0.10,0.16), float3(0.01,0.02,0.07), up);
        float2 sp = p * 60.0; float h = hash(floor(sp));
        c += step(0.985,h) * smoothstep(0.10,0.0,length(fract(sp)-0.5)) * (0.5+0.3*sin(t*0.8+h*80.0));
        for (int l = 0; l < 3; l++) {
            float x = p.x * (1.1 + l * 0.35) + l * 3.7;
            float base = 0.30 + 0.13 * l + 0.20 * (fbm(float2(x + t * 0.03, l * 5.0 + t * 0.02)) - 0.5);
            float rays = 0.45 + 0.55 * noise(float2(x * 16.0 + t * 0.12, l * 9.0 + t * 0.05));
            float d = up - base;
            float g = smoothstep(-0.015, 0.03, d) * exp(-max(d, 0.0) * (5.5 - l)) * rays;
            c += g * mix(float3(0.15,0.85,0.52), float3(0.48,0.28,0.82), saturate(d * 2.6 + l * 0.12)) * (0.62 - 0.13 * l);
        }
        return c;
    }
    static float3 dunes(float2 p, float t) {
        float3 c = mix(float3(0.80,0.87,0.88), float3(0.98,0.92,0.82), smoothstep(-0.5,0.0,p.y));
        for (int l = 0; l < 6; l++) {
            float y = -0.16 + l * 0.115 + 0.075 * sin(p.x * (1.5 + l * 0.32) + l * 2.1 + t * 0.035 * (1.0 + l * 0.2))
                      + 0.03 * sin(p.x * (3.3 + l) - t * 0.03 + l);
            float d = p.y - y;
            float3 s = mix(float3(0.95,0.85,0.71), float3(0.77,0.54,0.38), l / 5.0);
            s *= 0.90 + 0.15 * exp(-max(d, 0.0) * 16.0);
            c = mix(c, c * 0.88, smoothstep(-0.035, 0.0, d) * (1.0 - step(0.0, d)));
            c = mix(c, s, smoothstep(0.0, 0.003, d));
        }
        return c;
    }
    static float3 lanterns(float2 p, float t) {
        float3 c = mix(float3(0.04,0.05,0.13), float3(0.16,0.09,0.17), smoothstep(-0.5,0.5,p.y));
        for (int l = 0; l < 4; l++) {
            float s = 7.0 - l * 1.5;
            float2 q = p * s + float2(l * 3.3 + 0.35 * sin(t * 0.12 + l), t * (0.05 + 0.03 * l));
            float2 id = floor(q); float h = hash(id + l * 17.0);
            float2 o = 0.35 + 0.3 * float2(h, fract(h * 53.0));
            float r = 0.10 + 0.12 * fract(h * 91.0);
            float d = length(fract(q) - o);
            float on = step(0.55, h) * (0.75 + 0.25 * sin(t * 0.5 + h * 50.0));
            float blur = 0.02 + 0.03 * l;
            float3 g = mix(float3(1.0,0.72,0.34), float3(0.98,0.44,0.30), fract(h * 29.0));
            c += on * g * (0.34 * smoothstep(r + blur, r - blur, d) + 0.16 * smoothstep(0.34, 0.0, d));
        }
        return c;
    }
    static float3 ink(float2 p, float t) {
        float2 q = p * 1.7;
        float2 w = float2(fbm(q + t * 0.02), fbm(q + 5.2 - t * 0.017));
        float f = fbm(q + 2.4 * w + float2(t * 0.012, 0));
        float d = smoothstep(0.46, 0.74, f);
        float edge = smoothstep(0.05, 0.0, abs(f - 0.50)) * 0.20;
        float3 paper = float3(0.955,0.945,0.92) - 0.02 * noise(p * 240.0);
        return mix(paper, mix(float3(0.32,0.47,0.62), float3(0.08,0.14,0.27), d), saturate(d * 0.92 + edge));
    }
    fragment float4 fmain(V in [[stage_in]], constant U &u [[buffer(0)]]) {
        float2 p = (in.pos.xy - 0.5 * u.res) / u.res.y;
        float3 c;
        switch (u.scene) {
            case 0: c = drift(p, u.time); break;
            case 1: c = tidepool(p, u.time); break;
            case 2: c = embers(p, u.time); break;
            case 3: c = contour(p, u.time); break;
            case 4: c = rain(p, u.time); break;
            case 5: c = ridge(p, u.time); break;
            case 6: c = veil(p, u.time); break;
            case 7: c = dunes(p, u.time); break;
            case 8: c = lanterns(p, u.time); break;
            default: c = ink(p, u.time); break;
        }
        c += (hash(in.pos.xy) - 0.5) / 255.0;
        return float4(saturate(c), 1);
    }
    """
}

struct Uniforms { var res: SIMD2<Float>; var time: Float; var scene: Int32 }

final class SceneRenderer: NSObject, MTKViewDelegate {
    static let device = MTLCreateSystemDefaultDevice()
    static let queue = device?.makeCommandQueue()
    static let pipeline: MTLRenderPipelineState? = {
        guard let device else { return nil }
        do {
            let lib = try device.makeLibrary(source: Scenes.shader, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "vmain")
            d.fragmentFunction = lib.makeFunction(name: "fmain")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try device.makeRenderPipelineState(descriptor: d)
        } catch { NSLog("DanielWallspace shader error: \(error)"); return nil }
    }()

    let scene: Int
    var speed: Float = 1
    private var time: Float = 20
    private var last: CFTimeInterval?
    init(scene: Int) { self.scene = scene }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        time += Float(min(now - (last ?? now), 0.25)) * speed   // no jump after a pause
        last = now
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = Self.queue?.makeCommandBuffer() else { return }
        Self.encode(buffer, pass, scene, view.drawableSize, time)
        buffer.present(drawable)
        buffer.commit()
    }

    private static func encode(_ b: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor,
                               _ scene: Int, _ size: CGSize, _ time: Float) {
        guard let pipeline, let e = b.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u = Uniforms(res: [Float(size.width), Float(size.height)], time: time, scene: Int32(scene))
        e.setRenderPipelineState(pipeline)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }

    static func snapshot(scene: Int, size: CGSize) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .shared
        guard let tex = device?.makeTexture(descriptor: d), let b = queue?.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tex
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        encode(b, pass, scene, size, 20)
        b.commit(); b.waitUntilCompleted()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let data = ctx.data else { return nil }
        tex.getBytes(data, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return ctx.makeImage()
    }
}
