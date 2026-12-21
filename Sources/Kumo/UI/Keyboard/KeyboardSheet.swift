import Foundation
import simd

extension KeyboardAssembly {
    struct Cutout {
        let center: SIMD2<Double>
        let size: SIMD2<Double>
        let round: Bool
        let key: String?
        init(_ center: SIMD2<Double>, _ width: Double, _ height: Double? = nil, key: String? = nil) {
            self.center = center
            self.size = SIMD2(width, height ?? width)
            self.round = height == nil
            self.key = key
        }
        var left: Double { center.x - size.x/2 }
        var right: Double { center.x + size.x/2 }
        var back: Double { center.y - size.y/2 }
        var front: Double { center.y + size.y/2 }
    }

    /// Partition the sheet only at hole boundaries. No hidden triangles span
    /// a socket or through-hole, including when viewed from the solder side.
    static func sheet(_ holes: [Cutout], z: Double, top: Double) -> Shell {
        var shell = Shell()
        let x = width/2, y = height/2
        let perimeter = Shell.outline(.zero, width, height, 0)
        shell.solid([(perimeter,z,.seam), (perimeter,top,.rim)], hollow: true)
        let ys = Set(holes.flatMap { [$0.back, $0.front] } + [-y,y]).sorted()
        for (a, b) in zip(ys, ys.dropFirst()) where b-a > 0.0001 {
            let middle = (a+b)/2
            let active = holes.filter { $0.back < middle && middle < $0.front }.sorted { $0.left < $1.left }
            var previous = -x
            for i in 0...active.count {
                let end = i == active.count ? x : active[i].left
                precondition(end >= previous - 0.0001, "Overlapping keyboard apertures")
                if end > previous {
                    let base = shell.points.count
                    for h in [z,top] {
                        shell.points += [Point3(previous,a,h),Point3(end,a,h),Point3(end,b,h),Point3(previous,b,h)]
                    }
                    for (i,j,k) in [(0,2,1),(0,3,2),(4,5,6),(4,6,7)] {
                        shell.faces.append(Face(a: base+i,b: base+j,c: base+k,key:nil))
                    }
                }
                if i < active.count { previous = active[i].right }
            }
        }
        for hole in holes {
            if hole.round {
                let r = hole.size.x/2
                let ring = Shell.circle(hole.center, r, 16)
                let patch = ring.map { point -> SIMD2<Double> in
                    let d = point - hole.center
                    return hole.center + d * (r / max(abs(d.x),abs(d.y)))
                }
                shell.solid([(patch,top,nil), (ring,top,.detail), (ring,z,.detail), (patch,z,nil)],
                            key: hole.key, hollow: true, ribs: false)
            } else {
                let ring = Shell.outline(hole.center, hole.size.x, hole.size.y, 0)
                shell.solid([(ring,top,.detail), (ring,z,.detail)], key: hole.key, hollow: true)
            }
        }
        return shell
    }
}
