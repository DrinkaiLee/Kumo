import Foundation
import simd

typealias Point3 = SIMD3<Double>
struct Face {
    let a, b, c: Int
    let key: String?
}
enum Ink: Int, CaseIterable {
    case section, texture, seam, rim, detail, control, selected
}
struct Edge {
    let a, b: Int
    let ink: Ink
    let key: String?
}
struct Crease {
    let a, b: Int
    let first, second: Int
    let key: String?
}
struct Shell {
    /// Optional shared camera bounds for interchangeable parts in one assembly.
    var framing: [Point3]?
    var badges: [String: String] = [:]
    var points: [Point3] = []
    var faces: [Face] = []
    var strokes: [Edge] = []
    var creases: [Crease] = []
    var targets: [String: Point3] = [:]
    /// Moving pieces of one control, in the same index space as faces.
    var travelRanges: [String: [Range<Int>]] = [:]

    // Faces are used solely for silhouette extraction, hit tests and line occlusion.
    // Only authored seam / control curves and silhouettes are ever painted.
    mutating func line(_ input: [Point3], _ ink: Ink = .seam, _ key: String? = nil, loop: Bool = false) {
        guard input.count > 1 else { return }
        let offset = points.count
        points.append(contentsOf: input)
        for i in 0..<(input.count - (loop ? 0 : 1)) {
            strokes.append(.init(a: offset + i, b: offset + (i + 1) % input.count, ink: ink, key: key))
        }
    }

    mutating func surface(
        _ m: Int, _ n: Int, key: String? = nil, border: Ink? = nil,
        uLines: Int = 0, vLines: Int = 0, grid: Ink = .section,
        _ point: (Double, Double) -> Point3
    ) {
        let base = points.count
        func idx(_ i: Int, _ j: Int) -> Int { base + i * (n + 1) + j }
        for i in 0...m {
            for j in 0...n { points.append(point(Double(i) / Double(m), Double(j) / Double(n))) }
        }
        for i in 0...m {
            for j in 0...n {
                let a = idx(i, j)
                if i < m && j < n {
                    let b = idx(i + 1, j)
                    let c = idx(i + 1, j + 1)
                    faces.append(Face(a: a, b: b, c: c, key: key))
                    faces.append(Face(a: a, b: c, c: a + 1, key: key))
                }
                if i < m, let ink = (j == 0 || j == n) ? border : (vLines > 0 && j % vLines == 0 ? grid : nil) {
                    strokes.append(.init(a: a, b: idx(i + 1, j), ink: ink, key: key))
                }
                if j < n, let ink = (i == 0 || i == m) ? border : (uLines > 0 && i % uLines == 0 ? grid : nil) {
                    strokes.append(.init(a: a, b: a + 1, ink: ink, key: key))
                }
            }
        }
    }

    // Raised parts with a bevel around the cap. Coordinates are in the local
    // parameter space of their supporting shell, so the seam follows its curvature.
    mutating func panel(
        _ polygon: [(Double, Double)], height: Double, key: String? = nil,
        bevel: Double = 0.10, ink: Ink = .control, divisions: Int = 7,
        anchor: (Double, Double)? = nil, pivot: (Double, Double)? = nil, _ map: (Double, Double, Double) -> Point3
    ) {
        let ring = polygon.map { SIMD2($0.0, $0.1) }
        let center = pivot.map { SIMD2($0.0, $0.1) } ?? ring.reduce(.zero, +) / Double(ring.count)
        var boundary: [SIMD2<Double>] = []
        for i in ring.indices {
            for k in 0..<divisions {
                boundary.append(ring[i] + (ring[(i + 1) % ring.count] - ring[i]) * (Double(k) / Double(divisions)))
            }
        }
        func make(_ p: SIMD2<Double>, _ t: Double, _ h: Double) -> Point3 {
            let v = center + (p - center) * t
            return map(v.x, v.y, h)
        }
        let last = boundary.count
        let scales: [(Double, Double)] = [(1, -0.12), (1, height * 0.56), (1 - bevel, height)]
        for k in 0..<2 {
            let lo = scales[k]
            let hi = scales[k + 1]
            surface(last, 1, key: key) { u, v in
                let p = boundary[Int((u * Double(last)).rounded()) % last]
                return v == 0 ? make(p, lo.0, lo.1) : make(p, hi.0, hi.1)
            }
        }
        surface(last, 6, key: key) { u, v in
            make(boundary[Int((u * Double(last)).rounded()) % last], (1 - v) * (1 - bevel), height)
        }
        line(boundary.map { make($0, 1, 0) }, .seam, key, loop: true)
        line(boundary.map { make($0, 1, height * 0.56) }, ink, key, loop: true)
        line(boundary.map { make($0, 1 - bevel, height) }, .detail, key, loop: true)
        for p in ring { line([make(p, 1, height * 0.56), make(p, 1 - bevel, height)], .detail, key) }
        if let key { targets[key] = map(anchor?.0 ?? center.x, anchor?.1 ?? center.y, height) }
    }

    mutating func finish() {
        // Shared mesh edges whose incident faces point in opposite directions
        // in screen space are the view-dependent outline.
        var halves = [UInt64: Int]()
        for (i, f) in faces.enumerated() {
            for (a, b) in [(f.a, f.b), (f.b, f.c), (f.c, f.a)] {
                let packed = (UInt64(min(a, b)) << 32) | UInt64(max(a, b))
                if let other = halves.removeValue(forKey: packed) {
                    creases.append(.init(a: a, b: b, first: other, second: i, key: f.key))
                } else {
                    halves[packed] = i
                }
            }
        }
    }
}

func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func clamp(_ a: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, a)) }
func curve(_ count: Int, _ f: (Double) -> Point3) -> [Point3] { (0...count).map { f(Double($0) / Double(count)) } }
func roundedBox(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> [(Double, Double)] {
    var pts: [(Double, Double)] = []
    for corner in 0...3 {
        let a = Double(corner) * Double.pi / 2
        let cx = x + (corner == 0 || corner == 3 ? 1.0 : -1.0) * (w / 2 - r)
        let cy = y + (corner < 2 ? 1.0 : -1.0) * (h / 2 - r)
        for i in 0...5 {
            let t = a + Double(i) * Double.pi / 10
            pts.append((cx + r * cos(t), cy + r * sin(t)))
        }
    }
    return pts
}
