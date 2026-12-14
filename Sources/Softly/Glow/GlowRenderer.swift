import AppKit
import CoreText
import Metal
import MetalKit

/// What one frame of the glow draws.
struct GlowFrame {
    var look: GlowLook
    /// Window rectangles in the view's points, origin bottom-left (y up), at most six.
    var rects: [CGRect]
    var time: Double
    var level: Double
    var cover: Double = 0.55
    var radius: Double = 12
    var opacity: Double = 1
    /// Pattern cells scale with a preview tile, as on Omarchy.
    var cellScale: Double = 1
}

/// glow.metal (Omarchy's glow.frag, translated) on the Mac's GPU. The pipeline
/// is compiled once, in the background at launch, so the first dictation does
/// not wait for it.
@MainActor
final class GlowRenderer {
    static let shared = GlowRenderer()

    let device: MTLDevice? = MTLCreateSystemDefaultDevice()
    private(set) var pipeline: MTLRenderPipelineState?
    private(set) var queue: MTLCommandQueue?
    private(set) var sampler: MTLSamplerState?
    private var atlases: [[String]: MTLTexture] = [:]
    private var loading = false
    var onReady: [() -> Void] = []

    func prepare() {
        guard pipeline == nil, !loading, let device,
              let url = Bundle.main.url(forResource: "glow", withExtension: "metal"),
              let source = try? String(contentsOf: url, encoding: .utf8) else { return }
        loading = true
        queue = device.makeCommandQueue()
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        s.sAddressMode = .clampToEdge
        s.tAddressMode = .clampToEdge
        sampler = device.makeSamplerState(descriptor: s)
        Task.detached(priority: .userInitiated) {
            let state: MTLRenderPipelineState?
            do {
                let library = try await device.makeLibrary(source: source, options: nil)
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: "softly_glow_vertex")
                d.fragmentFunction = library.makeFunction(name: "main0")
                let c = d.colorAttachments[0]!
                c.pixelFormat = .bgra8Unorm
                // The shader writes premultiplied colour.
                c.isBlendingEnabled = true
                c.rgbBlendOperation = .add
                c.alphaBlendOperation = .add
                c.sourceRGBBlendFactor = .one
                c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                state = try await device.makeRenderPipelineState(descriptor: d)
            } catch {
                NSLog("Softly glow: shader did not compile: \(error)")
                state = nil
            }
            await MainActor.run {
                GlowRenderer.shared.pipeline = state
                GlowRenderer.shared.loading = false
                let waiting = GlowRenderer.shared.onReady
                GlowRenderer.shared.onReady = []
                waiting.forEach { $0() }
            }
        }
    }

    /// The characters a type look draws, one 40×64 cell each, white on black.
    func atlasTexture(_ glyphs: [String]) -> MTLTexture? {
        if let hit = atlases[glyphs] { return hit }
        guard let device else { return nil }
        let count = max(1, glyphs.count), cellW = 40, cellH = 64
        let width = cellW * count
        var pixels = [UInt8](repeating: 0, count: width * cellH)
        let font = NSFont(name: "JetBrainsMono-Bold", size: 44) ?? .monospacedSystemFont(ofSize: 44, weight: .bold)
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: cellH, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.setFillColor(gray: 1, alpha: 1)
            for (i, glyph) in glyphs.enumerated() where glyph != " " {
                // Drawn in the context's fill colour (white); missing characters fall back to other fonts.
                let text = NSAttributedString(string: glyph, attributes: [
                    .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])
                let line = CTLineCreateWithAttributedString(text)
                var ascent: CGFloat = 0, descent: CGFloat = 0
                let advance = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
                // Centred in the cell like Qt's AlignHCenter | AlignVCenter.
                let x = CGFloat(i * cellW) + (CGFloat(cellW) - CGFloat(advance)) / 2
                let y = (CGFloat(cellH) - (ascent + descent)) / 2 + descent
                ctx.textPosition = CGPoint(x: x, y: y)
                CTLineDraw(line, ctx)
            }
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: cellH, mipmapped: false)
        d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: d) else { return nil }
        // CGContext rows run top to bottom in memory, as the shader expects.
        texture.replace(region: MTLRegionMake2D(0, 0, width, cellH), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width)
        if atlases.count > 8 { atlases.removeAll() }
        atlases[glyphs] = texture
        return texture
    }

    /// glow.frag's uniform block as Metal lays it out (std140-compatible offsets).
    func uniformBytes(_ f: GlowFrame, size: CGSize) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 320)
        func put(_ v: Float, _ at: Int) { withUnsafeBytes(of: v) { bytes.replaceSubrange(at..<at + 4, with: $0) } }
        func put4(_ v: SIMD4<Float>, _ at: Int) { for i in 0..<4 { put(v[i], at + 4 * i) } }
        // qt_Matrix: identity (the vertex function does not use it).
        for i in 0..<4 { put(1, i * 20) }
        let L = f.look
        put(Float(f.opacity), 64)                      // qt_Opacity
        put(Float(size.width), 72); put(Float(size.height), 76) // uRes
        put(Float(f.time), 80)
        put(Float(f.level), 84)
        put(Float(L.strength), 88)
        put(Float(L.reach), 92)
        put(Float(L.turb), 96)
        put(Float((50 + L.scale * 330) * f.cellScale), 100)
        put(Float(L.drift), 104)
        put(Float(L.milk), 108)
        put(Float(L.texAmt), 112)
        put(Float(L.texSize), 116)
        put(Float(max(1, L.cell * f.cellScale)), 120)
        put(Float(f.radius), 124)
        put(Float(max(1, L.glyphs.count)), 128)
        put(Float(L.motion), 132)
        put(Float(f.cover), 136)
        put(Float(L.edges), 140)
        put(Float(L.tex), 144)
        put(Float(L.pal), 148)
        put(Float(L.shape), 152)
        for i in 0..<6 {
            let r = i < f.rects.count ? f.rects[i] : .zero
            put4(SIMD4(Float(r.minX), Float(r.minY), Float(r.width), Float(r.height)), 160 + 16 * i)
        }
        // uActA / uActB: which rectangles glow (all that are given).
        for i in 0..<6 { put(i < f.rects.count ? 1 : 0, (i < 3 ? 256 : 272) + 4 * (i % 3)) }
        let a = L.colA.glowRGB, b = L.colB.glowRGB
        put4(SIMD4(a.x, a.y, a.z, 1), 288)
        put4(SIMD4(b.x, b.y, b.z, 1), 304)
        return bytes
    }

    /// Draws one frame into the view's drawable; false while the shader is still compiling.
    @discardableResult
    func draw(_ frame: GlowFrame, in view: MTKView) -> Bool {
        guard let pipeline, let queue, let sampler,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let atlas = atlasTexture(frame.look.glyphs),
              let buffer = queue.makeCommandBuffer() else { return false }
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        if frame.opacity > 0.001, !frame.rects.isEmpty {
            var u = uniformBytes(frame, size: view.bounds.size)
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&u, length: u.count, index: 0)
            encoder.setFragmentTexture(atlas, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
        return true
    }
}

