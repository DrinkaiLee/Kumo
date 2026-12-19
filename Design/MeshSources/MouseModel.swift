import Foundation
import simd

/// Millimetres, with s measured from the nose. The G502 X shell is a set of
/// lofts fitted to the white LIGHTSPEED gallery's dorsal and lateral views.
/// Stations are editable approximations, not vendor CAD data.
struct MouseModel {
    let gaming: Bool

    // s, upper left and right span, crest, drop to the left and right
    // shoulders, lower left (including the thumb wing) and right span.
    static let stations: [[Double]] = [
        [0, 26.8, 20.2, 13.3, 0.6, 2.1, 22.6, 22.2],
        [8, 27.9, 21.8, 19.4, 1.9, 6.3, 25.2, 24.8],
        [20, 29.8, 24.1, 26.6, 2.9, 10.8, 27.9, 27.2],
        [31, 32.1, 26.1, 31.5, 3.7, 11.1, 29.6, 29.1],
        [43, 34.4, 27.3, 35.6, 3.8, 11.2, 31.3, 30.1],
        [50, 35.2, 27.6, 37.5, 3.8, 11.3, 33.0, 30.3],
        [54, 35.1, 27.6, 38.3, 4.0, 11.0, 34.7, 30.45],
        [58, 34.3, 27.2, 39.0, 4.3, 10.9, 41.5, 30.45],
        [66, 32.2, 26.0, 40.1, 4.7, 10.4, 43.0, 30.55],
        [72, 30.1, 24.4, 40.9, 4.9, 10.8, 44.1, 30.8],
        [75, 29.1, 23.6, 41.1, 4.6, 10.2, 44.5, 31.1],
        [80, 27.9, 22.4, 40.75, 4.3, 9.7, 44.9, 32.1],
        [87, 25.6, 20.8, 39.9, 4.0, 8.7, 45.4, 33.2],
        [91, 24.3, 20.0, 39.0, 3.9, 8.4, 45.6, 33.55],
        [93, 23.6, 19.6, 38.6, 4.0, 8.2, 43.1, 33.6],
        [98, 22.5, 18.7, 37.1, 4.6, 7.5, 37.4, 33.3],
        [103, 22.1, 18.5, 35.2, 5.1, 7.1, 33.4, 32.4],
        // Across the heel, spans describe a curved rear edge rather than a pole.
        [110, 21.8, 19.35, 31.8, 5.6, 6.9, 30.6, 30.0],
        [116, 21.7, 19.8, 28.4, 5.3, 5.9, 28.4, 28.3],
        [122, 21.4, 20.0, 24.5, 4.7, 4.8, 26.2, 26.2],
        [127, 20.5, 19.7, 19.7, 3.3, 3.3, 23.9, 23.9],
        [130, 19.5, 19.1, 14.7, 1.6, 1.6, 22.0, 22.0],
        [131.4, 18.6, 18.2, 8.2, 0.48, 0.48, 21.1, 21.1],
    ]

