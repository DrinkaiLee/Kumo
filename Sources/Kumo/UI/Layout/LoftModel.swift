import Foundation
import simd

/// Longitudinal stations (front to rear) and local button outlines, in millimetres.
/// Only validated values reach the shell tessellator.
struct LoftModel: Codable {
    let sections: [[Double]]
    let panels: [Panel]

    struct Panel: Codable {
        let key: String
        let side: String
        let outline: [[Double]]
        let rise: Double
    }

    private struct Invalid: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    func build(dimensions: [Double], targets: Set<String>) throws -> Shell {
        guard dimensions.count == 3, dimensions.allSatisfy(\.isFinite),
            (30...300).contains(dimensions[0]), (20...200).contains(dimensions[1]),
            (8...150).contains(dimensions[2])
        else { throw Invalid("机身尺寸应为长度 30–300、宽度 20–200、高度 8–150 毫米。") }
        let length = dimensions[0]
        let width = dimensions[1]
        let height = dimensions[2]
        guard (3...64).contains(sections.count), sections.first?.first == 0, sections.last?.first == length else {
            throw Invalid("请提供 3–64 个截面，首尾纵坐标分别为 0 和机身长度。")
        }
        for (i, row) in sections.enumerated() {
            guard row.count == 5, row.allSatisfy(\.isFinite),
                i == 0 || row[0] - sections[i - 1][0] >= 0.001 - 1e-10,
                row[1] >= 0, row[2] >= 0, row[1] + row[2] <= width + 1e-8,
                row[3] <= height, row[4] >= 0, row[4] <= row[3]
            else { throw Invalid("第 \(i+1) 个截面的数值、顺序或范围有误，请检查纵坐标、左右半宽、冠高和肩降。") }
            if i > 0 && i + 1 < sections.count && min(row[1], row[2], row[3] - row[4]) <= 0 {
                throw Invalid("第 \(i+1) 个截面的左右半宽和肩高必须大于 0。")
            }
        }
        guard (1...64).contains(panels.count), Set(panels.map(\.key)) == targets, targets.count == panels.count,
            panels.reduce(0, { $0 + $1.outline.count }) <= 512
        else { throw Invalid("请为每个实体目标提供唯一面板，面板总数为 1–64 个，轮廓总共最多 512 个点。") }
        let caps = try panels.map { try Cap($0, length: length) }
        let body = Body(length: length, sections: sections)
        var shell = Shell()
        body.addShell(to: &shell)
        // Reject geometry collapsed by tiny values or stations narrower than
        // the sampling grid. A face-on projection needs two finite extents.
        var lower = Point3(repeating: Double.infinity)
        var upper = -lower
        for p in shell.points {
            lower = simd_min(lower, p)
            upper = simd_max(upper, p)
        }
        guard upper.x - lower.x >= 1, upper.z - lower.z >= 1 else {
            throw Invalid("截面生成的外壳宽度或高度不足 1 毫米，请检查截面宽高和间距。")
        }
        for cap in caps { body.add(cap, to: &shell) }
        shell.finish()
        return shell
    }
}

extension LoftModel {
    private enum Side: String { case top, left, right, bottom }
    private struct Cap {
        let key: String
        let side: Side
        let outline: [(Double, Double)]
        let rise: Double
        let center: (Double, Double)

