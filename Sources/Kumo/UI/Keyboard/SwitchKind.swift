import Foundation

/// The same side profile drives both cam legs and the enlarged section in
/// the inspection view. Each sample is (height above PCB, outward reach).
enum SwitchKind: String, CaseIterable {
    case linear, tactile
    var title: String { self == .linear ? "线性轴" : "段落轴" }
    var feature: String { self == .linear ? "连续斜面" : "段落凸起" }
    var profile: [SIMD2<Double>] {
        let straight = [
            SIMD2(6.15, 3.12), SIMD2(6.6, 3.32), SIMD2(7.15, 3.56),
            SIMD2(7.6, 3.76), SIMD2(8.1, 3.98), SIMD2(8.55, 4.18), SIMD2(9.1, 4.18),
        ]
        guard self == .tactile else { return straight }
        return [
            straight[0], SIMD2(6.6, 3.30), SIMD2(7.15, 4.21), SIMD2(7.6, 4.54),
            SIMD2(8.1, 4.42), SIMD2(8.55, 4.18), straight[6],
        ]
    }

    func accent(dark: Bool) -> String {
        switch self {
        case .linear: return dark ? "#FFBE71" : "#9E4D05"
        case .tactile: return dark ? "#72C8FF" : "#075DA7"
        }
    }
}

extension Shell {
    mutating func stemLegs(at c: SIMD2<Double>, kind: SwitchKind, key: String, lift: Double) {
        let section = kind.profile
        for side in [-1.0, 1.0] {
            let x = c.x + side * 2.22
            let body = 2.23
            let loops: [([SIMD2<Double>], Double, Ink?)] = section.enumerated().map { i, p in
                let center = SIMD2(x, c.y - (body + p.y) * 0.5)
                let ink: Ink? = i == 0 || i == section.count - 1 ? .control : nil
                return (Self.outline(center, 1.04, p.y - body, 0), p.x + lift, ink)
            }
            solid(loops, key: key, ribs: false)
            for dx in [-0.52, 0.52] {
                line(section.map { Point3(x + dx, c.y - $0.y, $0.x + lift) }, .selected, key)
                line(
                    [Point3(x + dx, c.y - body, section[0].x + lift), Point3(x + dx, c.y - body, 7.6 + lift)], .detail,
                    key)
            }
        }
    }
}
