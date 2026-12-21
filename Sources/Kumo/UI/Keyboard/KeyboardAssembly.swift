import Foundation
import simd

/// Parts share the ANSI layout's XY plane. Z is measured from the component
/// side of the PCB until the complete part is tilted into the case.
enum KeyboardLayer: String, CaseIterable {
    case assembled, switches, pcb, exploded
    var title: String {
        switch self {
        case .assembled: return "整机"
        case .switches: return "轴体"
        case .pcb: return "电路板"
        case .exploded: return "单轴拆解"
        }
    }
    func orbit(_ pose: Pose) -> Orbit {
        var view = Orbit.keyboard(pose)
        if self == .exploded && pose == .iso {
            view.yaw = 141
            view.elevation = 16
        }
        return view
    }
    func model(for kind: SwitchKind) -> Shell {
        switch self {
        case .assembled: return KeyboardStack.shared(kind).mesh
        case .switches: return kind == .linear ? Self.linearPlate : Self.tactilePlate
        case .pcb: return Self.circuit
        case .exploded: return kind == .linear ? Self.linearDetail : Self.tactileDetail
        }
    }
    var isBoardPart: Bool { self == .pcb || self == .switches }
    // The two inspections share the physical envelope from pin tips to stems.
    // Do not change occlusion, fit ghost vertices into the mesh or move its origin.
    private static func framed(_ part: Shell) -> Shell {
        var copy = part
        var corners = [Point3]()
        for x in [-0.5, 0.5] {
            for y in [-0.5, 0.5] {
                for z in [-5.0, 17.0] {
                    corners.append(KeyboardAssembly.placed(
                        Point3(x * KeyboardAssembly.width, y * KeyboardAssembly.height, z)))
                }
            }
        }
        copy.framing = corners
        return copy
    }
    private static let circuit = framed(KeyboardStack.board)
    private static let linearPlate = framed(KeyboardStack.mounted(.linear))
    private static let tactilePlate = framed(KeyboardStack.mounted(.tactile))
    private static let linearDetail = KeyboardAssembly.exploded(.linear)
    private static let tactileDetail = KeyboardAssembly.exploded(.tactile)
}

enum KeyboardAssembly {
    static let pcbThickness = 1.6
    static let plateHeight = 5.0
    static let plateThickness = 1.5
    static let width = KeyboardLayout.columns * KeyboardLayout.unit + 11
    static let height = KeyboardLayout.rows * KeyboardLayout.unit + 11

    /// Hole centres are relative to the same origin used by each stem.
    static let common = SIMD2(-3.81, -2.54)
    static let column = SIMD2(2.54, -5.08)
    static let locators = [SIMD2(-5.08, 0.0), SIMD2(5.08, 0.0)]
    static func stabilizers(_ key: KeyboardKey) -> [SIMD2<Double>] {
        guard max(key.width, key.height) >= 2 else { return [] }
        let offset = key.id == "Space" ? 50.0 : 11.94
        let delta = key.height > 1 ? SIMD2(0, offset) : SIMD2(offset, 0)
        return [key.center - delta, key.center + delta]
    }
    static func placed(_ point: Point3) -> Point3 {
        point + Point3(0, 0, KeyboardLayout.deck(at: point.y) - plateHeight)
    }
}

/// Small hard-surface parts have explicit edges. Avoid deriving triangle
/// silhouettes for the thousands of flat, repeated pad and housing faces.
extension Shell {
    mutating func installInKeyboard() {
        points = points.map(KeyboardAssembly.placed)
        targets = targets.mapValues(KeyboardAssembly.placed)
    }

    static func outline(_ c: SIMD2<Double>, _ w: Double, _ h: Double, _ bevel: Double) -> [SIMD2<Double>] {
        let x = w / 2
        let y = h / 2
        let b = min(bevel, x * 0.95, y * 0.95)
        if b <= 0 { return [SIMD2(-x, -y), SIMD2(x, -y), SIMD2(x, y), SIMD2(-x, y)].map { c + $0 } }
        return [
            SIMD2(-x + b, -y), SIMD2(x - b, -y), SIMD2(x, -y + b), SIMD2(x, y - b),
            SIMD2(x - b, y), SIMD2(-x + b, y), SIMD2(-x, y - b), SIMD2(-x, -y + b),
        ].map { c + $0 }
    }

    static func circle(_ c: SIMD2<Double>, _ radius: Double, _ n: Int = 12) -> [SIMD2<Double>] {
        (0..<n).map { i in
            let a = 2 * Double.pi * Double(i) / Double(n)
            return c + SIMD2(cos(a), sin(a)) * radius
        }
    }

    mutating func ring(_ polygon: [SIMD2<Double>], _ z: Double, _ ink: Ink, _ key: String? = nil) {
        line(polygon.map { Point3($0, z) }, ink, key, loop: true)
    }

    /// Join successive loops. A return loop forms an open bore, with an actual
    /// inner wall and daylight through the opening from either side.
    mutating func solid(
        _ loops: [([SIMD2<Double>], Double, Ink?)], key: String? = nil,
        hollow: Bool = false, ribs: Bool = true
    ) {
        let start = points.count
        let n = loops[0].0.count
        for (j, loop) in loops.enumerated() {
            let base = points.count
            precondition(loop.0.count == n)
            points += loop.0.map { Point3($0, loop.1) }
            for i in 0..<n {
                let a = base + i
                let b = base + (i + 1) % n
                if let ink = loop.2 { strokes.append(Edge(a: a, b: b, ink: ink, key: key)) }
                if j == 0 { continue }
                faces.append(Face(a: a - n, b: b - n, c: b, key: key))
                faces.append(Face(a: a - n, b: b, c: a, key: key))
                if ribs && loops[j - 1].1 != loop.1 && (n != 8 || i % 2 == 0) {
                    strokes.append(Edge(a: a - n, b: a, ink: .detail, key: key))
                }
            }
        }
        if hollow { return }
        let end = points.count - n
        let mid = points.count
        for offset in [start, end] {
            points.append(points[offset..<(offset + n)].reduce(.zero, +) / Double(n))
        }
        for i in 0..<n {
            let k = (i + 1) % n
            faces.append(Face(a: mid, b: start + k, c: start + i, key: key))
            faces.append(Face(a: mid + 1, b: end + i, c: end + k, key: key))
        }
    }

    mutating func block(
        _ c: SIMD2<Double>, _ w: Double, _ h: Double, _ z: Double, _ top: Double,
        _ ink: Ink, bevel: Double = 0, key: String? = nil
    ) {
        let profile = Self.outline(c, w, h, bevel)
        solid([(profile, z, .detail), (profile, top, ink)], key: key)
    }
}
