import Foundation
import simd

struct KeyDepression: Equatable {
    let id: String
    let amount: Double
    let reducedMotion: Bool
    var travel: Double = 3.6
    var offset: Point3 { Point3(0, 0, reducedMotion ? 0 : -travel * amount) }
}

extension KeyboardKey {
    var center: SIMD2<Double> {
        SIMD2(bounds.midX - KeyboardLayout.columns / 2, bounds.midY - KeyboardLayout.rows / 2) * KeyboardLayout.unit
    }
    var pitch: Double { lowProfile?.slope ?? (height > 1 ? -0.072 : [0.055, 0.04, -0.012, -0.07, -0.145, -0.19][row]) }
    var capHeight: Double { [13.5, 13.2, 12.2, 11.7, 12.0, 12.6][row] }
    var labelCenter: Point3 {
        lowProfile?.origin ?? Point3(center.x, center.y - 0.4, KeyboardLayout.deck(at: center.y) + capHeight)
    }
}

extension KeyboardLayout {
    static let slope = -0.072
    static func deck(at y: Double) -> Double { 17.4 + slope * y }

    static func build(_ layout: Self) -> Shell {
        layout.validate()
        var shell = Shell()
        // Clearance beyond the outer switches keeps the top row and numpad
        // clear of the far rim when viewed from above the front edge.
        let width = columns * unit + 20
        let height = rows * unit + 21
        func rim(_ inset: Double, _ z: Double, _ slope: Double = -0.072) -> [Point3] {
            roundedBox(0, 0, width - 2 * inset, height - 2 * inset, 6.8 - inset * 0.62).map {
                Point3($0, $1, z + $1 * slope)
            }
        }
        // Tapered lower tray, perimeter split, raised lip and deck bevel.
        shell.loft([
            (rim(3.5, 0, 0), .rim), (rim(1.2, 2.15, 0), .detail),
            (rim(0.55, 13.8), .seam), (rim(0, 14.6), .detail),
            (rim(0, 16.2), .seam), (rim(1.25, deck(at: 0)), .rim)
        ])
        shell.line(rim(2.1, deck(at: 0) + 0.03), .section, loop: true)
        shell.addBase(width: width, height: height)
        // Recessed key wells are grouped by physical banks, including the inverted T.
        func well(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
            let px = (x + w / 2 - columns / 2) * unit
            let py = (y + h / 2 - rows / 2) * unit
            let perimeter = roundedBox(px, py, w * unit + 1.35, h * unit + 1.35, 2.25)
            shell.line(perimeter.map { Point3($0, $1, deck(at: $1) + 0.05) }, .detail, loop: true)
        }
        well(0, 0, 1, 1)
        for x in [2, 6.5, 11] { well(x, 0, 4, 1) }
        well(15.25, 0, 3, 1)
        if layout == .extended108 { well(18.5, 0, 4, 1) }
        well(0, 1.5, 15, 5)
        well(15.25, 1.5, 3, 2)
        well(18.5, 1.5, 4, 5)
        let navX = (16.75 - columns / 2) * unit
        let arrowY = (4.5 - rows / 2) * unit
        let arrowPerimeter: [(Double, Double)] = [
            (-9, -0.7), (9, -0.7), (10.2, 0.5), (10.2, 18.3), (27.7, 18.3), (29.2, 19.8),
            (29.2, 37.2), (27.7, 38.8), (-27.7, 38.8), (-29.2, 37.2), (-29.2, 19.8),
            (-27.7, 18.3), (-10.2, 18.3), (-10.2, 0.5)
        ]
        shell.line(arrowPerimeter.map { Point3(navX + $0, arrowY + $1, deck(at: arrowY + $1) + 0.05) },
                   .detail, loop: true)
        // Three recessed lock indicators, not extra keys.
        for lamp in layout.indicators {
            shell.line(roundedBox(lamp.center.x, lamp.center.y, lamp.width, lamp.height, lamp.height / 2).map {
                Point3($0, $1, deck(at: $1) + 0.06)
            }, .seam, loop: true)
        }
        for key in layout.keys { shell.addCap(key) }
        shell.finish()
        return shell
    }
}

