import Foundation
import simd

extension KeyboardAssembly {
    static func plate(_ layout: KeyboardLayout) -> Shell {
        let keys = layout.keys
        var holes = [Cutout]()
        for key in keys {
            holes.append(Cutout(key.center, 14, 14, key: key.id))
            let upright = key.height > 1
            for post in stabilizers(key) {
                holes.append(Cutout(post, upright ? 12 : 6.6, upright ? 6.6 : 12, key: key.id))
            }
        }
        var shell = sheet(holes, z: plateHeight - plateThickness, top: plateHeight)
        shell.installInKeyboard()
        return shell
    }

    static func switches(_ layout: KeyboardLayout, kind: SwitchKind) -> Shell {
        var shell = Shell()
        for key in layout.keys {
            let c = key.center
            shell.switchBase(c, key: key.id, open: false)
            shell.switchCover(c, key: key.id, lift: 0)
            let stem = shell.points.count
            shell.switchStem(c, key: key.id, lift: 0, kind: kind)
            shell.travelRanges[key.id, default: []].append(stem..<shell.points.count)
            shell.targets[key.id] = Point3(c, 14)
            let posts = stabilizers(key)
            guard posts.count == 2 else { continue }
            let upright = key.height > 1
            let bend = upright ? SIMD2(6.1, 0.0) : SIMD2(0.0, 6.1)
            for post in posts {
                shell.block(
                    post, upright ? 11.9 : 6.5, upright ? 6.5 : 11.9, 1.2, 7.6, .seam,
                    bevel: 0.6, key: key.id)
                let slider = shell.points.count
                shell.block(post, 5.1, 5.1, 7.6, 10.1, .control, bevel: 0.4, key: key.id)
                shell.cross(post, from: 10.1, to: 13.95, key: key.id, ink: .control)
                shell.travelRanges[key.id, default: []].append(slider..<shell.points.count)
            }
            let bar = [posts[0], posts[0] + bend, posts[1] + bend, posts[1]]
            for side in [-0.3, 0.3] {
                shell.line(bar.map { Point3($0 + bend * (side / 6.1), 7.8) }, .seam, key.id)
            }
        }
        shell.installInKeyboard()
        return shell
    }

    /// The inspection view uses the same housings and stem as the plate.
    /// Separate along the travel axis, exposing the spring and contact leaves.
    static func exploded(_ kind: SwitchKind) -> Shell {
        var shell = Shell()
        shell.switchBase(.zero, key: "base", open: true)
        shell.switchCover(.zero, key: "cover", lift: 26)
        shell.switchStem(.zero, key: "stem", lift: 10, kind: kind)
        shell.spring()
        shell.contacts()
        shell.finish()
        return shell
    }
}

extension Shell {
    fileprivate mutating func switchBase(_ center: SIMD2<Double>, key: String, open: Bool) {
        let bottom = Self.outline(center, 13.75, 13.75, 0.65)
        let lip = Self.outline(center, 15.6, 15.6, 0.9)
        var shell: [([SIMD2<Double>], Double, Ink?)] =
            [(bottom, 0, .seam), (bottom, 5, .detail), (lip, 5, .seam), (lip, 5.7, .control)]
        if open {
            let inside = Self.outline(center, 12.3, 12.3, 0.55)
            shell += [(inside, 5.7, .control), (inside, 1.0, .detail)]
        }
        solid(shell, key: key)
        let pin = Self.circle(center, 1.9)
        solid([(pin, -3.2, .seam), (pin, 0, .detail)], key: key, ribs: false)
        for side in KeyboardAssembly.locators {
            let peg = Self.circle(center + side, 0.78, 8)
            solid([(peg, -2.6, .seam), (peg, 0, .detail)], key: key, ribs: false)
        }
        for contact in [KeyboardAssembly.common, KeyboardAssembly.column] {
            block(center + contact, 0.84, 0.42, -3.55, 0, .selected, key: key)
        }
        if open {
            let guide = Self.circle(center, 1.84, 24)
            let bore = Self.circle(center, 1.18, 24)
            solid(
                [(guide, 1, .detail), (guide, 5.45, .control), (bore, 5.45, .seam), (bore, 1, nil)],
                key: key, hollow: true, ribs: false)
            for dx in [-5.4, 5.4] {
                block(center + SIMD2(dx, 0), 1.3, 4.8, 1, 5.8, .seam, bevel: 0.18, key: key)
            }
        }
    }