    private func section(_ s: Double, _ k: Int) -> Double {
        let rows = Self.stations
        let i = min(rows.count - 2, max(0, (rows.firstIndex { $0[0] > s } ?? rows.count) - 1))
        let p = rows[max(0, i - 1)]
        let a = rows[i]
        let b = rows[i + 1]
        let q = rows[min(rows.count - 1, i + 2)]
        let d = b[0] - a[0]
        let t = clamp((s - a[0]) / d)
        func slope(_ l: [Double], _ c: [Double], _ r: [Double]) -> Double {
            if l[0] == c[0] || c[0] == r[0] { return d * (r[k] - l[k]) / (r[0] - l[0]) }
            if (c[k] - l[k]) * (r[k] - c[k]) <= 0 { return 0 }
            return d * (r[k] - l[k]) / (r[0] - l[0])
        }
        return mix(a[k], b[k], t * t * (3 - 2 * t)) + t * (1 - t) * ((1 - t) * slope(p, a, b) - t * slope(a, b, q))
    }
    func width(_ s: Double, _ sign: Double) -> Double {
        if !gaming { return 32 * sqrt(max(0.0001, 1 - pow((s - 65.7) / 65.7, 2))) }
        return section(s, sign < 0 ? 1 : 2)
    }
    // Corresponding lateral positions on the palm and sole sweep forward
    // at different rates. The resulting arc leaves a broad, rounded heel.
    private func palmStation(_ s: Double, _ t: Double) -> Double {
        s - 6.9 * pow(clamp((s - 100) / 31.4), 2.35) * t * t
    }
    private func soleStation(_ s: Double, _ t: Double) -> Double {
        let toe = s + 18.7 * pow(max(0, 1 - s / 57), 1.8) - 4.2 * pow(clamp((s - 98) / 33.4), 1.4)
        return toe - 7.8 * pow(clamp((s - 100) / 31.4), 1.5) * t * t
    }
    private func sole(_ s: Double, _ t: Double) -> Point3 {
        let x = mix(-section(s, 6), section(s, 7), (t + 1) * 0.5)
        let y = soleStation(s, t)
        // Keep the heel skate on a flat plane, then turn up behind it.
        return Point3(x, y - 65.7, 0.75 + 1.35 * pow(clamp((y - 121.5) / 5.7), 2))
    }
    private func wallSweep(_ s: Double, _ v: Double) -> Double {
        let t = clamp((s - 110) / 21.4)
        return mix(v, sin(.pi * 0.5 * v), t * t * (3 - 2 * t))
    }
    func top(_ s: Double, _ t: Double, _ rise: Double = 0) -> Point3 {
        let x = t * width(s, t)
        guard gaming else {
            let height = 6 + 32 * sqrt(max(0, 1 - pow((s - 70) / 70, 2)))
            return Point3(x, s - 65.7, height - 9 * t * t + rise)
        }
        let a = abs(t)
        let nose = (x < 6.6 ? (6.6 - x) * 0.277 : (x - 6.6) * 0.665) * pow(max(0, 1 - s / 39), 2)
        let drop = section(s, t < 0 ? 4 : 5)
        let rounded = clamp((s - 72) / 36)
        let roll = mix(0.32, 0.66, rounded)
        let well = clamp((4.6 - abs(x)) / 1.4) * clamp((s - 21.9) / 2.5) * clamp((45.0 - s) / 1.9)
        let crown = s > 127 ? 8.2 + 11.5 * sqrt(clamp((131.4 - s) / 4.4)) : section(s, 3)
        let z = crown - drop * (roll * a * a + (1 - roll) * pow(a, 4.4)) - 2.2 * well
        return Point3(x, palmStation(s, t) - 65.7 + nose, z + rise)
    }
    func cap(_ x: Double, _ s: Double, _ rise: Double) -> Point3 { top(s, x / width(s, x), rise) }
    func side(_ s: Double, _ v: Double, _ sign: Double, _ lift: Double = 0) -> Point3 {
        let shoulder = top(s, sign)
        if !gaming {
            return Point3(shoulder.x * (0.97 + 0.03 * v), shoulder.y, mix(0.75, shoulder.z, v))
        }
        let lower = sole(s, sign)
        let low = abs(lower.x)
        let high = abs(shoulder.x)
        let w: Double
        let taper = clamp((131.4 - s) / 10)
        if sign < 0 {
            let blend = clamp((s - 35) / 21) * clamp((114 - s) / 19)
            let recess = 30.4 - 5.6 * exp(-pow((s - 71) / 20, 2))
            let grip = mix(recess, high, pow(v, 2.8)) + (low - recess) * pow(1 - v, 4.5)
            let cheek = mix(low, high, pow(v, 1.5)) + taper * 1.2 * sin(.pi * v)
            w = mix(cheek, grip, blend)
        } else {
            let bulge = mix(0.7, 1.95, clamp((s - 62) / 35))
            w = mix(low, high, pow(v, 1.7)) + bulge * taper * sin(.pi * v) * clamp((100 - s) / 30)
        }
        // The same transverse arc must follow the actual wall width. At
        // the heel this makes the flank tangent to the rear closure.
        let lowerY = soleStation(s, w / low) - 65.7
        let upperY = s > 100 ? palmStation(s, w / high) - 65.7 : shoulder.y
        let y = mix(lowerY, upperY, wallSweep(s, v))
        let z = mix(lower.z, shoulder.z, v)
        return Point3(sign * (w + lift), y, z)
    }
    func flank(_ s: Double, _ v: Double, _ rise: Double) -> Point3 { side(s, v, -1, rise) }

