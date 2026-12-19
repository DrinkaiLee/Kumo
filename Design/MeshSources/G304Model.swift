import Foundation
import simd

/// G304 / G305 LIGHTSPEED. Hand-fitted longitudinal curves in mm. Positive
/// s goes from the nose to the heel. The photographed outline includes
/// the two projecting thumb keys, so use one transverse scale for all parts.
struct G304Model {
    private let length = 116.6
    private let transverse = 62.15 / (31.3 + 32.45)

    // Station, exterior half-width, crown, deck edge and sole half-width.
    // The upturned ends of the sole are set separately in soleStation.
    private static let stations: [[Double]] = [
        [0, 0.00, 14.5, 14.50, 0.00],
        [0.45, 4.95, 14.8, 14.65, 1.65],
        [1, 7.45, 15.1, 14.42, 3.20],
        [3, 12.45, 16.1, 13.72, 6.82],
        [5, 16.67, 17.2, 13.74, 9.30],
        [8, 22.37, 18.8, 14.52, 12.66],
        [10, 25.41, 19.9, 15.26, 14.86],
        [12, 27.24, 20.9, 16.13, 16.64],
        [16, 28.06, 22.9, 17.79, 20.10],
        [21, 28.77, 25.2, 19.71, 23.87],
        [26, 29.31, 27.4, 21.65, 24.25],
        [34, 30.09, 30.6, 24.40, 24.19],
        [42, 30.71, 33.4, 26.33, 24.19],
        [50, 31.10, 35.6, 27.91, 24.19],
        [55, 31.23, 36.8, 28.62, 24.19],
        [57, 31.28, 37.3, 25.51, 24.19],
        [60, 31.30, 37.7, 25.28, 24.19],
        [69, 31.04, 38.2, 25.08, 24.19],
        [75, 30.56, 38.0, 24.15, 24.12],
        [81, 29.77, 37.2, 22.90, 23.92],
        [88, 28.38, 35.6, 20.70, 23.08],
        [95, 26.09, 33.2, 18.22, 21.19],
        [101, 23.38, 30.1, 16.24, 18.48],
        [106, 20.23, 26.7, 14.66, 14.82],
        [110, 16.66, 23.1, 13.60, 11.68],
        [113, 12.76, 19.7, 12.82, 8.64],
        [115, 8.87, 16.7, 12.42, 5.64],
        [116, 5.46, 14.6, 12.28, 3.51],
        [116.6, 0.00, 12.2, 12.20, 0.00],
    ]
    private func value(_ s: Double, _ column: Int) -> Double {
        let a = Self.stations
        // Circular tangents at the tip and the rear of the egg.
        if s > 115 && (column == 1 || column == 4) {
            return a[a.count - 3][column] * sqrt(clamp((length - s) / 1.6))
        }
        if s < 0.45 && (column == 1 || column == 4) {
            return a[1][column] * sqrt(clamp(s / 0.45))
        }
        let i = min(a.count - 2, max(0, (a.firstIndex { $0[0] > s } ?? a.count) - 1))
        let span = a[i + 1][0] - a[i][0]
        let t = clamp((s - a[i][0]) / span)
        func tangent(_ j: Int) -> Double {
            let l = a[max(0, j - 1)]
            let m = a[j]
            let r = a[min(j + 1, a.count - 1)]
            if (m[column] - l[column]) * (r[column] - m[column]) < 0 { return 0 }
            return span * (r[column] - l[column]) / (r[0] - l[0])
        }
        return mix(a[i][column], a[i + 1][column], t * t * (3 - 2 * t))
            + t * (1 - t) * (tangent(i) * (1 - t) - tangent(i + 1) * t)
    }
    private func ease(_ x: Double) -> Double {
        let t = clamp(x)
        return t * t * (3 - 2 * t)
    }
    private func point(_ x: Double, _ s: Double, _ z: Double) -> Point3 {
        Point3(x * transverse, s - length / 2, z)
    }
    // Discrete keys tuck inside a narrow, rounded lip. The battery cover
    // flares out to the full width just behind their V-shaped split.
    private func buttonEdge(_ s: Double) -> Double {
        29.0 - 4.46 * pow(clamp((55 - s) / 45), 2)
    }
    private func deckWidth(_ s: Double) -> Double {
        let w = value(s, 1)
        let paddle = min(w, buttonEdge(s) + 0.12)
        return mix(paddle, w - 0.20 * clamp(w / 8), ease((s - 55) / 2))
    }
    private func dome(_ x: Double, _ s: Double) -> Double {
        let w = deckWidth(s)
        let t = clamp(abs(x) / max(w, 0.01))
        let ramp = clamp((abs(x) - 4.7) / max(0.1, w - 4.7))
        let keyShape = ramp + 0.036 * sin(2 * .pi * ramp)
        let arch = 0.52 * t * t + 0.48 * (1 - sqrt(max(0, 1 - t * t)))
        let ratio = mix(keyShape, arch, ease((s - 35) / 21))
        return mix(value(s, 2), value(s, 3), ratio)
    }
    private func cap(_ x: Double, _ s: Double, _ h: Double = 0) -> Point3 {
        point(x, s, dome(x, s) + h)
    }
    private func soleStation(_ s: Double) -> Double {
        s + 8.56 * pow(clamp((30 - s) / 30), 1.85) - 8.03 * pow(clamp((s - 84) / 32.6), 2.4)
    }
    private func side(_ s: Double, _ v: Double, _ sign: Double) -> Point3 {
        let w = value(s, 1)
        let b = value(s, 4)
        let u = deckWidth(s)
        let peak = mix(0.76, 0.99, ease((s - 99) / 17.6))
        let j = clamp(v / peak)
        let lower = mix(b, w, sin(j * .pi / 2))
        let upper = mix(w, u, pow(clamp((v - peak) / (1 - peak)), 2.45))
        let z = mix(0.52, value(s, 3), v)
        let y = mix(soleStation(s), s, 1 - pow(1 - j, 2))
        return point(sign * (v < peak ? lower : upper), y, z)
    }
    func build() -> Shell {
        var m = Shell()
        func station(_ t: Double) -> Double { length * (0.5 - 0.5 * cos(Double.pi * t)) }
        m.surface(150, 44, uLines: 10, vLines: 5) { u, v in
            let s = station(u)
            let x = deckWidth(s) * sin((v - 0.5) * .pi)
            // Lower the bed under the primary caps, and cut a narrow roller well.
            let well = ease((4.21 - abs(x)) / 0.8) * ease((s - 11.8) / 1.5) * ease((35.5 - s) / 1.6)
            let key = ease((abs(x) - 4.4) / 0.5) * ease((42.3 + abs(x) * 0.45 - s) / 1.1)
            return cap(x, s, -0.65 * key - 4.8 * well)
        }
        for sign in [-1.0, 1.0] {
            m.surface(150, 24, uLines: 10, vLines: 6) { u, v in side(station(u), v, sign) }
            m.line(curve(152) { side(station($0), 0, sign) }, .rim)
            m.line(curve(152) { side(station($0), 0.063, sign) }, .seam)
            m.line(curve(126) { side(9.7 + 106.9 * $0, 1, sign) }, .rim)
            m.line(
                curve(96) { t in
                    let s = 55.5 * t
                    return side(s, 1 - 0.93 / (value(s, 3) - 0.52), sign)
                }, .seam)
            m.line(curve(86) { side(55.7 + 60.9 * $0, 0.97, sign) }, .detail)
            m.line(curve(36) { side(55.3 + 1.7 * $0, 1 - 0.06 * $0, sign) }, .seam)
        }
        m.surface(150, 8, uLines: 10, vLines: 2) { u, v in
            let s = station(u)
            return point(value(s, 4) * (2 * v - 1), soleStation(s), 0.52)
        }
        primary(&m)
        roller(&m)
        controls(&m)
        cover(&m)
        underside(&m)
        m.finish()
        return m
    }

