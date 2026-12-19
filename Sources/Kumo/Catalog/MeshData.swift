import Foundation
import simd

struct ProfileError: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

/// Indexed geometry in millimetres. Flat tuples keep a full mouse in one portable JSON file.
/// Parts use a one-based index into keys, reserving zero for unlabelled shell surfaces.
struct MeshData: Codable {
    let points: [Double]
    let faces: [Int]
    let edges: [Int]
    let keys: [String]
    let anchors: [String: [Double]]

    func build(dimensions: [Double], targets: Set<String>) throws -> Shell {
        guard keys.count == targets.count, Set(keys) == targets, Set(anchors.keys) == targets,
            (9...360000).contains(points.count), points.count % 3 == 0,
            (4...880000).contains(faces.count), faces.count % 4 == 0,
            (4...400000).contains(edges.count), edges.count % 4 == 0
        else { throw ProfileError("模型点、面、线的数量无效或按键锚点不匹配。") }
        func point(_ p: [Double], _ offset: Int = 0) throws -> Point3 {
            let v = Point3(p[offset], p[offset + 1], p[offset + 2])
            guard abs(v.x) <= 400, abs(v.y) <= 400, abs(v.z) <= 400 else { throw ProfileError("坐标超出模型范围。") }
            return v
        }
        var shell = Shell()
        var lo = Point3(repeating: Double.infinity)
        var hi = -lo
        for i in stride(from: 0, to: points.count, by: 3) {
            let p = try point(points, i)
            shell.points.append(p)
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        let extent = hi - lo
        guard dimensions.count == 3, simd_length(extent - Point3(dimensions[1], dimensions[0], dimensions[2])) < 0.5
        else {
            throw ProfileError("网格外接尺寸与 dimensions 不一致。")
        }
        for (key, a) in anchors {
            guard a.count == 3 else { throw ProfileError("锚点必须有三个坐标。") }
            let v = try point(a)
            guard simd_length(simd_clamp(v, lo, hi) - v) < 2 else { throw ProfileError("按键锚点不在模型范围内。") }
            shell.targets[key] = v
        }
        func part(_ index: Int) throws -> String? {
            guard (0...keys.count).contains(index) else { throw ProfileError("面或线引用了不存在的按键。") }
            return index == 0 ? nil : keys[index - 1]
        }
        let valid = shell.points.indices
        var cost = 0.0
        var picked = Set<String>()
        for i in stride(from: 0, to: faces.count, by: 4) {
            let a = faces[i]
            let b = faces[i + 1]
            let c = faces[i + 2]
            guard valid.contains(a), valid.contains(b), valid.contains(c) else { throw ProfileError("三角面顶点越界。") }
            let key = try part(faces[i + 3])
            if let key { picked.insert(key) }
            shell.faces.append(Face(a: a, b: b, c: c, key: key))
            cost +=
                simd_distance_squared(shell.points[a], shell.points[b])
                + simd_distance_squared(shell.points[b], shell.points[c])
        }
        guard picked == targets, cost < 500 * simd_length_squared(extent) else {
            throw ProfileError("网格缺少可拾取按键或三角面过于密集。")
        }
        var length = 0.0
        for i in stride(from: 0, to: edges.count, by: 4) {
            let a = edges[i]
            let b = edges[i + 1]
            guard valid.contains(a), valid.contains(b), let ink = Ink(rawValue: edges[i + 2]), ink != .selected else {
                throw ProfileError("线段索引或线型无效。")
            }
            shell.strokes.append(Edge(a: a, b: b, ink: ink, key: try part(edges[i + 3])))
            length += simd_distance(shell.points[a], shell.points[b])
        }
        guard length < 2500 * simd_length(extent) else { throw ProfileError("模型线段总长超限。") }
        shell.finish()
        return shell
    }
}