    fileprivate mutating func switchCover(_ c: SIMD2<Double>, key: String, lift: Double) {
        let lip = Self.outline(c, 15.4, 15.4, 0.85)
        let middle = Self.outline(c, 14.6, 14.6, 0.7)
        let face = Self.outline(c, 11.8, 11.8, 0.8)
        let slot = Self.outline(c, 7.2, 5.9, 0.38)
        let underside = Self.outline(c, 12.8, 12.8, 0.46)
        solid(
            [
                (lip, 5.7 + lift, .seam), (middle, 7.2 + lift, .detail), (face, 10.85 + lift, .control),
                (slot, 10.85 + lift, .seam), (slot, 9.65 + lift, .detail), (underside, 5.7 + lift, .detail),
                (lip, 5.7 + lift, nil),
            ], key: key, hollow: true)
        for side in [-1.0, 1.0] {
            let p = c + SIMD2(0, 4.45 * side)
            ring(Self.outline(p, 4.4, 1.35, 0.26), 10.92 + lift, .detail, key)
            if lift > 0 {
                for x in [-4.3, 4.3] {
                    block(c + SIMD2(x, side * 7.42), 2.3, 0.8, 3.8 + lift, 6.6 + lift, .seam, bevel: 0.15, key: key)
                }
            }
        }
    }

    fileprivate mutating func cross(_ c: SIMD2<Double>, from z: Double, to top: Double, key: String, ink: Ink) {
        let a = 2.03
        let b = 0.64
        let cross = [
            SIMD2(-b, -a), SIMD2(b, -a), SIMD2(b, -b), SIMD2(a, -b), SIMD2(a, b), SIMD2(b, b),
            SIMD2(b, a), SIMD2(-b, a), SIMD2(-b, b), SIMD2(-a, b), SIMD2(-a, -b), SIMD2(-b, -b),
        ]
        let profile = cross.map { c + $0 }
        solid([(profile, z, .detail), (profile, top, ink)], key: key)
    }

    fileprivate mutating func switchStem(_ c: SIMD2<Double>, key: String, lift: Double, kind: SwitchKind) {
        block(c, 6.5, 5.45, 7.6 + lift, 10.4 + lift, .seam, bevel: 0.45, key: key)
        cross(c, from: 10.4 + lift, to: 14 + lift, key: key, ink: .selected)
        stemLegs(at: c, kind: kind, key: key, lift: lift)
        if lift > 0 {
            for side in [-1.0, 1.0] {
                block(c + SIMD2(3.94 * side, 0), 1.4, 3.1, 6.7 + lift, 9.3 + lift, .seam, bevel: 0.14, key: key)
            }
            let post = Self.circle(c, 1.02, 20)
            solid([(post, 5.0 + lift, .control), (post, 7.6 + lift, .detail)], key: key, ribs: false)
        }
    }

    fileprivate mutating func spring() {
        // A swept wire tube with a centreline and visible inner/outer contours.
        let steps = 192
        let sides = 8
        let base = points.count
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let a = t * 12 * Double.pi
            let d = Point3(cos(a), sin(a), 0)
            let center = d * 2.63 + Point3(0, 0, 7.2 + t * 7.0)
            for j in 0..<sides {
                let b = Double(j) * 2 * Double.pi / Double(sides)
                points.append(center + (d * cos(b) + Point3(0, 0, sin(b))) * 0.185)
                if i == 0 { continue }
                let p = base + i * sides + j
                let q = base + i * sides + (j + 1) % sides
                faces.append(Face(a: p - sides, b: p, c: q, key: "spring"))
                faces.append(Face(a: p - sides, b: q, c: q - sides, key: "spring"))
                if j == 2 { strokes.append(Edge(a: p - sides, b: p, ink: .selected, key: "spring")) }
            }
        }
    }

    fileprivate mutating func contacts() {
        // A stationary blade and a bent moving leaf stand behind the coil.
        for (i, site) in [KeyboardAssembly.common, KeyboardAssembly.column].enumerated() {
            let foot = SIMD2(site.x, site.y)
            let tip = SIMD2(i == 0 ? 1.1 : 2.4, -5.0)
            solid(
                [
                    (Self.outline(foot, 1.75, 0.35, 0), 1.1, .seam),
                    (Self.outline(foot, 1.75, 0.35, 0), 5.65, .seam),
                    (Self.outline(tip, 0.35, 1.9, 0), 8.5, .control),
                    (Self.outline(tip, 0.35, 1.9, 0), 11.5, .selected),
                ], key: "contacts")
            block(tip + SIMD2(i == 0 ? 0.28 : -0.28, 0), 0.44, 0.94, 9.7, 10.7, .selected, key: "contacts")
        }
    }
}