    private func primary(_ m: inout Shell) {
        // Parameterize the nose by its transverse coordinate, so both keys
        // wrap around the leading curve and retain a rounded front corner.
        let spans = 26
        let nose = (0...spans).map { i -> Double in
            let x = mix(4.83, 24.54, Double(i) / Double(spans))
            var lo = 0.0
            var hi = 10.0
            for _ in 0..<14 {
                let mid = (lo + hi) / 2
                if value(mid, 1) < x { lo = mid } else { hi = mid }
            }
            return hi + 0.08
        }
        for sign in [-1.0, 1.0] {
            let id = sign < 0 ? "G1" : "G2"
            func position(_ u: Double, _ v: Double, _ h: Double) -> Point3 {
                let s = mix(nose[Int((v * Double(spans)).rounded())], 44.22 + 10.76 * v, u)
                let x = mix(4.83, buttonEdge(s), v)
                return cap(sign * x, s, h)
            }
            m.surface(60, spans, key: id, border: .control, uLines: 15, vLines: 13) { u, v in
                position(u, v, 0.11 + 0.14 * sin(.pi * u) * sin(.pi * v))
            }
            for i in 0..<4 {
                func edge(_ t: Double, _ h: Double) -> Point3 {
                    switch i {
                    case 0: return position(0, t, h)
                    case 1: return position(1, t, h)
                    case 2: return position(t, 0, h)
                    default: return position(t, 1, h)
                    }
                }
                let n = i < 2 ? spans : 60
                m.surface(n, 1, key: id) { u, v in edge(u, mix(-0.66, 0.11, v)) }
                if i == 1 || i == 2 { m.line(curve(n) { edge($0, -0.63) }, .detail, id) }
            }
            m.targets[id] = position(0.46, 0.44, 0.25)
            m.line(
                curve(45) { t in
                    let x = mix(4.55, 29.3, t)
                    return cap(sign * x, 44.80 + 10.94 * t, 0.07)
                }, .seam)
        }
    }

