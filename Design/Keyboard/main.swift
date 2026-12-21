import Foundation
import simd

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func save(_ data: Data, _ name: String) throws {
    try data.write(to: folder.appendingPathComponent(name), options: .atomic)
}

let layout: KeyboardLayout
if CommandLine.arguments.count > 2 {
    guard let count = Int(CommandLine.arguments[2]), let selected = KeyboardLayout(rawValue: count) else {
        throw ProfileError("请选择 104 或 108 键配列。")
    }
    layout = selected
} else {
    layout = .standard
}
let prefix = "Kumo-\(layout.rawValue)"
let shell = KeyboardLayout.build(layout)
let ids = layout.keys.map(\.id)
let indices = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0 + 1) })
func part(_ id: String?) -> Int { id.map { indices[$0]! } ?? 0 }
func xyz(_ p: Point3) -> [Double] { [p.x, p.y, p.z].map { ($0 * 100000).rounded() / 100000 } }
let mesh = MeshData(
    points: shell.points.flatMap(xyz),
    faces: shell.faces.flatMap { [$0.a, $0.b, $0.c, part($0.key)] },
    edges: shell.strokes.flatMap { [$0.a, $0.b, $0.ink.rawValue, part($0.key)] },
    keys: ids, anchors: shell.targets.mapValues(xyz))
let lo = shell.points.reduce(Point3(repeating: .infinity), simd_min)
let hi = shell.points.reduce(Point3(repeating: -.infinity), simd_max)
let size = hi - lo
let dimensions = [size.y, size.x, size.z]
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
let data = try encoder.encode(mesh)
let rebuilt = try JSONDecoder().decode(MeshData.self, from: data).build(dimensions: dimensions, targets: Set(ids))
try save(data, prefix + ".mesh.json")
try save(encoder.encode(layout.keys), prefix + ".keys.json")
print("Verified \(ids.count) independent keys, \(shell.faces.count) triangles, \(shell.strokes.count) edges")

var page = try String(contentsOfFile: "Design/Keyboard/Preview.html", encoding: .utf8)
page = page.replacingOccurrences(of: "{{count}}", with: String(layout.rawValue))
for top in [false, true] {
    let art = KeyboardArtwork(shell: rebuilt, layout: layout, top: top)
    let view = top ? "top" : "angle"
    let name = prefix + "-" + view
    let svg = art.svg(view: view)
    try save(Data(svg.utf8), name + ".svg")
    try save(art.bitmap(darkMode: false, labels: true), name + ".png")
    try save(art.bitmap(darkMode: true, labels: true), name + "-dark.png")
    try save(art.bitmap(darkMode: false, labels: false), name + "-blank.png")
    page = page.replacingOccurrences(of: "<!-- \(view) -->", with: svg)
    page = page.replacingOccurrences(of: "/* dark rules */", with: art.darkRules)
    print("\(view) verified all projected targets and rendered at 2×")
}
try save(Data(page.utf8), prefix + ".html")
print(folder.appendingPathComponent(prefix + ".html").path)
