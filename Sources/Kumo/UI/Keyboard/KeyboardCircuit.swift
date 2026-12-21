import Foundation
import simd

extension KeyboardAssembly {
    /// A physical row and the integer column of its switch centre form an
    /// unambiguous scan address even with staggered keys and a tall numpad.
    struct Site {
        let key: KeyboardKey
        var center: SIMD2<Double> { key.center }
        var row: Int { key.row }
        var col: Int { Int(key.bounds.midX) }
        var via: SIMD2<Double> { center + SIMD2(-6.95,-8.45) }
        var pin: SIMD2<Double> { center + column }
        var lane: SIMD2<Double> { center + SIMD2(7.68,column.y) }
    }
    static let controlCenter = SIMD2(5.5,0.75) * KeyboardLayout.unit + SIMD2(-7.0,0.0)
    static func terminal(_ side: Int, _ index: Int) -> SIMD2<Double> {
        let n = [SIMD2(1.0,0.0),SIMD2(0.0,1.0),SIMD2(-1.0,0.0),SIMD2(0.0,-1.0)][side]
        return controlCenter + n * 7.95 + SIMD2(-n.y,n.x) * ((Double(index) - 5.5)*1.12)
    }

    static let screws = [-1.0,1.0].flatMap { sign in
        [-0.45,0.0,0.45].map { SIMD2($0 * width, sign * (height/2 - 2.6)) }
    }

    static func board(_ layout: KeyboardLayout) -> Shell {
        let sites = layout.keys.map(Site.init)
        var holes = [Cutout]()
        for site in sites {
            let c = site.center, id = site.key.id
            holes += [Cutout(c,4,key:id), Cutout(c+common,1.55,key:id), Cutout(c+column,1.55,key:id)]
            for offset in locators { holes.append(Cutout(c+offset,1.72,key:id)) }
            for post in stabilizers(site.key) {
                let d = site.key.height > 1 ? SIMD2(6.4,0.0) : SIMD2(0.0,6.4)
                holes += [Cutout(post+d,3.1),Cutout(post-d,3.1)]
            }
        }
        // Use the margin outside the switch field for case screws.
        holes += screws.map { Cutout($0, 2.8) }
        var shell = sheet(holes,z:-pcbThickness,top:0)
        for z in [0.045,-pcbThickness-0.045] {
            shell.ring(Shell.outline(.zero,width-1.65,height-1.65,0.35),z,.texture)
            for screw in screws { shell.ring(Shell.circle(screw,2.05),z,.control) }
        }
        for site in sites {
            shell.footprint(site)
            shell.targets[site.key.id] = Point3(site.center+common,0.06)
        }
        shell.matrix(sites)
        shell.controller(layout)
        shell.installInKeyboard()
        return shell
    }

}

private extension Shell {
    /// Through-hole solder rings are on both faces. One SMD diode connects
    /// each switch to its row. This is an illustrative route, not a PCB file.
    mutating func footprint(_ site: KeyboardAssembly.Site) {
        let c = site.center, a = c + KeyboardAssembly.common, id = site.key.id
        for z in [0.06,-KeyboardAssembly.pcbThickness-0.06] {
            for p in [a,site.pin] { ring(Self.circle(p,1.42),z,.control,id) }
        }
        let y = c.y-6.15
        let left = SIMD2(site.via.x,y), right = SIMD2(a.x,y)
        line([Point3(a,0.06),Point3(right,0.06)],.seam,id)
        line([Point3(left,0.06),Point3(site.via,0.06)],.selected,id)
        for p in [left,right] { block(p,1.05,1.57,0,0.19,.seam,key:id) }
        block((left+right)/2,2.9,1.31,0.19,1.02,.control,bevel:0.14,key:id)
        line([Point3(left.x+0.64,y-0.63,1.08),Point3(left.x+0.64,y+0.63,1.08)],.selected,id)
        for sign in [-1.0,1.0] {
            let corner = c + SIMD2(sign*6.95,6.95)
            line([corner-SIMD2(sign*3.2,0),corner,corner-SIMD2(0.0,3.1)].map { Point3($0,0.06) },.texture,id)
        }
    }

    mutating func via(_ c: SIMD2<Double>) {
        for z in [0.07,-KeyboardAssembly.pcbThickness-0.07] {
            ring(Self.circle(c,0.29,8),z,.seam)
        }
    }

