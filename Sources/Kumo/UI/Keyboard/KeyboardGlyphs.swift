import AppKit
import Metal

/// Store outlines as a single mask texture. Every glyph has its own plane in
/// model space, so the depth test hides lettering behind neighbouring caps.
struct KeyboardGlyphs {
    struct Quad {
        let tile: Int
        let corners: [Point3]
        let light: String?
        let ink: Ink
        let bezel: Bool
        let capID: String?
    }
    struct Vertex {
        let point, uv: SIMD4<Float>
    }
    let texture: MTLTexture
    let quads: [Quad]
    let marks: [String: [Quad]]
    static let bindingInk: Float = 9
    private static let tile = 128
    private static let columns = 16
    private static let rows = 9

    init?(device: MTLDevice, apple: AppleKeyboard? = nil) {
        let tile = Self.tile
        let width = Self.columns * tile
        let height = Self.rows * tile
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        var cells: [Quad] = []
        var marks: [String: [Quad]] = [:]
        var templates: [SIMD2<Double>: Int] = [:]
        var count = 0
        func add(_ path: CGPath, origin: Point3, slope: Double, ink: Ink, light: String? = nil, bezel: Bool = false,
                 key: String? = nil, legend: String? = nil) {
            guard !path.isEmpty else { return }
            let box = path.boundingBoxOfPath.insetBy(dx: -0.25, dy: -0.25)
            let corners = [box.minY, box.maxY].flatMap { dy in
                [box.minX, box.maxX].map { dx in origin + Point3(dx, dy, dy * slope) }
            }
            // Share one mask for all keycaps with the same footprint.
            let size = SIMD2(Double(box.width), Double(box.height))
            let index = key == nil ? count : templates[size] ?? count
            let quad = Quad(tile: index, corners: corners, light: light, ink: ink, bezel: bezel, capID: key ?? legend)
            if let key {
                marks[key, default: []].append(quad)
                if index != count { return }
                templates[size] = index
            } else {
                cells.append(quad)
            }
            count += 1
            let x = index % Self.columns * tile
            let y = index / Self.columns * tile
            context.saveGState()
            context.translateBy(x: CGFloat(x), y: CGFloat(y))
            context.scaleBy(x: CGFloat(tile) / box.width, y: CGFloat(tile) / box.height)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.addPath(path)
            context.fillPath()
            context.restoreGState()
        }
        for key in apple?.keys ?? KeyboardLayout.standard.keys {
            add(KeyLegend.path(for: key), origin: key.labelCenter, slope: key.pitch, ink: .control, legend: key.id)
            add(key.capSurface, origin: key.labelCenter, slope: key.pitch, ink: .control, key: key.id)
            add(key.bindingMark, origin: key.labelCenter, slope: key.pitch, ink: .control, key: key.id)
        }
        for led in apple == nil ? KeyboardLayout.standard.indicators : [] {
            let center = Point3(led.center.x, led.center.y, KeyboardLayout.deck(at: led.center.y) + 0.06)
            let w = led.width - 0.9
            let h = led.height - 0.9
            let lens = CGPath(
                roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h),
                cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)
            add(lens, origin: center, slope: KeyboardLayout.slope, ink: .selected, light: led.key, bezel: true)
            add(
                KeyLegend.lettering(led.label, 3.72, y: 6.65, maxWidth: 21.5, weight: .medium),
                origin: center, slope: KeyboardLayout.slope, ink: .seam, bezel: true)
        }
        guard count <= Self.columns * Self.rows else { return nil }
        self.marks = marks
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: descriptor), let data = context.data else { return nil }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
            withBytes: data, bytesPerRow: width)
        self.texture = texture
        self.quads = cells
    }

    func vertices(projection: Projection, labels: Bool, lights: Set<String>, separation: Double = 0,
                  customized: Set<String> = [], press: KeyDepression? = nil) -> [Vertex] {
        guard projection.toward.z > 0.10 else { return [] }
        var result: [Vertex] = []
        result.reserveCapacity((quads.count + customized.count * 2) * 6)
        let cap = Point3(0, 0, KeyboardStack.Part.caps.lift(separation))
        let bezel = Point3(0, 0, KeyboardStack.Part.bezel.lift(separation) + KeyboardStack.lampHeight)
        func paint(_ quad: Quad, ink: Float, alpha: Float) {
            let index = quad.tile
            var shift = quad.bezel ? bezel : cap
            if let press, quad.capID == press.id { shift += press.offset }
            let points = quad.corners.map { SIMD4<Float>(SIMD3<Float>(projection.project($0 + shift)), 1) }
            for corner in [0, 1, 2, 2, 1, 3] {
                let x = Float(index % Self.columns + corner % 2) / Float(Self.columns)
                let y = Float(index / Self.columns + corner / 2) / Float(Self.rows)
                result.append(Vertex(point: points[corner], uv: SIMD4(x, 1 - y, ink, alpha)))
            }
        }
        if let press, let surface = marks[press.id]?.first {
            paint(surface, ink: 8, alpha: Float(press.amount) * 0.32)
        }
        for key in customized {
            guard let pair = marks[key] else { continue }
            paint(pair[0], ink: Self.bindingInk, alpha: 0.28)
            paint(pair[1], ink: Self.bindingInk, alpha: 1)
        }
        for quad in quads where labels || quad.light != nil {
            let off = quad.light.map { !lights.contains($0) } ?? false
            paint(quad, ink: Float((off ? Ink.section : quad.ink).rawValue), alpha: off ? 0.23 : 1)
        }
        return result
    }
}
