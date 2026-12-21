import AppKit

extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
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
    var isDark = false
    var increasedContrast = false

    private var accent: NSColor { NSColor(rgb: isDark ? 0x6BCCFF : 0x0061C8) }
    private var onAccent: NSColor { NSColor(rgb: isDark ? 0x081C2C : 0xFFFFFF) }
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
    // The base plate contains no dynamic labels, feedback or selection.
    // The supplied graphics context can also be a background bitmap.
    func drawShell(in c: CGContext, scale: Double = 1.0) {
        let styles: [(Int, Double, Double)] =
            isDark
            ? [
                (0x9DBBD5, 0.68, 0.49), (0x9EBDD8, 0.70, 0.57), (0xBED3E8, 0.95, 1),
                (0xECF6FF, 1.37, 1), (0x99BBD5, 1.0, 0.95), (0xFFFFFF, 1.32, 1), (0x6BCCFF, 2.25, 1),
            ]
            : [
                (0x62819F, 0.73, 0.55), (0x506D8B, 0.72, 0.60), (0x375273, 1.0, 0.95),
                (0x152D4A, 1.42, 1), (0x3E6489, 1.0, 0.95), (0x0C233F, 1.38, 1), (0x0061C8, 2.35, 1),
            ]
        let weight = increasedContrast ? 1.3 * scale : scale
        let bins = Ink.allCases.map { _ in CGMutablePath() }
        let hidden = CGMutablePath()
        for l in frame.hidden {
            hidden.move(to: l.a)
            hidden.addLine(to: l.b)
        }
        for l in frame.visible {
            let bin = bins[l.ink.rawValue]
            bin.move(to: l.a)
            bin.addLine(to: l.b)
        }
        c.saveGState()
        defer { c.restoreGState() }
        c.setLineCap(.round)
        c.setLineJoin(.round)
        if !frame.hidden.isEmpty {
            c.setStrokeColor(NSColor(rgb: isDark ? 0x9AB9D5 : 0x416383, alpha: isDark ? 0.21 : 0.18).cgColor)
            c.setLineWidth(0.68 * scale)
            c.addPath(hidden)
            c.strokePath()
        }
        c.setStrokeColor(NSColor(rgb: isDark ? 0xD4EBFF : 0x142C48).cgColor)
        c.setLineWidth(1.32 * weight)
        for outline in frame.outlines() where !outline.isEmpty {
            c.addLines(between: outline)
            c.strokePath()
        }
        for (i, bin) in bins.enumerated() where !bin.isEmpty {
            let (rgb, w, alpha) = styles[i]
            c.setStrokeColor(NSColor(rgb: rgb, alpha: alpha).cgColor)
            c.setLineWidth(w * weight)
            c.addPath(bin)
            c.strokePath()
        }
    }

    func highlight(in c: CGContext) {
        guard !keys.isEmpty else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.setLineCap(.round)
        c.setStrokeColor(accent.cgColor)
        c.setLineWidth((isDark ? 2.25 : 2.35) * (increasedContrast ? 1.3 : 1))
        for line in frame.visible where line.key.map(keys.contains) == true {
            c.move(to: line.a)
            c.addLine(to: line.b)
        }
        c.strokePath()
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
            let col = active || increasedContrast ? accent : NSColor(rgb: isDark ? 0x93BCD9 : 0x4E799F)
            let s = t.point
            let p = t.center
            let d: Double = t.side ? (p.x - s.x) : (p.y - s.y)
            let f = d < 0 ? -1.0 : 1.0
            let joint = t.side ? CGPoint(x: p.x - 28 * f, y: p.y) : CGPoint(x: p.x, y: p.y - 23 * f)
            path([s, joint, p], color: col.withAlphaComponent(active ? 1 : 0.77), width: active ? 1.4 : 0.9)
            let rr = NSBezierPath(roundedRect: t.rect, xRadius: 11.5, yRadius: 11.5)
            (active ? accent : NSColor(rgb: isDark ? 0x243C55 : 0xFFFFFF)).setFill()
            rr.fill()
            accent.withAlphaComponent(active || increasedContrast ? 1 : 0.38).setStroke()
            rr.lineWidth = active ? 1.25 : 0.8
            rr.stroke()
            let title = frame.shell.badges[t.key] ?? t.key
            label(
                title, at: p, font: .systemFont(ofSize: 12, weight: .semibold), color: active ? onAccent : accent)
            let ring = NSBezierPath(ovalIn: CGRect(x: s.x - 4.5, y: s.y - 4.5, width: 9, height: 9))
            onAccent.setFill()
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
        let colors = isDark ? [0xF98E85, 0x79D5A1, 0x79AFFF] : [0xCA3E39, 0x008555, 0x0063C6]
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
        NSColor(rgb: isDark ? 0xDBE7F1 : 0x273B53).setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)).fill()
    }
}
