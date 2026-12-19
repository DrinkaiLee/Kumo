import Foundation
import simd

let out = URL(fileURLWithPath: CommandLine.arguments[1])
for (id, shell) in [
    ("g502", MouseModel(gaming: true).build()), ("g304", G304Model().build()),
    ("generic", MouseModel(gaming: false).build()),
] {
    let keys = shell.targets.keys.sorted()
    func index(_ name: String?) -> Int {
        guard let name else { return 0 }
        guard let i = keys.firstIndex(of: name) else { fatalError("Missing anchor for \(name)") }
        return i + 1
    }
    func triple(_ p: Point3) -> [Double] { [p.x, p.y, p.z].map { ($0 * 100000).rounded() / 100000 } }
    let mesh = MeshData(
        points: shell.points.flatMap(triple),
        faces: shell.faces.flatMap { [$0.a, $0.b, $0.c, index($0.key)] },
        edges: shell.strokes.flatMap { [$0.a, $0.b, $0.ink.rawValue, index($0.key)] },
        keys: keys, anchors: shell.targets.mapValues(triple))
    var lo = Point3(repeating: Double.infinity)
    var hi = -lo
    for p in shell.points {
        lo = simd_min(lo, p)
        hi = simd_max(hi, p)
    }
    let extent = hi - lo
    let dimensions = [extent.y, extent.x, extent.z].map { ($0 * 10000).rounded() / 10000 }
    print(id, keys, shell.points.count, shell.faces.count, shell.strokes.count, dimensions)
    _ = try mesh.build(dimensions: dimensions, targets: Set(keys))
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    try enc.encode(mesh).write(to: out.appendingPathComponent(id + ".mesh.json"))
}
