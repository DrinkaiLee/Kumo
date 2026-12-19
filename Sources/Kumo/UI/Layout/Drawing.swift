import AppKit

extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
    static let signal = NSColor(rgb: 0x61E2D0)
}

struct Tag {
    let key: String
    var point: CGPoint
    var center: CGPoint
    let rect: CGRect
    let side: Bool
}
struct WireDrawing {
    let frame: Frame
    var keys: Set<String>
    let labels: Bool
    var accent = NSColor.signal
    var dark = NSColor(rgb: 0x101419)
    private func label(_ text: String, at p: CGPoint, font: NSFont, color: NSColor) {
        let att: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: att)
        (text as NSString).draw(
            at: CGPoint(x: (p.x - size.width / 2).rounded(), y: (p.y - size.height / 2).rounded()), withAttributes: att)
    }
    private func path(_ pts: [CGPoint], color: NSColor, width: Double = 1) {
        guard let p = pts.first else { return }
        let path = NSBezierPath()
        path.move(to: p)
        for p in pts.dropFirst() { path.line(to: p) }
        path.lineWidth = width
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
    func drawShell(scale: Double = 1.0) {
        let styles: [(Int, Double, Double)] = [
            (0x829AAA, 0.69, 0.52), (0x879CAA, 0.68, 0.57), (0xA4BAC8, 0.94, 1.0),
            (0xE6F1F6, 1.30, 1), (0x90B0C3, 0.95, 0.96), (0xECF6FB, 1.24, 1), (0x61E2D0, 2.05, 1),
        ]
        let bins = Ink.allCases.map { _ in CGMutablePath() }
        let hidden = CGMutablePath()
        for l in frame.hidden {
            hidden.move(to: l.a)
            hidden.addLine(to: l.b)
        }
        for l in frame.visible {
            let active = l.key.map(keys.contains) ?? false
            let bin = bins[active ? Ink.selected.rawValue : l.ink.rawValue]
            bin.move(to: l.a)
            bin.addLine(to: l.b)
        }
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.setLineCap(.round)
        c.setLineJoin(.round)
        if !frame.hidden.isEmpty {
            c.setStrokeColor(NSColor(rgb: 0x90B3C9, alpha: 0.23).cgColor)
            c.setLineWidth(0.68 * scale)
            c.addPath(hidden)
            c.strokePath()
        }
        for outline in frame.outlines() { path(outline, color: NSColor(rgb: 0xD4E6EE), width: 1.20 * scale) }
        for (i, bin) in bins.enumerated() where !bin.isEmpty {
            let (rgb, w, alpha) = styles[i]
            c.setStrokeColor(NSColor(rgb: rgb, alpha: alpha).cgColor)
            c.setLineWidth(w * scale)
            c.addPath(bin)
            c.strokePath()
        }
    }

    func tags() -> [Tag] {
        let proj = frame.projection
        let w = proj.size.width
        let h = proj.size.height
        let side = abs(proj.horizontal.y) < 0.57
        var groups = [[String]](repeating: [], count: 2)
        var out: [Tag] = []
        let split =
            proj.horizontal.y > 0.57 && proj.horizontal.x > 0.24 && proj.toward.z > 0.18
            && (proj.targets["G8"]?.x ?? 0) > 75 && (proj.targets["G7"]?.x ?? 0) > 90
        for key in proj.targets.keys.sorted() {
            guard let p = proj.targets[key], labels || keys.contains(key), frame.front(p) else { continue }
            if (key == "mode" || key == "power") && !keys.contains(key) { continue }
            if split && (key == "G7" || key == "G8") {
                let midpoint = 0.5 * ((proj.targets["G7"]?.y ?? 0) + (proj.targets["G8"]?.y ?? 0))
                let c = CGPoint(x: 42, y: clamp(midpoint + (key == "G7" ? 33.0 : -48.0), 46, h - 96))
                out.append(
                    Tag(
                        key: key, point: CGPoint(x: p.x, y: p.y), center: c,
                        rect: CGRect(x: c.x - 19, y: c.y - 11.5, width: 38, height: 23), side: true))
                continue
            }
            let positive: Bool
            if side {
                positive = p.x > proj.center.x
            } else if ["G4", "G5", "G6", "G7", "G8"].contains(key) && !(key == "G6" && proj.targets["G7"] == nil) {
                positive = proj.horizontal.y * proj.toward.z >= 0
            } else {
                positive = proj.horizontal.y * proj.toward.z < 0
            }
            groups[positive ? 1 : 0].append(key)
        }
        for i in 0...1 {
            let group = groups[i]
            let length = side ? h : w
            let pad = side ? 26.0 : 46.0
            func coord(_ id: String) -> Double {
                let p = proj.targets[id]!
                return side ? p.y : p.x
            }
            let ordered = group.sorted { coord($0) < coord($1) }
            let gap = min(side ? 52.0 : clamp(w * 0.127, 73, 116), (length - pad * 2) / Double(max(1, group.count - 1)))
            var previous = pad - gap
            for (index, id) in ordered.enumerated() {
                let p = proj.targets[id]!
                let dist = side ? w : h
                let edge = i == 0 ? (side ? 55.0 : 23.0) : dist - (side ? 55 : 23)
                let ideal = coord(id) + (coord(id) - length / 2) * 0.23
                let span = clamp(ideal, previous + gap, length - pad - gap * Double(ordered.count - index - 1))
                previous = span
                let c = side ? CGPoint(x: edge, y: span) : CGPoint(x: span, y: edge)
                let width: CGFloat = (frame.shell.badges[id] ?? id).count > 2 ? 53 : 38
                out.append(
                    Tag(
                        key: id, point: CGPoint(x: p.x, y: p.y), center: c,
                        rect: CGRect(x: c.x - width / 2, y: c.y - 11.5, width: width, height: 23), side: side))
            }
        }
        return out
    }
    func annotate(_ tags: [Tag]) {
        for t in tags {
            let active = keys.contains(t.key)
            let col = active ? accent : NSColor(rgb: 0x789DAA)
            let s = t.point
            let p = t.center
            let d: Double = t.side ? (p.x - s.x) : (p.y - s.y)
            let f = d < 0 ? -1.0 : 1.0
            let joint = t.side ? CGPoint(x: p.x - 28 * f, y: p.y) : CGPoint(x: p.x, y: p.y - 23 * f)
            path([s, joint, p], color: col.withAlphaComponent(active ? 1 : 0.77), width: active ? 1.4 : 0.9)
            let rr = NSBezierPath(roundedRect: t.rect, xRadius: 5, yRadius: 5)
            (active ? accent : NSColor(rgb: 0x16252B)).setFill()
            rr.fill()
            (active ? accent : NSColor(rgb: 0x38565F)).setStroke()
            rr.lineWidth = 0.9
            rr.stroke()
            let title = frame.shell.badges[t.key] ?? t.key
            label(
                title, at: p, font: .monospacedSystemFont(ofSize: 12, weight: .semibold), color: active ? dark : accent)
            let ring = NSBezierPath(ovalIn: CGRect(x: s.x - 4.5, y: s.y - 4.5, width: 9, height: 9))
            dark.setFill()
            ring.fill()
            accent.setStroke()
            ring.lineWidth = 1
            ring.stroke()
            accent.setFill()
            NSBezierPath(ovalIn: CGRect(x: s.x - 2.1, y: s.y - 2.1, width: 4.2, height: 4.2)).fill()
        }
    }
    func compass() {
        let p = frame.projection
        let center = CGPoint(x: 48, y: p.size.height - 47)
        let colors = [0xF38378, 0x79D5A1, 0x79AFFF]
        for i in [0, 1, 2].sorted(by: { p.toward[$0] < p.toward[$1] }) {
            let sign: Double = i == 1 ? -1 : 1
            let x = sign * p.horizontal[i]
            let y = sign * p.vertical[i]
            guard abs(x) + abs(y) > 0.15 else { continue }
            let color = NSColor(rgb: colors[i])
            path([center, CGPoint(x: center.x + x * 21, y: center.y + y * 21)], color: color, width: 1.4)
            label(
                ["X", "Y", "Z"][i], at: .init(x: center.x + 30 * x, y: center.y + 30 * y),
                font: .monospacedSystemFont(ofSize: 10, weight: .medium), color: color)
        }
        NSColor(rgb: 0xDBE7F1).setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)).fill()
    }
}
