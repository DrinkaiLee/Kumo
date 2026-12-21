import Foundation
import simd

/// One index buffer for all seven parts. Only their vertical offsets change
/// during the animation. The closed position is the actual assembly datum.
struct KeyboardStack {
    enum Part: Int, CaseIterable {
        case caps, bezel, switches, plate, pcb, tray, bottom
        var title: String { ["键帽", "上盖", "轴体", "定位板", "电路板", "底座", "下板"][rawValue] }
        var distance: Double { [159, 110, 53, 0, -54, -115, -165][rawValue] }
        func lift(_ amount: Double) -> Double {
            guard amount > 0, amount < 1 else { return distance * clamp(amount) }
            // Open the outside of the case first, then separate the inner layers.
            let lag = (3.0 - abs(Double(rawValue) - 3.0)) * 0.055
            let u = clamp((amount - lag) / (1.0 - lag))
            return distance * u * u * (3 - 2 * u)
        }
    }

    static let presentation = Orbit(yaw: 12, elevation: 13, pose: .iso)
    static let lampHeight = 1.05
    static let board = KeyboardAssembly.board(.standard)
    private static let plate = KeyboardAssembly.plate(.standard)
    private static let caps = makeCaps()
    private static let bezel = makeBezel()
    private static let tray = makeTray()
    private static let bottom = makeBottom()
    private static let linear = KeyboardStack(.linear)
    private static let tactile = KeyboardStack(.tactile)

    static func shared(_ kind: SwitchKind) -> Self { kind == .linear ? linear : tactile }

    static func mounted(_ kind: SwitchKind) -> Shell {
        var shell = plate
        let switches = KeyboardAssembly.switches(.standard, kind: kind)
        shell.join(switches)
        shell.targets = switches.targets
        return shell
    }

    let mesh: Shell
    let ranges: [Range<Int>]
    var switchVertices: Range<Int> { ranges[Part.switches.rawValue] }

    private init(_ kind: SwitchKind) {
        let pieces = [
            Self.caps, Self.bezel, KeyboardAssembly.switches(.standard, kind: kind),
            Self.plate, Self.board, Self.tray, Self.bottom,
        ]
        var result = Shell()
        result.points.reserveCapacity(pieces.reduce(0) { $0 + $1.points.count })
        result.faces.reserveCapacity(pieces.reduce(0) { $0 + $1.faces.count })
        result.strokes.reserveCapacity(pieces.reduce(0) { $0 + $1.strokes.count })
        ranges = pieces.map { piece in
            let offset = result.points.count
            result.join(piece)
            return offset..<result.points.count
        }
        result.targets = Self.caps.targets
        mesh = result
    }

    func positioned(_ progress: Double) -> Shell {
        guard progress > 0 else { return mesh }
        var result = mesh
        result.points.withUnsafeMutableBufferPointer { points in
            for part in Part.allCases {
                let dz = part.lift(progress)
                guard dz != 0 else { continue }
                for i in ranges[part.rawValue] { points[i].z += dz }
            }
        }
        let offset = Point3(0, 0, Part.caps.lift(progress))
        result.targets = mesh.targets.mapValues { $0 + offset }
        return result
    }

    private static let width = KeyboardLayout.columns * KeyboardLayout.unit + 20
    private static let height = KeyboardLayout.rows * KeyboardLayout.unit + 21

    private static func makeCaps() -> Shell {
        var shell = Shell()
        for key in KeyboardLayout.standard.keys { shell.addCap(key, hollow: true) }
        shell.finish()
        return shell
    }