    mutating func matrix(_ sites: [KeyboardAssembly.Site]) {
        let underside = -KeyboardAssembly.pcbThickness - 0.07
        func elbow(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> {
            let d = b-a, cut = min(abs(d.x), abs(d.y))
            return a + SIMD2(d.x < 0 ? -cut : cut,d.y < 0 ? -cut : cut)
        }
        // Top: six row buses run along the bank, with a diagonal step
        // into the two long switches in the rightmost numpad column.
        let rows = Dictionary(grouping:sites,by:\.row)
        for row in rows.keys.sorted() {
            let group = rows[row]!.sorted { $0.center.x < $1.center.x }
            var points = [group[0].via]
            for site in group.dropFirst() {
                let p = site.via
                if points.last!.y != p.y { points.append(elbow(points.last!,p)) }
                points.append(p)
            }
            line(points.map { Point3($0,0.065) },.selected)
            let pad = KeyboardAssembly.terminal(2,8-row)
            let tap = SIMD2(75.6 - Double(min(row,5-row))*0.88,group[0].via.y)
            via(tap)
            let end = SIMD2(tap.x,pad.y + (row < 3 ? -3.5 : 3.5))
            line([tap,end,elbow(end,pad),pad].map { Point3($0,underside) },.seam)
        }
        // Back: columns fan around the central locating post and stagger.
        let cols = Dictionary(grouping:sites,by:\.col)
        for (index,col) in cols.keys.sorted().enumerated() {
            let group = cols[col]!.sorted { $0.center.y < $1.center.y }
            for (i,site) in group.enumerated() {
                let p = site.lane
                line([Point3(site.pin,underside),Point3(p,underside)],.selected,site.key.id)
                guard i+1 < group.count else { continue }
                let dest = group[i+1].lane
                let corner = SIMD2(p.x, min(site.center.y+6.4,dest.y-abs(dest.x-p.x)))
                if dest.y > p.y {
                    line([p,corner,elbow(corner,dest),dest].map { Point3($0,underside) },.selected)
                }
            }
            // Route the return fan through the space below the function keys.
            let left = index < 12
            let lane = Double(left ? index : 21-index)
            let y = -45.8 + lane * 0.83
            let first = group[0].lane
            let tap = SIMD2(first.x,y)
            if first.y > y { line([Point3(first,underside),Point3(tap,underside)],.selected) }
            let pad = KeyboardAssembly.terminal(left ? 3 : 1, left ? index : index-12)
            let bend = SIMD2(left ? 79.0+lane*0.83 : 119.0-lane*0.83,y)
            via(tap)
            via(bend)
            line([Point3(tap,0.07),Point3(bend,0.07)],.detail)
            let last = SIMD2(bend.x,pad.y-abs(bend.x-pad.x))
            line([bend,last,pad].map { Point3($0,underside) },.detail)
        }
    }

    mutating func controller(_ layout: KeyboardLayout) {
        // Use the unoccupied navigation bank above the inverted T.
        let origin = SIMD2(5.5,0.75) * KeyboardLayout.unit
        let u = KeyboardAssembly.controlCenter
        block(u,10.8,10.8,0.2,1.65,.control,bevel:0.78)
        ring(Self.outline(u,9.85,9.85,0.75),1.71,.seam)
        ring(Self.circle(u + SIMD2(-3.5,-3.5),0.54),1.73,.selected)
        for side in 0..<4 {
            let outward = [SIMD2(1.0,0.0),SIMD2(0.0,1.0),SIMD2(-1.0,0.0),SIMD2(0.0,-1.0)][side]
            let along = SIMD2(-outward.y,outward.x)
            for i in 0..<12 {
                let offset = Double(i)-5.5
                let joint = u + along * (offset*0.75)
                line([Point3(joint+outward*5.35,0.78), Point3(joint+outward*5.8,0.15),
                      Point3(joint+outward*6.55,0.15)],.control)
                let terminal = KeyboardAssembly.terminal(side,i)
                line([Point3(joint+outward*6.55,0.07),Point3(terminal,0.07)],.detail)
                via(terminal)
            }
        }
        for i in 0..<6 {
            let p = origin + SIMD2(4.6,Double(i)*2.38-5.8)
            block(p,2.95,1.25,0,0.95,.seam,bevel:0.12)
            for x in [-1.0,1.0] { ring(Self.outline(p+SIMD2(x,0),0.59,1.1,0),1.0,.control) }
        }
        block(origin+SIMD2(13,0),7.5,4.5,0,1.65,.control,bevel:0.9)
        ring(Self.outline(origin+SIMD2(13,0),6.6,3.7,0.8),1.7,.detail)
        // USB receptacle at the rear edge, above the function row.
        let port = SIMD2(36.0,-KeyboardAssembly.height/2+2.8)
        block(port,10.4,7.1,0,3.35,.control,bevel:0.52)
        for i in 0..<12 {
            let c = port + SIMD2((Double(i)-5.5)*0.54,0)
            line([Point3(c.x,c.y+3.55,0.58),Point3(c.x,c.y+4.75,0.08)],.seam)
        }
        let back = -KeyboardAssembly.pcbThickness-0.07
        for i in 0..<2 {
            let p = port + SIMD2((Double(i)-0.5)*0.54,4.75)
            let joint = SIMD2(67.0+Double(i)*0.94,p.y)
            let pad = KeyboardAssembly.terminal(2,10+i)
            line([Point3(p,0.1),Point3(joint,0.1)],.control)
            via(joint)
            line([joint,SIMD2(joint.x,pad.y-6),SIMD2(joint.x+6,pad.y),pad].map { Point3($0,back) },.seam)
        }
        for (i,lamp) in layout.indicators.enumerated() {
            let c = lamp.center
            block(c,4.4,2.25,0,1.1,.control,bevel:0.34)
            ring(Self.outline(c,2.9,1.62,0.41),1.17,.selected)
            block(c+SIMD2(0,4.8),2.6,1.25,0,0.76,.seam)
            let lane = Double(i)*1.06
            let tap = SIMD2(128+lane,c.y+7.6+lane)
            line([Point3(c,0.07),Point3(c.x,c.y+5.4+lane,0.07),
                  Point3(c.x-2.2,tap.y,0.07),Point3(tap,0.07)],.detail)
            via(tap)
            let pad = KeyboardAssembly.terminal(0,3+i)
            line([tap,SIMD2(tap.x,pad.y-6),SIMD2(tap.x-6,pad.y),pad].map { Point3($0,back) },.seam)
        }
    }
}
