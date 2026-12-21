import Foundation
import simd

/// The on-screen depth buffer is ideal for hit tests but an exported vector
/// drawing needs visibility boundaries independent of pixel size.
enum VisibleEdges {
    private struct Triangle {
        let a, b, c, normal: Point3
        let minX, minY, maxX, maxY: Double

        init(_ a: Point3, _ b: Point3, _ c: Point3) {
            self.a = a
            self.b = b
            self.c = c
            normal = simd_cross(b - a, c - a)
            minX = min(a.x, b.x, c.x)
            minY = min(a.y, b.y, c.y)
            maxX = max(a.x, b.x, c.x)
            maxY = max(a.y, b.y, c.y)
        }

        /// Clip P(t) against three projected edges and the plane of the face.
        /// The remaining interval lies behind this triangle.
        func occlusion(_ p: Point3, _ q: Point3) -> ClosedRange<Double>? {
            if max(p.x, q.x) < minX || min(p.x, q.x) > maxX || max(p.y, q.y) < minY || min(p.y, q.y) > maxY {
                return nil
            }
            var lo = 0.0
            var hi = 1.0
            func clip(_ u: Double, _ v: Double) -> Bool {
                if u < 0 && v < 0 { return false }
                if u < 0 { lo = max(lo, u / (u - v)) }
                if v < 0 { hi = min(hi, u / (u - v)) }
                return hi > lo
            }
            func side(_ first: Point3, _ second: Point3) -> Bool {
                let delta = second - first
                func cross(_ point: Point3) -> Double {
                    delta.x * (point.y - first.y) - delta.y * (point.x - first.x)
                }
                return clip(cross(p), cross(q))
            }
            let bias = normal.z * 0.0001
            guard clip(simd_dot(normal, a - p) - bias, simd_dot(normal, a - q) - bias),
                side(a, b), side(b, c), side(c, a)
            else { return nil }
            return lo...hi
        }
    }

    static func trace(_ frame: Frame) -> [Stroke2D] {
        let shell = frame.shell
        let points = frame.projection.projected
        let faces = shell.faces.map { Triangle(points[$0.a], points[$0.b], points[$0.c]) }
        var edges = shell.strokes
        for crease in shell.creases where faces[crease.first].normal.z * faces[crease.second].normal.z < 0 {
            edges.append(Edge(a: crease.a, b: crease.b, ink: .rim, key: crease.key))
        }
        // Bound the candidate list on both axes. A column alone can include
        // every switch, contact, through-hole and keycap along the stack.
        func cell(_ x: Double) -> Int { Int(x / 20) }
        let stride = cell(frame.projection.size.width) + 1
        var bins = Array(repeating: [Int](), count: stride * (cell(frame.projection.size.height) + 1))
        for (i, face) in faces.enumerated() where face.normal.z > 0.000001 {
            for y in cell(face.minY)...cell(face.maxY) {
                for x in cell(face.minX)...cell(face.maxX) { bins[y * stride + x].append(i) }
            }
        }
        var seen = Array(repeating: -1, count: faces.count)
        var result = [Stroke2D]()
        var intervals = [ClosedRange<Double>]()
        nextEdge: for (index, edge) in edges.enumerated() {
            let p = points[edge.a]
            let q = points[edge.b]
            let length = hypot(p.x - q.x, p.y - q.y)
            guard length > 0.001 else { continue }
            intervals.removeAll(keepingCapacity: true)
            for y in cell(min(p.y, q.y))...cell(max(p.y, q.y)) {
                for x in cell(min(p.x, q.x))...cell(max(p.x, q.x)) {
                    for i in bins[y * stride + x] where seen[i] != index {
                        seen[i] = index
                        if let hidden = faces[i].occlusion(p, q) {
                            if hidden.lowerBound == 0 && hidden.upperBound == 1 { continue nextEdge }
                            intervals.append(hidden)
                        }
                    }
                }
            }
            func draw(_ lo: Double, _ hi: Double) {
                guard (hi - lo) * length > 0.001 else { return }
                let a = p + (q - p) * lo
                let b = p + (q - p) * hi
                result.append(
                    Stroke2D(
                        a: CGPoint(x: a.x, y: a.y), b: CGPoint(x: b.x, y: b.y),
                        ink: edge.ink, key: edge.key, sourceVertex: edge.a))
            }
            var start = 0.0
            for interval in intervals.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                draw(start, interval.lowerBound)
                start = max(start, interval.upperBound)
            }
            draw(start, 1)
        }
        return result
    }
}
