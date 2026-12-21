import Cocoa
import simd

enum Pose: String, CaseIterable {
    case iso = "立体"
    case top = "俯视"
    case left = "左侧"
    case right = "右侧"
    case bottom = "底面"
    var angles: (Double, Double) {
        switch self {
        case .iso: return (35, 49)
        case .top: return (0, 90)
        case .left: return (90, 0)
        case .right: return (-90, 0)
        case .bottom: return (180, -90)
        }
    }
}
struct Orbit: Equatable {
    var yaw = Pose.iso.angles.0
    var elevation = Pose.iso.angles.1
    var zoom = 1.0
    var pan = CGPoint.zero
    var pose: Pose? = .iso
    mutating func choose(_ p: Pose) {
        (yaw, elevation) = p.angles
        pose = p
        pan = .zero
        zoom = 1.0
    }
    /// The keyboard's wide aspect needs a shallower yaw than the mouse.
    static func keyboard(_ pose: Pose) -> Orbit {
        var orbit = Orbit()
        orbit.choose(pose)
        if pose == .iso { orbit.yaw = 13; orbit.elevation = 56 }
        return orbit
    }
    var keyboardEye: Double? {
        // Approach the orthographic plan and profile views continuously.
        let tilt = abs(elevation)
        let t = clamp(min(tilt / 28, (90 - tilt) / 34))
        return t < 0.0001 ? nil : 1180 / (t * t * (3 - 2 * t))
    }
    var keyboardSize: CGSize {
        let t = clamp((90 - abs(elevation)) / 34)
        return CGSize(width: 1720, height: 600 + 296 * t * t * (3 - 2 * t))
    }
    var centered: Orbit {
        var orbit = self
        orbit.zoom = 1
        orbit.pan = .zero
        return orbit
    }
    // The canvas is flipped, so upward movement already has a negative Y.
    // For a point facing the viewer, screen Y grows with elevation.
    mutating func drag(dx: Double, dy: Double, panning: Bool, in size: CGSize) {
        if panning {
            pan = CGPoint(
                x: clamp(pan.x + dx, -size.width * 0.56, size.width * 0.56),
                y: clamp(pan.y + dy, -size.height * 0.56, size.height * 0.56))
        } else {
            rotate(dx * 0.42, dy * 0.43)
        }
    }
    mutating func rotate(_ dx: Double, _ dy: Double) {
        yaw = (yaw + dx).truncatingRemainder(dividingBy: 360)
        elevation = clamp(elevation + dy, -90, 90)
        pose = nil
    }
}

struct Projection {
    let horizontal, vertical, toward: Point3
    let center: CGPoint
    let pixelsPerMM: Double
    let size: CGSize
    private(set) var projected: [Point3]
    private(set) var targets: [String: Point3]
    private let midpoint: Point3
    private let eyeDistance: Double?

    // Depth is divided by the same w as x and y. Its screen-space
    // interpolation then stays linear for triangle and edge occlusion.
    private static func camera(_ p: Point3, _ h: Point3, _ v: Point3, _ z: Point3, _ eye: Double?) -> Point3 {
        let local = Point3(simd_dot(p, h), simd_dot(p, v), simd_dot(p, z))
        guard let eye else { return local }
        return local * (eye / (eye - local.z))
    }

    func project(_ point: Point3) -> Point3 {
        let local = Self.camera(point, horizontal, vertical, toward, eyeDistance)
        return (local - midpoint) * pixelsPerMM + Point3(center.x, center.y, 0)
    }

    /// Retain the original camera fit even for keys at the edge of the board.
    func moving(_ key: String, in shell: Shell, by delta: Point3) -> Self {
        guard let ranges = shell.travelRanges[key], delta != .zero else { return self }
        var shifted = self
        for range in ranges {
            for i in range { shifted.projected[i] = project(shell.points[i] + delta) }
        }
        if let target = shell.targets[key] { shifted.targets[key] = project(target + delta) }
        return shifted
    }