extension Shell {
    /// Recessed feet, two folding stands and the fasteners on the lower tray.
    mutating func addBase(width: Double, height: Double) {
        func inset(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ ink: Ink = .seam) {
            line(roundedBox(x, y, w, h, r).map { Point3($0, $1, -0.08) }, ink, loop: true)
        }
        for side in [-1.0, 1.0] {
            let x = side * (width / 2 - 30)
            let y = height / 2 - 20
            inset(x, y, 32, 8, 3)
            inset(x, y, 29, 5, 1.8, .detail)
            inset(x, -y + 6, 29, 28, 3)
            inset(x, -y + 6, 24, 23, 2, .detail)
            inset(x, -y, 19, 5, 1.4)
            for sx in [-0.36, 0.0, 0.36] {
                let cx = sx * width
                let cy = side * y
                inset(cx, cy, 4.8, 4.8, 2.36)
                for axis in [Point3(1.25, 0, 0), Point3(0, 1.25, 0)] {
                    let center = Point3(cx, cy, -0.1)
                    line([center - axis, center + axis], .detail)
                }
            }
        }
        inset(0, 0, 93, 35, 3, .detail)
        inset(0, 0, 90, 32, 2, .section)
    }

    /// Consecutive rings share topology so Kumo can extract the true silhouette
    /// from any angle and use the same faces for occlusion and key selection.
    mutating func loft(_ rings: [([Point3], Ink)], key: String? = nil, crown: Point3? = nil) {
        let n = rings[0].0.count
        let base = points.count
        for (j, ring) in rings.enumerated() {
            let first = points.count
            precondition(ring.0.count == n)
            points += ring.0
            for i in 0..<n {
                let a = first + i, b = first + (i + 1) % n
                strokes.append(Edge(a: a, b: b, ink: ring.1, key: key))
                if j > 0 {
                    faces.append(Face(a: a - n, b: b - n, c: b, key: key))
                    faces.append(Face(a: a - n, b: b, c: a, key: key))
                    if i % 6 == 3 {
                        strokes.append(Edge(a: a - n, b: a, ink: .section, key: key))
                    }
                }
            }
        }
        let end = points.count - n
        let inner = points.count
        points.append(rings[0].0.reduce(.zero, +) / Double(n))
        points.append(crown ?? rings.last!.0.reduce(.zero, +) / Double(n))
        for i in 0..<n {
            let k = (i + 1) % n
            faces.append(Face(a: inner, b: base + k, c: base + i, key: key))
            faces.append(Face(a: inner + 1, b: end + i, c: end + k, key: key))
        }
    }

    mutating func addCap(_ key: KeyboardKey, hollow: Bool = false) {
        let start = points.count
        defer { travelRanges[key.id, default: []].append(start..<points.count) }
        let w = key.width * KeyboardLayout.unit, h = key.height * KeyboardLayout.unit
        let p = key.center
        let z = KeyboardLayout.deck(at: p.y)
        let top = key.labelCenter
        let space = key.id == "Space"
        let bevel = space ? 4.65 : 5.55
        func ring(_ inset: Double, _ radius: Double, _ rise: Double, _ onTop: Bool) -> [Point3] {
            roundedBox(0, 0, w - inset, h - inset, radius).map { x, y in
                if onTop {
                    let dish = (space ? -0.42 : 0.45) * pow(x / ((w - inset) / 2), 2)
                    return top + Point3(x, y, rise + key.pitch * y + dish)
                }
                return Point3(p.x + x, p.y + y, z + rise - 0.072 * y)
            }
        }
        let cavity: [([Point3], Ink)] = hollow ? [
            (ring(bevel + 0.8, 0.94, -1.0, true), .section),
            (ring(2.9, 1.05, 1.25, false), .detail)
        ] : []
        loft(cavity + [
            (ring(1.1, 1.65, 1.25, false), .seam),
            (ring(1.4, 1.62, 2.2, false), .section),
            (ring(bevel - 1.35, 1.9, -0.72, true), .detail),
            (ring(bevel, 1.52, 0, true), .control)
        ], key: key.id, crown: top)
        targets[key.id] = top
        if ["F", "J", "Pad5"].contains(key.id) {
            let ridge = top + Point3(0, 4.55, key.pitch * 4.55 + 0.45)
            line([ridge - Point3(1.75, 0, 0), ridge + Point3(1.75, 0, 0)], .control, key.id)
        }
    }
}