        init(_ panel: Panel, length: Double) throws {
            guard let face = Side(rawValue: panel.side), panel.rise.isFinite, (0...12).contains(panel.rise),
                (3...32).contains(panel.outline.count)
            else { throw Invalid("面板 \(panel.key) 需要有效的表面、0–12 毫米的凸起和 3–32 个轮廓点。") }
            let lower = face == .left || face == .right ? 0.0 : -1.0
            let ring = try panel.outline.map { row -> SIMD2<Double> in
                guard row.count == 2, row.allSatisfy(\.isFinite), (0...length).contains(row[0]),
                    (lower...1).contains(row[1])
                else {
                    throw Invalid("面板 \(panel.key) 的每个点应含纵坐标和 \(Int(lower)) 到 1 之间的表面坐标。")
                }
                return SIMD2(row[0], row[1])
            }
            // Shell.panel fans triangles out from the pivot. Require exactly
            // one winding around an interior point, including for concave caps.
            func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.y - b.x * a.y }
            let pairs = zip(ring, ring.dropFirst() + [ring[0]])
            var area = 0.0
            var moment = SIMD2<Double>.zero
            for (a, b) in pairs {
                let weight = cross(a, b)
                area += weight
                moment += (a + b) * weight
            }
            guard abs(area) > 0.002 else { throw Invalid("面板 \(panel.key) 的轮廓面积过小。") }
            let pivot = moment / (3 * area)
            var angle = 0.0
            for (a, b) in pairs {
                let p = a - pivot
                let q = b - pivot
                let det = cross(p, q)
                guard det * (area < 0 ? -1 : 1) > 1e-10 else {
                    throw Invalid("面板 \(panel.key) 的轮廓应环绕重心依次排列，请检查重复点、凹陷或交叉。")
                }
                angle += atan2(abs(det), simd_dot(p, q))
            }
            guard abs(angle - 2 * .pi) < 1e-6 else { throw Invalid("面板 \(panel.key) 的轮廓发生自交。") }
            key = panel.key
            side = face
            outline = ring.map { ($0.x, $0.y) }
            rise = panel.rise
            center = (pivot.x, pivot.y)
        }
    }

    private struct Body {
        typealias Profile = SIMD4<Double>
        let length: Double
        let knots: [Double]
        let values: [Profile]
        let slopes: [Profile]

        init(length: Double, sections: [[Double]]) {
            self.length = length
            // A cosine sweep provides extra samples and circular tangents
            // at both ends. Interpolate shoulder drop as a fraction of height.
            let t = sections.map { acos(clamp(1 - 2 * $0[0] / length, -1, 1)) / .pi }
            let y = sections.map { Profile($0[1], $0[2], $0[3], $0[3] > 0 ? $0[4] / $0[3] : 0) }
            let secants = (1..<t.count).map { (y[$0] - y[$0 - 1]) / (t[$0] - t[$0 - 1]) }
            knots = t
            values = y
            // Harmonic-mean tangents prevent narrow or uneven stations
            // from introducing an overshoot between measured values.
            slopes = y.indices.map { i in
                if i == 0 { return secants[0] }
                if i + 1 == y.count { return secants[i - 1] }
                var slope = Profile.zero
                for j in 0..<4 {
                    let a = secants[i - 1][j]
                    let b = secants[i][j]
                    if a * b > 0 { slope[j] = 2 * a * b / (a + b) }
                }
                return slope
            }
        }

        func station(_ t: Double) -> Double { length * 0.5 * (1 - cos(.pi * t)) }

        func sample(_ s: Double) -> Profile {
            let t = acos(clamp(1 - 2 * s / length, -1, 1)) / .pi
            let j = knots.firstIndex { $0 > t } ?? (knots.count - 1)
            let i = j - 1
            let interval = knots[j] - knots[i]
            let u = (t - knots[i]) / interval
            let blend = u * u * (3 - 2 * u)
            let base = values[i] * (1 - blend) + values[j] * blend
            let tangent = slopes[i] * (1 - u) - slopes[j] * u
            return base + tangent * (interval * u * (1 - u))
        }

        func at(_ side: Side, _ s: Double, _ u: Double, _ raise: Double = 0) -> Point3 {
            let profile = sample(s)
            let h = profile.z
            let drop = profile.w * h
            let y = s - 0.5 * length
            let w = u < 0 ? profile.x : profile.y
            switch side {
            case .top:
                let arch = mix(u * u, 1 - sqrt(max(0, 1 - u * u)), 0.66)
                return Point3(u * w, y, h - drop * arch + raise)
            case .left, .right:
                let sign = side == .left ? -1.0 : 1.0
                let shoulder = side == .left ? profile.x : profile.y
                let flare = sin(.pi * 0.5 * u)
                let width = shoulder * mix(0.84, 1, flare)
                return Point3(sign * (width + raise), y * mix(0.88, 1, flare), u * (h - drop))
            case .bottom:
                return Point3(0.84 * u * w, 0.88 * y, -raise)
            }
        }

        func addShell(to shell: inout Shell) {
            shell.surface(144, 40, uLines: 9, vLines: 4) { t, v in
                at(.top, station(t), sin(.pi * (v - 0.5)))
            }
            shell.surface(144, 12, uLines: 9, vLines: 3) { t, v in at(.bottom, station(t), 2 * v - 1) }
            for side in [Side.left, .right] {
                shell.surface(144, 18, uLines: 9, vLines: 6) { t, v in at(side, station(t), v) }
                for (level, ink) in [(0.0, Ink.rim), (0.083, .seam), (0.959, .detail), (1, .rim)] {
                    shell.line(curve(144) { at(side, station($0), level) }, ink)
                }
            }
            // End caps also close a flat nose or heel with a non-zero width.
            for s in [0.0, length] {
                let profile = sample(s)
                guard profile.x + profile.y > 0 else { continue }
                func end(_ t: Double, _ v: Double) -> Point3 {
                    let u = sin(.pi * (t - 0.5))
                    let edge = at(u < 0 ? .left : .right, s, v)
                    return Point3(abs(u) * edge.x, edge.y, at(.top, s, u).z * v)
                }
                shell.surface(40, 18, vLines: 6, end)
                shell.line(curve(40) { end($0, 0) }, .rim)
                shell.line(curve(40) { end($0, 1) }, .rim)
            }
        }

        func add(_ cap: Cap, to shell: inout Shell) {
            // Keep a flush panel just above the body in the depth buffer.
            let rise = max(0.12, cap.rise)
            let primary = cap.key == "G1" || cap.key == "G2"
            let roller = rollerSize(for: cap)
            shell.panel(
                cap.outline, height: roller != nil ? 0.14 : rise, key: cap.key,
                bevel: primary ? 0.04 : 0.11, divisions: max(3, min(12, 96 / cap.outline.count)),
                pivot: cap.center
            ) { s, u, h in at(cap.side, s, u, h) }
            if let roller { addRoller(cap, span: roller.span, half: roller.half, to: &shell) }
        }

        func rollerSize(for cap: Cap) -> (span: Double, half: Double)? {
            guard cap.side == .top, cap.key == "G3", cap.rise > 0.5 else { return nil }
            let (s, u) = cap.center
            let lo = cap.outline.map { $0.0 }.min() ?? s
            let hi = cap.outline.map { $0.0 }.max() ?? s
            let left = cap.outline.map { $0.1 }.min() ?? u
            let right = cap.outline.map { $0.1 }.max() ?? u
            let span = min(s - lo, hi - s) * 0.91
            let half = min(u - left, right - u) * 0.80
            let width = at(.top, s, u + half).x - at(.top, s, u - half).x
            guard span > 0.5, width > 0.1, 2 * span > width else { return nil }
            return (span, half)
        }

        /// The top middle button supplies its own aperture. Fit a treaded
        /// curved wheel inside it, retaining the cap's picking key.
        func addRoller(_ cap: Cap, span: Double, half: Double, to shell: inout Shell) {
            let (s, u) = cap.center
            func tread(_ v: Double, _ x: Double, _ depth: Double = 1) -> Point3 {
                let height = cap.rise * cos((v - 0.5) * .pi) * (1 - 0.12 * pow(abs(x), 5))
                return at(.top, s + span * (2 * v - 1), u + half * x, 0.12 + (height - 0.12) * depth)
            }
            shell.surface(60, 16, key: cap.key) { v, x in tread(v, 2 * x - 1) }
            for sign in [-1.0, 1.0] {
                shell.surface(60, 2, key: cap.key) { v, d in tread(v, sign, d) }
                shell.line(curve(60) { tread($0, sign) }, .control, cap.key)
                shell.line(curve(60) { tread($0, 0.77 * sign) }, .detail, cap.key)
            }
            for i in 1..<14 {
                shell.line(curve(8) { tread(Double(i) / 14, 1.48 * ($0 - 0.5)) }, .detail, cap.key)
            }
            shell.targets[cap.key] = tread(0.5, 0)
        }
    }
}