    private func roller(_ m: inout Shell) {
        // The channel curves around the rear indicator, well past the key split.
        for sign in [-1.0, 1.0] {
            m.line(curve(68) { cap(sign * 4.44, 0.40 + 50.60 * $0, 0.05) }, .rim)
        }
        m.line(curve(36) { t in cap(4.44 * cos(.pi * t), 51 + 4.44 * sin(.pi * t), 0.05) }, .rim)
        m.line(roundedBox(0, 23.65, 8.24, 23.4, 1.65).map { cap($0.0, $0.1, 0.09) }, .seam, loop: true)
        let tau = 2 * Double.pi
        func tire(_ x: Double, _ a: Double, _ r: Double) -> Point3 {
            point(x, 26 + r * sin(a), 17.52 + r * cos(a))
        }
        func radius(_ x: Double) -> Double { 12.28 - 0.52 * pow(abs(x) / 3.58, 5) }
        m.surface(104, 16, key: "G3") { t, v in
            let x = (2 * v - 1) * 3.58
            return tire(x, tau * t, radius(x))
        }
        for sign in [-1.0, 1.0] {
            m.surface(104, 4, key: "G3") { t, v in tire(sign * 3.58, tau * t, v * 11.76) }
            for x in [2.59, 3.57] {
                m.line(curve(104) { tire(sign * x, tau * $0, radius(x) + 0.03) }, .control, "G3")
            }
        }
        for i in 0..<54 {
            let a = tau * Double(i) / 54
            m.line(
                curve(10) { v in
                    let x = mix(-2.50, 2.50, v)
                    return tire(x, a, radius(x) + 0.035)
                }, .detail, "G3")
        }
        m.targets["G3"] = tire(0, -0.18, 12.29)
    }

    private func controls(_ m: inout Shell) {
        // A low capsule and a separate pin light, both following the central rail.
        let dpi = roundedBox(0, 41.38, 4.59, 7.24, 1.51)
        m.line(roundedBox(0, 41.38, 5.45, 8.08, 1.92).map { cap($0.0, $0.1, 0.06) }, .seam, loop: true)
        m.panel(dpi, height: 0.98, key: "G6", bevel: 0.12, divisions: 2, anchor: (0, 41.45), cap)
        m.line(
            curve(36) { t in
                let angle = 2 * .pi * t
                return cap(0.72 * sin(angle), 48.94 + 0.71 * cos(angle), 0.07)
            }, .control)
        // The forward button climbs toward the dome. The rear button is nearly
        // level. The gap and the sharper inside corners are intentional.
        let front: [(Double, Double)] = [
            (38.55, 20.88), (38.61, 20.42), (39.93, 18.52), (40.46, 18.23), (41.04, 18.26),
            (53.14, 20.39), (53.70, 20.88), (53.75, 23.47), (53.38, 24.08), (52.91, 24.09),
            (39.17, 21.57), (38.73, 21.29),
        ]
        let back: [(Double, Double)] = [
            (56.65, 21.46), (57.24, 20.83), (61.51, 20.85), (69.69, 20.51), (70.30, 20.77),
            (72.19, 23.30), (72.23, 23.82), (71.72, 24.17), (66.12, 24.62), (57.35, 24.53),
            (56.83, 24.20),
        ]
        for forward in [true, false] {
            let center = forward ? 46.30 : 64.25
            let edge = forward ? 32.23 : 32.45
            m.panel(
                forward ? front : back, height: 2.95, key: forward ? "G5" : "G4", bevel: 0.10,
                divisions: 4, anchor: (center, forward ? 21.2 : 22.60)
            ) { s, z, h in
                let crown = 0.36 * pow((s - center) / 8, 2)
                let x = edge - crown - 2.95 * pow(1 - h / 2.95, 2.75)
                return point(-x, s, z)
            }
        }
    }