    init(_ shell: Shell, _ size: CGSize, _ view: Orbit, labels: Bool, eyeDistance: Double? = nil) {
        self.size = size
        self.eyeDistance = eyeDistance
        let a = view.yaw * .pi / 180
        let e = view.elevation * .pi / 180
        let h = Point3(cos(a), sin(a), 0)
        let v = Point3(-sin(a) * sin(e), cos(a) * sin(e), -cos(e))
        let z = Point3(-sin(a) * cos(e), cos(a) * cos(e), sin(e))
        horizontal = h
        vertical = v
        toward = z
        func local(_ p: Point3) -> Point3 {
            Self.camera(p, h, v, z, eyeDistance)
        }
        let raw = shell.points.map(local)
        var lo = Point3(repeating: Double.infinity)
        var hi = -lo
        for p in shell.framing?.map(local) ?? raw {
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        let box = hi - lo
        // Interpolate the two margins as annotations change sides.
        let rail = clamp((abs(h.y) - 0.46) / 0.11)
        let padX: Double = labels ? mix(160, 90, rail) : 90
        let padY: Double = labels ? mix(54, 118, rail) : 54
        let scale = min(max(100, size.width - padX) / box.x, max(100, size.height - padY) / box.y) * view.zoom
        let middle = (lo + hi) * 0.5
        midpoint = middle
        let origin = Point3(size.width / 2 + view.pan.x, size.height / 2 + view.pan.y, 0.0)
        func screen(_ p: Point3) -> Point3 { (p - middle) * scale + origin }
        center = CGPoint(x: origin.x, y: origin.y)
        pixelsPerMM = scale
        projected = raw.map(screen)
        targets = shell.targets.mapValues { screen(local($0)) }
    }
}

struct Stroke2D {
    var a, b: CGPoint
    var ink: Ink
    var key: String?
    var sourceVertex: Int = -1
}
struct Frame {
    let projection: Projection
    var visible: [Stroke2D] = []
    var hidden: [Stroke2D] = []
    private var depth: [Float]
    private var owner: [Int32]
    private let width, height: Int
    private let resolution: Double
    private var normals: [Double]
    let shell: Shell
    let epsilon: Double

    init(_ shell: Shell, size: CGSize, view: Orbit, labels: Bool, mesh: Bool, showHidden: Bool,
         eyeDistance: Double? = nil, traceStrokes: Bool = true, using prepared: Projection? = nil) {
        self.shell = shell
        projection = prepared ?? Projection(shell, size, view, labels: labels, eyeDistance: eyeDistance)
        resolution = min(1.45, 1300 / max(size.width, size.height, 1))
        width = max(1, Int(size.width * resolution) + 1)
        height = max(1, Int(size.height * resolution) + 1)
        epsilon = max(1.25, projection.pixelsPerMM * 0.32)
        depth = Array(repeating: -Float.infinity, count: width * height)
        owner = Array(repeating: -1, count: width * height)
        normals = Array(repeating: 0, count: shell.faces.count)
        let points = projection.projected
        for (i, f) in shell.faces.enumerated() {
            raster(points[f.a], points[f.b], points[f.c], i)
        }
        // Keyboard artwork clips its vector strokes against the actual
        // triangles. It needs this frame's depth and owner buffers only.
        guard traceStrokes else { return }
        for edge in shell.strokes where mesh || edge.ink != .section {
            trace(points[edge.a], points[edge.b], edge.ink, edge.key, showHidden, source: edge.a)
        }
        for crease in shell.creases {
            let l = normals[crease.first]
            let r = normals[crease.second]
            if l * r < 0 { trace(points[crease.a], points[crease.b], .rim, crease.key, false) }
        }
    }

