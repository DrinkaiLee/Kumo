import AppKit
import Metal
import QuartzCore

/// No display loop when idle. Reuse the same mesh, pipelines and depth buffer
/// for all frames of a move, and upload just the projected points per frame.
final class WireRenderer {
    private final class Pipelines {
        static let shared = try? Pipelines()
        let device: MTLDevice
        let queue: MTLCommandQueue
        let depth, stroke, glyph: MTLRenderPipelineState
        let write, visible, hidden: MTLDepthStencilState
        let samples: Int
        let glyphs: KeyboardGlyphs?

        init?() throws {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
            self.device = device
            self.queue = queue
            let library = try device.makeLibrary(source: wireShaders, options: nil)
            let count = device.supportsTextureSampleCount(4) ? 4 : 1
            samples = count
            func pipeline(_ vertex: String, _ fragment: String?) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: vertex)
                d.depthAttachmentPixelFormat = .depth32Float
                d.rasterSampleCount = count
                let target = d.colorAttachments[0]!
                target.pixelFormat = .bgra8Unorm
                if let fragment {
                    d.fragmentFunction = library.makeFunction(name: fragment)
                    target.isBlendingEnabled = true
                    target.sourceRGBBlendFactor = .sourceAlpha
                    target.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    target.sourceAlphaBlendFactor = .one
                    target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                } else {
                    target.writeMask = []
                }
                return try device.makeRenderPipelineState(descriptor: d)
            }
            func depthState(_ test: MTLCompareFunction, _ write: Bool) -> MTLDepthStencilState? {
                let d = MTLDepthStencilDescriptor()
                d.isDepthWriteEnabled = write
                d.depthCompareFunction = test
                return device.makeDepthStencilState(descriptor: d)
            }
            depth = try pipeline("depthVertex", nil)
            stroke = try pipeline("wireVertex", "wireColor")
            glyph = try pipeline("glyphVertex", "glyphColor")
            guard let write = depthState(.greaterEqual, true), let visible = depthState(.greaterEqual, false),
                let hidden = depthState(.less, false)
            else { return nil }
            self.write = write
            self.visible = visible
            self.hidden = hidden
            glyphs = KeyboardGlyphs(device: device)
        }
    }

    static func warm() {
        DispatchQueue.global(qos: .utility).async { _ = Pipelines.shared }
    }

    private let keyboardGlyphs: KeyboardGlyphs?
    private let gpu: Pipelines
    private let faces, lines: MTLBuffer
    private let indexCount, lineCount, outlineCount: Int
    private let keyboard: Bool
    private var depth, color: MTLTexture?
    private var surface: CAMetalLayer?
    private let day, night: [SIMD4<Float>]

    init?(shell: Shell, keyboard: Bool, switchVertices: Range<Int>? = nil, apple: AppleKeyboard? = nil) {
        guard let gpu = Pipelines.shared else { return nil }
        if let apple {
            keyboardGlyphs = KeyboardGlyphs(device: gpu.device, apple: apple)
        } else {
            keyboardGlyphs = keyboard ? gpu.glyphs : nil
        }
        guard !keyboard || keyboardGlyphs != nil else { return nil }
        self.gpu = gpu
        self.keyboard = keyboard
        let indices = shell.faces.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
        // The combined model contains both actuator accents and functional
        // indicator LEDs. Assign a private palette slot only to the former.
        var edges = shell.strokes.map { edge -> SIMD4<UInt32> in
            let actuator = edge.ink == .selected && switchVertices?.contains(edge.a) == true
            return SIMD4(UInt32(edge.a), UInt32(edge.b), actuator ? 8 : UInt32(edge.ink.rawValue), 0)
        }
        lineCount = edges.count
        edges += shell.creases.map {
            SIMD4<UInt32>(UInt32($0.a), UInt32($0.b), UInt32($0.first), UInt32($0.second + 1))
        }
        outlineCount = edges.count
        indexCount = indices.count
        guard !edges.isEmpty, !indices.isEmpty,
            let faces = gpu.device.makeBuffer(bytes: indices, length: 4 * indices.count),
            let lines = gpu.device.makeBuffer(bytes: edges, length: 16 * edges.count)
        else { return nil }
        self.faces = faces
        self.lines = lines
        func palette(_ dark: Bool) -> [SIMD4<Float>] {
            let colors: [String] =
                keyboard
                ? (dark ? KeyboardArtwork.night : KeyboardArtwork.day)
                : (dark
                    ? ["#9DBBD5", "#9EBDD8", "#BED3E8", "#ECF6FF", "#99BBD5", "#FFFFFF", "#6BCCFF"]
                    : ["#62819F", "#506D8B", "#375273", "#152D4A", "#3E6489", "#0C233F", "#0061C8"])
            let widths: [CGFloat] = keyboard ? KeyboardArtwork.weights : [0.7, 0.7, 1, 1.4, 1, 1.35, 2.3]
            return zip(colors + [dark ? "#9AB9D5" : "#416383"], widths + [0.68]).map { color, width in
                let a = KeyboardArtwork.color(color).components!
                return SIMD4(Float(a[0]), Float(a[1]), Float(a[2]), Float(width))
            }
        }
        day = palette(false)
        night = palette(true)
    }

    struct Style {
        let dark: Bool
        var grid = true
        var hidden = false
        var labels = true
        var lights: Set<String> = []
        var customized: Set<String> = []
        var press: KeyDepression?
        var keycaps = true
        var separation = 0.0
        var kind: SwitchKind?
    }

    private func attachment(_ format: MTLPixelFormat, matching target: MTLTexture) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: target.width, height: target.height, mipmapped: false)
        d.textureType = gpu.samples > 1 ? .type2DMultisample : .type2D
        d.sampleCount = gpu.samples
        d.storageMode = .private
        d.usage = .renderTarget
        return gpu.device.makeTexture(descriptor: d)
    }

    /// The same pass can render to an offscreen texture for regression tests.
    func encode(_ p: Projection, style: Style, in rect: CGRect, target: MTLTexture) -> MTLCommandBuffer? {
        if depth?.width != target.width || depth?.height != target.height {
            depth = attachment(.depth32Float, matching: target)
            if gpu.samples > 1 { color = attachment(.bgra8Unorm, matching: target) }
        }
        guard let depth, gpu.samples == 1 || color != nil,
            let buffer = gpu.queue.makeCommandBuffer()
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        let canvas = pass.colorAttachments[0]!
        canvas.texture = color ?? target
        canvas.loadAction = .clear
        canvas.clearColor = MTLClearColorMake(0, 0, 0, 0)
        canvas.storeAction = color == nil ? .store : .multisampleResolve
        if color != nil { canvas.resolveTexture = target }
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 0
        pass.depthAttachment.storeAction = .dontCare
        let vertices = p.projected.map { SIMD4<Float>(SIMD3<Float>($0), 1) }
        guard let points = gpu.device.makeBuffer(bytes: vertices, length: vertices.count * 16),
            let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return nil }
        encoder.setViewport(
            MTLViewport(
                originX: rect.minX, originY: rect.minY,
                width: rect.width, height: rect.height, znear: 0, zfar: 1))
        var scale = SIMD4<Float>(
            Float(2 / p.size.width), Float(-2 / p.size.height),
            Float(0.00075 / p.pixelsPerMM), 1)
        encoder.setVertexBuffer(points, offset: 0, index: 0)
        encoder.setVertexBytes(&scale, length: 16, index: 1)
        encoder.setRenderPipelineState(gpu.depth)
        encoder.setDepthStencilState(gpu.write)
        encoder.setDepthBias(-0.000001, slopeScale: -0.7, clamp: -0.003)
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: indexCount, indexType: .uint32,
            indexBuffer: faces, indexBufferOffset: 0)
        encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
        encoder.setRenderPipelineState(gpu.stroke)
        encoder.setVertexBuffer(faces, offset: 0, index: 2)
        encoder.setVertexBuffer(lines, offset: 0, index: 3)
        var palette = style.dark ? night : day
        var actuator = palette[Ink.selected.rawValue]
        if let kind = style.kind {
            let rgb = KeyboardArtwork.color(kind.accent(dark: style.dark)).components!
            actuator = SIMD4<Float>(Float(rgb[0]), Float(rgb[1]), Float(rgb[2]), 1.5)
            if !style.keycaps { palette[Ink.selected.rawValue] = actuator }
        }
        if keyboard {
            palette.append(actuator)
            let rgb = KeyboardArtwork.bindingColor(dark: style.dark).components!
            palette.append(SIMD4(Float(rgb[0]), Float(rgb[1]), Float(rgb[2]), 1))
        }
        if !style.grid { palette[0].w = 0 }
        palette.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 4) }
        if style.hidden {
            var hidden: UInt32 = 1
            encoder.setVertexBytes(&hidden, length: 4, index: 5)
            encoder.setDepthStencilState(gpu.hidden)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lineCount)
        }
        var visible: UInt32 = 0
        encoder.setVertexBytes(&visible, length: 4, index: 5)
        encoder.setDepthStencilState(gpu.visible)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: outlineCount)
        if keyboard, style.keycaps, let atlas = keyboardGlyphs {
            let quads = atlas.vertices(
                projection: p, labels: style.labels, lights: style.lights, separation: style.separation,
                customized: style.customized, press: style.press)
            if !quads.isEmpty, let data = gpu.device.makeBuffer(bytes: quads, length: quads.count * 32) {
                encoder.setRenderPipelineState(gpu.glyph)
                encoder.setFragmentTexture(atlas.texture, index: 0)
                encoder.setVertexBuffer(data, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: quads.count)
            }
        }
        encoder.endEncoding()
        return buffer
    }

    func present(_ projection: Projection, style: Style, in view: NSView, rect: CGRect) -> Bool {
        guard let parent = view.layer, let window = view.window, view.bounds.width > 1, view.bounds.height > 1 else {
            return false
        }
        let layer = surface ?? CAMetalLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if surface == nil {
            surface = layer
            layer.device = gpu.device
            layer.isOpaque = false
            layer.pixelFormat = .bgra8Unorm
            layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            layer.presentsWithTransaction = true
        }
        let ratio = min(window.backingScaleFactor, sqrt(6_000_000 / (view.bounds.width * view.bounds.height)))
        let size = CGSize(width: round(view.bounds.width * ratio), height: round(view.bounds.height * ratio))
        layer.frame = view.bounds
        if layer.drawableSize != size { layer.drawableSize = size }
        if layer.superlayer !== parent { parent.addSublayer(layer) }
        guard let drawable = layer.nextDrawable(),
            let buffer = encode(
                projection, style: style, in: rect.applying(CGAffineTransform(scaleX: ratio, y: ratio)),
                target: drawable.texture)
        else {
            hide()
            return false
        }
        buffer.commit()
        buffer.waitUntilScheduled()
        drawable.present()
        return true
    }

    /// Both drawables must already be presented in the same viewport. Animate
    /// the actual layers so Core Animation never snapshots an empty Metal view.
    func crossfade(from previous: WireRenderer) -> CALayer? {
        guard let old = previous.surface, let next = surface, old.superlayer === next.superlayer else {
            previous.hide()
            return nil
        }
        previous.surface = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { old.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.duration = 0.22
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        let start = old.presentation()?.opacity ?? 1
        fade.fromValue = start
        fade.toValue = 0
        old.opacity = 0
        old.add(fade, forKey: "board")
        fade.fromValue = 1 - start
        fade.toValue = 1
        next.add(fade, forKey: "board")
        CATransaction.commit()
        return old
    }

    func finishBlend() {
        surface?.removeAnimation(forKey: "board")
    }

    func hide() {
        surface?.removeFromSuperlayer()
        surface = nil
        depth = nil
        color = nil
    }
}