    private func cover(_ m: inout Shell) {
        // Twin raised grip marks for sliding the cover off, separate from the LED.
        for s in [61.68, 64.69] {
            m.surface(24, 4) { u, v in
                let radius = 0.63 * v
                return cap(radius * cos(2 * .pi * u), s + radius * sin(2 * .pi * u), 0.12 * (1 - v * v))
            }
            m.line(curve(24) { t in cap(0.63 * cos(2 * .pi * t), s + 0.63 * sin(2 * .pi * t), 0.04) }, .texture)
        }
        // Centered, closed outlines conform to the removable battery door.
        func logo(_ x: Double, _ y: Double) -> Point3 { cap(x, 88.45 + y, 0.095) }
        let loop =
            curve(44) { t in logo(-6.64 * sin(.pi * t), -6.64 * cos(.pi * t)) }
            + curve(44) { t in logo(-4.10 * sin(.pi * t), 4.10 * cos(.pi * t)) }
        m.line(loop, .control, loop: true)
        let stem: [(Double, Double)] = [
            (0.23, -1.24), (6.38, -1.24), (6.38, 4.32), (3.94, 4.32), (3.94, 1.22), (0.23, 1.22),
        ]
        m.line(stem.map { logo($0.0, $0.1) }, .control, loop: true)
    }

    private func underside(_ m: inout Shell) {
        func sole(_ x: Double, _ s: Double, _ height: Double) -> Point3 { point(x, s, 0.52 - height) }
        func ellipse(_ x: Double, _ s: Double, _ a: Double, _ b: Double, _ level: Double) -> [Point3] {
            curve(70) { t in sole(x + a * cos(2 * .pi * t), s + b * sin(2 * .pi * t), level) }
        }
        // Each end uses a different angle and axis for the two glides.
        for sign in [-1.0, 1.0] {
            for nose in [true, false] {
                let angle = (nose ? 30.9 : 108.0) * Double.pi / 180
                let cx = nose ? 14.82 : 17.05
                let cy = nose ? 19.32 : 89.25
                func glide(_ x: Double, _ y: Double, _ h: Double) -> Point3 {
                    sole(sign * (cx + x * cos(angle) - y * sin(angle)), cy + x * sin(angle) + y * cos(angle), h)
                }
                m.panel(roundedBox(0, 0, 16.35, 6.7, 3.31), height: 0.52, bevel: 0.054, ink: .rim, divisions: 2, glide)
            }
        }
        // Fifth pad and the optical sensor ring have real thickness too.
        m.surface(48, 3) { u, v in
            let r = 3.48 * min(1.0, v * 1.5)
            return sole(r * cos(2 * .pi * u), 102.84 + r * sin(2 * .pi * u), v == 1 ? 0 : 0.46)
        }
        m.line(ellipse(0, 102.84, 3.48, 3.48, 0.46), .rim)
        m.line(ellipse(0, 102.84, 3.07, 3.07, 0.46), .detail)
        m.surface(60, 4) { u, v in
            let r = clamp(2 * v - 0.5)
            return sole(
                mix(5.35, 8.42, r) * cos(2 * .pi * u), 58.23 + mix(6.58, 9.70, r) * sin(2 * .pi * u),
                v == 0 || v == 1 ? 0 : 0.38)
        }
        for size in [(8.42, 9.70), (7.96, 9.34), (5.35, 6.58)] {
            m.line(ellipse(0, 58.23, size.0, size.1, 0.38), .seam)
        }
        m.line(roundedBox(0, 58.23, 4.78, 7.86, 2.34).map { sole($0.0, $0.1, 0.05) }, .control, loop: true)
        m.line(ellipse(0, 58.23, 1.41, 1.63, 0.10), .detail)
        m.line(roundedBox(0, 87.39, 8.72, 6.30, 3.12).map { sole($0.0, $0.1, 0.04) }, .seam, loop: true)
        m.panel(roundedBox(-0.96, 87.39, 5.57, 4.82, 2.21), height: 0.29, key: "power", bevel: 0.11, divisions: 2, sole)
        for x in [-1.76, -0.96, -0.16] {
            m.line([sole(x, 86.03, 0.33), sole(x, 88.75, 0.33)], .detail, "power")
        }
    }
}