extension GlowRenderer {
    /// One frame drawn offscreen over a dark stand-in window, for the
    /// `--glow-sheet` check (no screen recording permission needed).
    func image(_ frame: GlowFrame, size: CGSize, scale: CGFloat = 2) -> CGImage? {
        guard let device, let pipeline, let queue, let sampler, let atlas = atlasTexture(frame.look.glyphs) else { return nil }
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let target = device.makeTexture(descriptor: d), let buffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0x0d / 255.0, green: 0x12 / 255.0, blue: 0x1c / 255.0, alpha: 1)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var u = uniformBytes(frame, size: size)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: u.count, index: 0)
        encoder.setFragmentTexture(atlas, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        target.getBytes(&pixels, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// A transparent Metal view the glow draws into, frame by frame, from `frameSource`.
final class GlowMetalView: MTKView, MTKViewDelegate {
    var frameSource: (() -> GlowFrame?)?
    /// For `--glow-live`: frames drawn, and the brightest coverage seen in one.
    private(set) var framesDrawn = 0
    private(set) var peakCoverage = 0.0
    var measure = false

    init() {
        super.init(frame: .zero, device: MainActor.assumeIsolated { GlowRenderer.shared.device })
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        layer?.isOpaque = false
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        preferredFramesPerSecond = 60
        enableSetNeedsDisplay = false
        isPaused = true
        delegate = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    /// Share of pixels with any glow on them (needs framebufferOnly off).
    private func sample(_ texture: MTLTexture) {
        guard !texture.isFramebufferOnly, let queue = GlowRenderer.shared.queue,
              let buffer = queue.makeCommandBuffer() else { return }
        buffer.addCompletedHandler { _ in
            let w = texture.width, h = texture.height, step = 8
            var row = [UInt8](repeating: 0, count: w * 4)
            var lit = 0, total = 0
            for y in stride(from: 0, to: h, by: step) {
                texture.getBytes(&row, bytesPerRow: w * 4, from: MTLRegionMake2D(0, y, w, 1), mipmapLevel: 0)
                for x in stride(from: 0, to: w, by: step) { total += 1; if row[x * 4 + 3] > 8 { lit += 1 } }
            }
            let share = total > 0 ? Double(lit) / Double(total) : 0
            DispatchQueue.main.async { [weak self] in self.map { $0.peakCoverage = max($0.peakCoverage, share) } }
        }
        buffer.commit()
    }

    func draw(in view: MTKView) {
        MainActor.assumeIsolated {
            guard let frame = frameSource?() else { return }
            let texture = currentDrawable?.texture
            if GlowRenderer.shared.draw(frame, in: self) { framesDrawn += 1 }
            if measure, let texture, framesDrawn % 10 == 0 { sample(texture) }
        }
    }
}