    @inline(__always) private mutating func raster(_ a: Point3, _ b: Point3, _ c: Point3, _ i: Int) {
        let u = b - a
        let v = c - a
        let det = u.x * v.y - u.y * v.x
        normals[i] = det
        guard abs(det) > 0.00005 else { return }
        let r = resolution
        let minX = max(0, Int(ceil(min(a.x, b.x, c.x) * r)))
        let maxX = min(width - 1, Int(floor(max(a.x, b.x, c.x) * r)))
        let minY = max(0, Int(ceil(min(a.y, b.y, c.y) * r)))
        let maxY = min(height - 1, Int(floor(max(a.y, b.y, c.y) * r)))
        guard minX <= maxX && minY <= maxY else { return }
        let inv = 1.0 / (det * r)
        let d1 = v.y * inv
        let d2 = -u.y * inv
        let dx = Double(minX) - a.x * r
        for iy in minY...maxY {
            let dy = Double(iy) - a.y * r
            var t = dx * d1 - dy * v.x * inv
            var s = dx * d2 + dy * u.x * inv
            var idx = iy * width + minX
            for _ in minX...maxX {
                if min(t, s) >= (-0.00001) && t + s <= 1.00001 {
                    let z = Float(a.z + t * u.z + s * v.z)
                    if z > depth[idx] {
                        depth[idx] = z
                        owner[idx] = Int32(i)
                    }
                }
                t += d1
                s += d2
                idx += 1
            }
        }
    }
    func front(_ p: Point3) -> Bool {
        let x = Int((p.x * resolution).rounded())
        let y = Int((p.y * resolution).rounded())
        guard x >= 0 && x < width && y >= 0 && y < height else { return false }
        let i = y * width + x
        if p.z + epsilon >= Double(depth[i]) { return true }
        // A sample on a tangent contour can round into the next pixel.
        if x > 0 && y > 0 && x + 1 < width && y + 1 < height {
            return min(depth[i - 1], depth[i + 1], depth[i - width], depth[i + width]) == -Float.infinity
        }
        return false
    }
    func key(at p: CGPoint) -> String? {
        let x = Int((p.x * resolution).rounded())
        let y = Int((p.y * resolution).rounded())
        guard x >= 0 && x < width && y >= 0 && y < height else { return nil }
        // Rasterization and front() both evaluate at the nearest pixel centre.
        // Thin visible contours at grazing angles may lie between samples.
        let which = Int(owner[y * width + x])
        if which >= 0, let key = shell.faces[which].key { return key }
        let radius = Int(ceil(2.5 * resolution))
        var best = Double(radius * radius)
        var hit: String?
        for row in max(y - radius, 0)...min(y + radius, height - 1) {
            for col in max(x - radius, 0)...min(x + radius, width - 1) {
                let i = Int(owner[row * width + col])
                guard i >= 0, let key = shell.faces[i].key else { continue }
                let dx = p.x * resolution - Double(col)
                let dy = p.y * resolution - Double(row)
                let d = dx * dx + dy * dy
                if d < best {
                    best = d
                    hit = key
                }
            }
        }
        return hit
    }
    private mutating func trace(_ a: Point3, _ b: Point3, _ ink: Ink, _ key: String?, _ hiddenEdges: Bool,
                                source: Int = -1) {
        let diff = b - a
        let length = max(abs(diff.x), abs(diff.y))
        if length < 0.035 || max(a.x, b.x) < 0 || min(a.x, b.x) > projection.size.width || max(a.y, b.y) < 0
            || min(a.y, b.y) > projection.size.height
        {
            return
        }
        let steps = max(1, Int(ceil(length * 0.85)))
        var start = a
        var current = front(a + diff * (0.5 / Double(steps)))
        for i in 1...steps {
            let on = i == steps ? !current : front(a + diff * ((Double(i) + 0.5) / Double(steps)))
            if on != current {
                let end = a + diff * (Double(i) / Double(steps))
                let st = Stroke2D(
                    a: CGPoint(x: start.x, y: start.y), b: CGPoint(x: end.x, y: end.y), ink: ink, key: key,
                    sourceVertex: source)
                if current {
                    visible.append(st)
                } else if hiddenEdges && ink != .section && ink != .texture {
                    hidden.append(st)
                }
                start = end
                current = on
            }
        }
    }
}

extension Frame {
    /// The discontinuity between the z buffer and clear pixels closes the
    /// silhouette across separate lofts. The traces are ordered, then lightly
    /// smoothed in pixel space. Clipped viewport edges never get an outline.
    func outlines() -> [[CGPoint]] {
        var next = [Int: Int](minimumCapacity: 4000)
        let stride = width + 1
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where owner[row + x] >= 0 {
                let p = row + x
                let a = p + y
                if y > 0 && owner[p - width] < 0 { next[a] = a + 1 }
                if x < width - 1 && owner[p + 1] < 0 { next[a + 1] = a + stride + 1 }
                if y < height - 1 && owner[p + width] < 0 { next[a + stride + 1] = a + stride }
                if x > 0 && owner[p - 1] < 0 { next[a + stride] = a }
            }
        }
        var result = [[CGPoint]]()
        let initials = Set(next.keys).subtracting(next.values)
        func collect(_ index: Int) {
            var current = index
            var raw = [SIMD2<Double>]()
            while let j = next.removeValue(forKey: current) {
                let p = SIMD2(Double(current % stride) - 0.5, Double(current / stride) - 0.5)
                raw.append(p / resolution)
                current = j
                if j == index { break }
            }
            let n = raw.count
            guard n > 14 else { return }
            let loop = current == index
            var output = [CGPoint]()
            for i in 0..<(loop ? n + 1 : n) {
                var p = SIMD2<Double>.zero
                for j in -3...3 {
                    let k = loop ? (i + n + j) % n : min(n - 1, max(0, i + j))
                    p += raw[k]
                }
                output.append(CGPoint(x: p.x / 7, y: p.y / 7))
            }
            result.append(output)
        }
        for start in initials { collect(start) }
        while let i = next.keys.first { collect(i) }
        return result
    }
}