    /// Cut the actual key banks through the top cover. The plate remains
    /// visible between neighbouring switches, even at a grazing angle.
    private static func makeBezel() -> Shell {
        let unit = KeyboardLayout.unit
        func bank(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ clearance: Double = 1.1)
            -> KeyboardAssembly.Cutout
        {
            let center = SIMD2(x + w / 2 - KeyboardLayout.columns / 2, y + h / 2 - KeyboardLayout.rows / 2) * unit
            return .init(center, w * unit + clearance, h * unit + clearance)
        }
        let windows = [
            bank(0, 0, 1, 1), bank(2, 0, 4, 1), bank(6.5, 0, 4, 1), bank(11, 0, 4, 1),
            bank(15.25, 0, 3, 1), bank(0, 1.5, 15, 5), bank(15.25, 1.5, 3, 2),
            bank(18.5, 1.5, 4, 5), bank(16.25, 4.5, 1, 1, 0), bank(15.25, 5.5, 3, 1, 0),
        ]
        let low = KeyboardAssembly.plateHeight
        let high = low + lampHeight
        var shell = KeyboardAssembly.sheet(windows, z: low, top: high)
        let inner = roundedBox(0, 0, KeyboardAssembly.width, KeyboardAssembly.height, 0.15).map { SIMD2($0, $1) }
        shell.solid(
            [
                (perimeter(0), low - 1.6, .rim), (perimeter(0), low, .detail),
                (perimeter(1.1), high, .rim), (inner, high, nil), (inner, low, nil),
                (perimeter(0), low - 1.6, nil),
            ], hollow: true, ribs: false)
        for lamp in KeyboardLayout.standard.indicators {
            let points = roundedBox(lamp.center.x, lamp.center.y, lamp.width, lamp.height, lamp.height / 2)
            shell.ring(points.map { SIMD2($0, $1) }, high + 0.06, .seam)
        }
        shell.installInKeyboard()
        return shell
    }

    private static func perimeter(_ inset: Double) -> [SIMD2<Double>] {
        roundedBox(0, 0, width - 2 * inset, height - 2 * inset, 6.8 - inset * 0.72).map { SIMD2($0, $1) }
    }

    private static func makeTray() -> Shell {
        var shell = Shell()
        let rim = KeyboardLayout.deck(at: 0) - 1.6
        let lower = perimeter(1.2)
        let upper = perimeter(0.38)
        let wall = perimeter(3.35)
        shell.solid(
            [
                (lower, 2.15, .seam), (upper, rim, .rim), (wall, rim, .seam),
                (wall, 2.15, .detail), (lower, 2.15, nil),
            ], hollow: true, ribs: false)
        for i in shell.points.indices where shell.points[i].z > 3 {
            shell.points[i].z += KeyboardLayout.slope * shell.points[i].y
        }
        // Support the board at the same six screw locations as its through-holes.
        for p in KeyboardAssembly.screws {
            let top = KeyboardLayout.deck(at: p.y) - KeyboardAssembly.plateHeight - KeyboardAssembly.pcbThickness
            let foot = Shell.circle(p, 2.35)
            let neck = Shell.circle(p, 2.05)
            let bore = Shell.circle(p, 1.12)
            shell.solid(
                [(foot, 2.15, .detail), (neck, top, .control), (bore, top, .seam), (bore, 2.15, .detail)],
                hollow: true, ribs: false)
        }
        shell.finish()
        return shell
    }

    private static func makeBottom() -> Shell {
        var shell = Shell()
        shell.loft([
            (perimeter(3.5).map { Point3($0, 0) }, .rim),
            (perimeter(1.2).map { Point3($0, 2.15) }, .seam),
        ])
        shell.addBase(width: width, height: height)
        shell.ring(perimeter(4.3), 2.2, .detail)
        for p in KeyboardAssembly.screws { shell.ring(Shell.circle(p, 1.5), 2.2, .seam) }
        shell.finish()
        return shell
    }
}

extension Shell {
    /// The caller chooses the picking targets. In the stack only keycaps
    /// own the legend anchors, even though the switches have the same IDs.
    fileprivate mutating func join(_ other: Shell) {
        let p = points.count
        let f = faces.count
        points.append(contentsOf: other.points)
        for (id, ranges) in other.travelRanges {
            travelRanges[id, default: []].append(contentsOf: ranges.map { ($0.lowerBound + p)..<($0.upperBound + p) })
        }
        for face in other.faces {
            faces.append(Face(a: face.a + p, b: face.b + p, c: face.c + p, key: face.key))
        }
        for edge in other.strokes {
            strokes.append(Edge(a: edge.a + p, b: edge.b + p, ink: edge.ink, key: edge.key))
        }
        for crease in other.creases {
            creases.append(
                Crease(
                    a: crease.a + p, b: crease.b + p, first: crease.first + f, second: crease.second + f,
                    key: crease.key))
        }
    }
}