    func build() -> Shell {
        var m = Shell()
        // The master surface is continuous. Only the actual panel boundaries
        // are inked. Construction isocurves are an optional second layer.
        func station(_ t: Double) -> Double {
            // Quadratic spacing resolves the tight tangent at the tail.
            if t <= 0.85 { return 131.4 * t }
            let v = (t - 0.85) / 0.15
            return 131.4 * (0.85 + 0.15 * (v + v * v - v * v * v))
        }
        m.surface(184, 40, uLines: 14, vLines: 5) { u, v in top(station(u), 2 * v - 1) }
        for sign in [-1.0, 1.0] {
            m.surface(184, 32, uLines: 14, vLines: 8) { u, v in side(station(u), v, sign) }
            m.line(curve(184) { side(station($0), 0, sign) }, .rim)
            m.line(curve(184) { side(station($0), 0.055, sign, 0.05) }, .detail)
            if gaming {
                m.line(curve(148) { side((sign < 0 ? 96.2 : 102.4) * $0, 1, sign) }, .rim)
                m.line(curve(99) { side(91 * $0, 0.96, sign, 0.025) }, .seam)
            }
        }
        if gaming {
            // First 140 rows end just before s = 100. Match the denser
            // transverse sampling of the palm over the curved part only.
            m.surface(140, 12, uLines: 14, vLines: 3) { u, v in
                sole(station(140 * u / 184), 2 * v - 1)
            }
            m.surface(44, 40, uLines: 14, vLines: 10) { u, v in
                sole(station((140 + 44 * u) / 184), 2 * v - 1)
            }
            addHeel(&m)
        } else {
            m.surface(184, 12, uLines: 14, vLines: 3) { u, v in
                let s = station(u)
                let l = side(s, 0, -1)
                let r = side(s, 0, 1)
                return l + (r - l) * v
            }
        }
        for s in gaming ? [0.0] : [0.0, 131.4] {
            m.surface(80, 10, border: .seam) { u, v in
                let p = top(s, 2 * u - 1)
                let l = side(s, 0, -1)
                let r = side(s, 0, 1)
                let bottom = l + (r - l) * u
                return bottom + (p - bottom) * v
            }
        }
        if gaming {
            addPaddles(&m)
            addGrip(&m)
            addRear(&m)
            addBase(&m)
        } else {
            for sign in [-1.0, 1.0] {
                let id = sign < 0 ? "G1" : "G2"
                m.surface(48, 15, key: id, border: .control, uLines: 12, vLines: 5) { u, v in
                    top(5 + u * 52, sign * mix(0.22, 0.98, v), 0.68)
                }
                m.targets[id] = top(28, sign * 0.55, 0.7)
            }
        }
        wheel(&m)
        if gaming {
            // Fit the full external envelope, including switch caps and glides.
            var lo = Point3(repeating: Double.infinity)
            var hi = -lo
            for p in m.points {
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
            let scale = Point3(79.2, 131.4, 41.1) / (hi - lo)
            for i in m.points.indices { m.points[i] *= scale }
            m.targets = m.targets.mapValues { $0 * scale }
        }
        m.finish()
        return m
    }

    // The end ring used to collapse the palm to one vertex. Instead
    // carry all 40 columns of the upper skin down to the sole, matching
    // the 32 rows of the flanks so the silhouette is closed at any angle.
    private func addHeel(_ m: inout Shell) {
        let s = 131.4
        let bottomCenter = soleStation(s, 0)
        func wall(_ u: Double, _ v: Double) -> Point3 {
            let t = 2 * u - 1
            let edge = side(s, v, t < 0 ? -1 : 1)
            let centerY = mix(bottomCenter, s, wallSweep(s, v)) - 65.7
            let z = mix(sole(s, t).z, top(s, t).z, v)
            return Point3(abs(t) * edge.x, mix(centerY, edge.y, t * t), z)
        }
        m.surface(40, 32, uLines: 5, vLines: 8, wall)
        m.line(curve(40) { wall($0, 0) }, .rim)
        m.line(curve(40) { wall($0, 0.055) }, .detail)
    }

    // A ruled patch follows four feature curves. Its edges stay flush with
    // the body even where the front rises and the shoulder narrows.
    private func paddle(
        _ m: inout Shell, _ id: String, _ anchor: (Double, Double), _ h: Double,
        _ sample: @escaping (Double, Double, Double) -> Point3
    ) {
        func point(_ u: Double, _ v: Double) -> Point3 {
            let e = min(min(u, 1 - u) * 32, min(v, 1 - v) * 16)
            return sample(u, v, h * mix(0.55, 1, clamp(e)))
        }
        m.surface(64, 24, key: id, border: .control, uLines: 16, vLines: 8, point)
        for edge in 0..<4 {
            func uv(_ t: Double) -> (Double, Double) {
                switch edge {
                case 0: return (t, 0)
                case 1: return (1, t)
                case 2: return (t, 1)
                default: return (0, t)
                }
            }
            m.surface(64, 1, key: id) { t, k in
                let (u, v) = uv(t)
                return sample(u, v, mix(-0.05, h * 0.55, k))
            }
            m.line(
                curve(64) { t in
                    let (u, v) = uv(t)
                    return sample(u, v, 0.05)
                }, .seam, id)
        }
        m.targets[id] = point(anchor.0, anchor.1)
    }

    private func addPaddles(_ m: inout Shell) {
        // A diagonal cut continues through the two primary buttons. The
        // left paddle meets the DPI rail, the right one meets the body.
        paddle(&m, "G1", (0.38, 0.42), 0.79) { u, v, h in
            let s = mix(0.28, mix(64.1, 71.75, v), u)
            let x = mix(-6.94, -20.95 - 7.52 * pow(u, 1.08), v)
            return cap(x, s, h)
        }
        paddle(&m, "G2", (0.44, 0.49), 0.74) { u, v, h in
            let s = mix(0.16, mix(59.7, 52.85, v), u)
            let x = mix(6.94, width(s, 1) - 0.1, v)
            return cap(x, s, h)
        }
        for front in [true, false] {
            paddle(&m, front ? "G8" : "G7", (0.49, 0.53), 1.22) { u, v, h in
                let cut = 32.7 + 2.2 * v
                let s = front ? mix(0.34, cut - 0.38, u) : mix(cut + 0.38, 71.4, u)
                let x = mix(-21.4 - 7.44 * pow(s / 71.8, 1.08), -width(s, -1) + 0.12, v)
                let fold = 0.50 * clamp((v - 0.57) / 0.43) * clamp((65 - s) / 9)
                return cap(x, s, h + fold)
            }
        }
        // Full-length central spine. The rear is cut at the same angle as
        // the main key split. The slim status slit sits ahead of the wheel.
        m.surface(64, 16, border: .seam) { u, v in
            let x = mix(-6.60, 6.60, v)
            return cap(x, u * (70.0 - 0.3 * x - 1.05 * pow(abs(x) / 6.6, 10)), 0.24)
        }
        // Tilt arrows are moulded into the main keys on either side of the wheel.
        for sign in [-1.0, 1.0] {
            m.line(
                [(9.15, 32.1), (10.35, 33.45), (9.15, 34.8)].map {
                    cap(sign * $0.0, $0.1, 1.02)
                }, .detail)
            let x = sign * 6.36
            m.line(curve(64) { cap(x, $0 * (70.0 - 0.3 * x - 1.05 * pow(abs(x) / 6.6, 10)), 0.34) }, .detail)
        }
        m.line(roundedBox(0, 13.6, 6.3, 1.15, 0.53).map { cap($0.0, $0.1 - 0.22 * $0.0, 0.55) }, .control, loop: true)
        m.line(curve(20) { cap(mix(-7, 7, $0), 4, 0.45) }, .detail)
        m.panel(roundedBox(0, 33.8, 8.85, 22.45, 1.85), height: 0.5, bevel: 0.11, ink: .seam, divisions: 3, cap)
        m.panel(roundedBox(0, 56.6, 7.10, 19.3, 1.50), height: 0.47, bevel: 0.08, ink: .seam, divisions: 3, cap)
        paddle(&m, "mode", (0.5, 0.5), 1.10) { u, v, h in
            let x = mix(-2.97, 2.97, v)
            return cap(x, mix(47.4 + 0.73 * pow(abs(x) / 2.97, 6), 56.6 - 0.31 * x, u), 0.43 + h)
        }
        paddle(&m, "G9", (0.53, 0.5), 0.97) { u, v, h in
            let x = mix(-2.97, 2.97, v)
            return cap(x, mix(57.47, 65.55 - 0.76 * pow(abs(x) / 2.97, 6), u) - 0.30 * x, 0.43 + h)
        }
        m.line(
            curve(36) { t in
                cap(1.22 * cos(2 * .pi * t), 51.7 + 1.45 * sin(2 * .pi * t), 1.59)
            }, .detail, "mode")
        for d in [-0.75, 0.75] {
            m.line(
                curve(15) { t in
                    let x = mix(-1.33, 1.33, t)
                    return cap(x, 61.3 + d - 0.3 * x, 1.49)
                }, .detail, "G9")
        }
    }
    private func addGrip(_ m: inout Shell) {
        // The hinge key and the paired side paddles form a continuous floating
        // strip. Their top edges follow the receding left shoulder, their
        // lower edges meet the rounded triangular rubber inlay.
        for front in [true, false] {
            let id = front ? "G5" : "G4"
            paddle(&m, id, (0.50, 0.52), 1.5) { u, v, h in
                let start = front ? mix(50.5, 54.7, v) : 72.3 - 0.12 * v
                let stop = front ? 71.3 + 0.48 * v : mix(89.0, 92.0, v)
                let s = mix(start, stop, u)
                let k = clamp((s - 51.0) / 41.0)
                let low = 20.1 + 4.15 * k + 0.62 * sin(k * .pi)
                let high = 27.5 + 4.0 * k + 0.55 * sin(k * .pi)
                let z = mix(low, high, v)
                let p = flank(s, (z - 0.75) / (top(s, -1).z - 0.75), 0)
                let reach = mix(-35.25, -28.1, k) - 0.75 * sin(k * .pi)
                let face = min(p.x - 0.36, reach)
                return Point3(mix(p.x, face, clamp(h / 0.82)) - 0.42 * h, p.y, z)
            }
        }
        // The side buttons sit in a continuous inset in the rigid upper shell.
        // Both the rail and its angled ends follow the slope of the thumb grip.
        func rail(_ s: Double, _ z: Double) -> Point3 {
            flank(s, clamp((z - 0.75) / (top(s, -1).z - 0.75)), 0.28)
        }
        m.line(curve(60) { t in rail(53.8 + 39.7 * t, 28.5 + 4.15 * t + 0.60 * sin(t * .pi)) }, .seam)
        m.line(curve(40) { t in rail(49.7 + 4.1 * t, 19.9 + 8.6 * t) }, .seam)
        m.line(curve(40) { t in rail(89.1 + 4.4 * t, 23.7 + 8.95 * t) }, .seam)
        // Raised sloping DPI lever and the smaller recessed hinge beneath it.
        paddle(&m, "G6", (0.50, 0.51), 2.45) { u, v, h in
            let corner = pow(abs(2 * v - 1), 6)
            let s = mix(mix(49.0, 40.5, v) + corner, mix(61.2, 52.4, v) - corner, u)
            let z = mix(7.2 + 1.6 * u, 18.2 + 1.45 * u, v)
            let p = flank(s, (z - 0.75) / (top(s, -1).z - 0.75), 0)
            return Point3(mix(p.x, -35.2 + 0.7 * v, clamp(h / 1.34)) - 0.44 * h, p.y, z)
        }
        // Grip inlays. Their hand-fit boundaries taper into the rear seam.
        for sign in [-1.0, 1.0] {
            func border(_ v: Double) -> Double {
                sign < 0 ? (110.1 - 14.9 * pow(v, 2.4) - 12.6 * pow(1 - v, 5)) : 93.0 - 16 * pow(v, 2.6)
            }
            m.line(curve(50) { side(border($0), $0, sign, 0.10) }, .rim)
            m.line(curve(50) { side(border($0) + 0.76, $0, sign, 0.10) }, .seam)
            if sign < 0 {
                m.line(curve(28) { side(57.4 + 2.25 * $0, 0.065 + 0.31 * $0, sign, 0.16) }, .seam)
                m.line(curve(70) { side(57.8 + 33.1 * $0, 0.074, sign, 0.14) }, .control)
                m.line(curve(33) { side(91 + 16.8 * $0, 0.07 + 0.17 * $0, sign, 0.14) }, .seam)
            }
            let count = sign < 0 ? 38 : 56
            for i in 0..<count {
                let frac = Double(i) / Double(count)
                let a = sign < 0 ? 58.7 + 49 * frac : 7.0 + 84 * frac
                let limit = sign < 0 ? mix(0.59, 0.91, clamp((a - 86) / 14)) : 0.93
                var rib: [Point3] = []
                for j in 0...28 {
                    let v = mix(0.115, limit, Double(j) / 28)
                    let s = a - 9.5 * v
                    if s < border(v) - 0.6 && (sign > 0 || s > 60.9 - 13 * v) && s > 2 {
                        rib.append(side(s, v, sign, 0.06))
                    }
                }
                m.line(rib, .texture)
            }
        }
    }

    private func addRear(_ m: inout Shell) {
        // Back of the saddle, with a short angled branch at either end.
        for offset in [0.0, 1.9] {
            m.line(
                curve(97) { t in
                    let a = t * 2 - 1
                    let s = 101.5 + 2.9 * a - 3.5 * pow(abs(a), 6.4) + offset
                    return top(s, a, 0.08)
                }, offset == 0 ? .rim : .seam)
        }
        for sign in [-1.0, 1.0] {
            guard sign > 0 else { continue }
            let cross = 100.8
            for offset in [0.0, 1.25] {
                m.line(
                    curve(51) { u in
                        side(cross + 18.8 * pow(u, 0.76) + offset, 1 - u, sign, 0.08)
                    }, offset == 0 ? .rim : .seam)
            }
        }
        // Offset G emblem on the saddle, just below the left click.
        func logo(_ x: Double, _ y: Double) -> Point3 { cap(x - 16.4, 79.1 + y, 0.16) }
        for r in [6.68, 3.97] {
            m.line(
                curve(55) { t in
                    let a = mix(1.53, 4.74, t)
                    return logo(r * cos(a), r * sin(a))
                }, .control)
        }
        for y in [-1.0, 1.0] { m.line([logo(0, 4 * y), logo(0, 6.65 * y)], .control) }
        m.line(
            [(0.1, -1.35), (6.46, -1.35), (6.46, 4.6), (3.65, 4.6), (3.65, 1.35), (0.1, 1.35)]
                .map { logo($0.0, $0.1) }, .control, loop: true)
        // Slightly inset stepped notch where the two narrow DPI buttons meet.
        m.line(
            curve(20) { v in
                let s = 32.7 + 2.2 * v
                return cap(mix(-24.8, -width(s, -1) + 0.18, v), s - 1.65 * v, 1.95)
            }, .detail)
        // USB-C socket follows the undercut nose.
        for factor in [1.0, 1.34] {
            m.line(
                roundedBox(0, 6.1, 9 * factor, 3.6 * factor, 1.7).map { x, z in
                    let p = cap(x, 0, 0)
                    return Point3(x, mix(18.7 - 65.7, p.y, (z - 0.75) / (p.z - 0.75)) - 0.42, z)
                }, .detail, loop: true)
        }
    }
    private func wheel(_ m: inout Shell) {
        let center = gaming ? 36.45 : 35.0
        let z = gaming ? 25.1 : cap(0, center, 0).z - 2.5
        let tau = 2 * Double.pi
        func ring(_ x: Double, _ a: Double, _ r: Double) -> Point3 {
            let r = r * (gaming ? 12.7 / 10.9 : 1.0)
            return Point3(x * (gaming ? 6.5 / 8.5 : 1.0), center - 65.7 + r * sin(a), z + r * cos(a))
        }
        m.surface(96, 16, key: "G3", border: .control) { u, v in
            ring(4.25 * (2 * v - 1), tau * u, 10.9 - 0.5 * pow(abs(2 * v - 1), 6))
        }
        for i in 0..<56 {
            let a = tau * Double(i) / 56
            m.line(curve(8) { ring(-3.6 + 7.2 * $0, a + ($0 - 0.5) * 0.095, 10.94) }, .detail, "G3")
        }
        for sign in [-1.0, 1.0] {
            m.surface(96, 5, key: "G3", border: .seam) { u, v in ring(4.25 * sign, tau * u, v * 10.45) }
            for r in [5.0, 8.0, 9.8] { m.line(curve(96) { ring(4.30 * sign, tau * $0, r) }, .seam, "G3") }
            m.line(curve(96) { ring(3.5 * sign, tau * $0, 10.9) }, .control, "G3")
        }
        m.targets["G3"] = ring(0, -0.26, 10.94)
    }

    private func addBase(_ m: inout Shell) {
        func foot(_ x: Double, _ s: Double, _ lift: Double) -> Point3 { Point3(x, s - 65.7, 0.75 - lift) }
        // Leading V skate, displaced thumb glide, and U-shaped sensor pad.
        let nose = [
            (-21.1, 33.1), (-6.0, 25.0), (-4.8, 24.7), (5.5, 24.7), (7.0, 25.05), (21.3, 32.8),
            (21.65, 48.6), (20.9, 49.2), (2.1, 41.9), (-2.1, 41.9), (-20.5, 50.0), (-21.55, 49.1),
        ]
        for gap in [0.0, 0.8] {
            m.line(nose.map { foot($0.0, $0.1 + gap, 0.65) }, .seam, loop: true)
        }
        m.panel(
            [(-25.5, 53.0), (-39.1, 61.4), (-42.0, 88.4), (-30.2, 94.0), (-25.1, 93.2), (-24.4, 54.2)],
            height: 0.65, ink: .seam, foot)
        for r in [5.8, 7.55] {
            let path = curve(56) { t in
                let a = mix(2.46, 6.96, t)
                return foot(r * sin(a), 66 - r * cos(a), 0.61)
            }
            m.line(path, .seam)
        }
        for a in [2.46, 6.96] {
            m.line([5.8, 7.55].map { foot($0 * sin(a), 66 - $0 * cos(a), 0.61) }, .seam)
        }
        m.line(roundedBox(0, 66.1, 5.8, 8.2, 2.65).map { foot($0.0, $0.1, 0.52) }, .control, loop: true)
        for r in [16.65, 17.1] {
            m.line(curve(96) { foot(r * sin(2 * .pi * $0), 97.6 + r * cos(2 * .pi * $0), 0.48) }, .rim)
        }
        for r in [18.5, 24.0] {
            m.line(
                curve(90) { t in
                    let a = mix(-1.60, 1.60, t)
                    return foot(r * sin(a), 97.3 + r * cos(a), 0.75)
                }, .seam)
        }
        for a in [-1.60, 1.60] {
            m.line([18.5, 24.0].map { foot($0 * sin(a), 97.3 + $0 * cos(a), 0.75) }, .seam)
        }
        m.panel(roundedBox(-15.3, 75.65, 11.1, 12.5, 5.35), height: 0.55, key: "power", divisions: 2, foot)
        m.line(
            curve(44) { foot(-15.3 + 4.55 * sin(2 * .pi * $0), 74.9 + 4.55 * cos(2 * .pi * $0), 0.71) }, .detail,
            "power")
    }
}
