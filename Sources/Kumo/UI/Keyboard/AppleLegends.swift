import AppKit

extension KeyLegend {
    static func apple(_ key: KeyboardKey) -> CGPath {
        let path = CGMutablePath()
        let stroke = CGMutablePath()
        let w = key.mmWidth - 5
        func text(_ t: String, _ size: Double, _ x: Double = 0, _ y: Double = 0) {
            path.addPath(lettering(t, size, x: x, y: y, maxWidth: w))
        }
        func segment(_ x: Double, _ y: Double, _ xx: Double, _ yy: Double) {
            stroke.move(to: CGPoint(x: x, y: y))
            stroke.addLine(to: CGPoint(x: xx, y: yy))
        }
        func circle(_ x: Double, _ y: Double, _ radius: Double) {
            stroke.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        let keyID = key.id
        let adjust = key.height < 1 ? 0.69 : 1.0
        switch keyID {
        case "Space", "TouchID": break
        case "Lock":
            stroke.addRoundedRect(
                in: CGRect(x: -2.5, y: -0.5, width: 5, height: 3.8), cornerWidth: 0.65, cornerHeight: 0.65)
            stroke.addArc(center: CGPoint(x: 0, y: -1.2), radius: 1.65, startAngle: 0, endAngle: -.pi, clockwise: true)
            for x in [-1.65, 1.65] { segment(x, -1.2, x, -0.5) }
        case "Fn":
            text("fn", 3.45, 3.6, -4.1)
            circle(-2.7, 2.5, 3.25)
            segment(-5.95, 2.5, 0.55, 2.5)
            stroke.addEllipse(in: CGRect(x: -4.05, y: -0.75, width: 2.7, height: 6.5))
        case "MetaLeft", "MetaRight", "AltLeft", "AltRight", "ControlLeft", "ControlRight":
            let symbol = keyID.hasPrefix("Meta") ? "⌘" : keyID.hasPrefix("Alt") ? "⌥" : "⌃"
            text(symbol, 6.5, (keyID.hasSuffix("Left") ? 1 : -1) * (w / 2 - 3.6), -2.7)
            text(key.legend, 3.4, 0, 4.3)
        case "Left", "Right", "Down", "Up":
            text(["Left": "◀", "Right": "▶", "Down": "▼", "Up": "▲"][keyID]!, 4.35)
        case "Esc": text("esc", 3.95, -w / 2 + 5, 3 * adjust)
        case "Backspace", "Enter", "ShiftRight":
            text(key.legend, 4, w / 2 - 6, 4.2)
        case "CapsLock", "ShiftLeft", "Tab":
            text(key.legend, 4, -w / 2 + (keyID == "CapsLock" ? 8.8 : 5.3), 4.2)
        case "PadEnter": text("enter", 4, 0, 13)
        case "Delete":
            text("⌦", 6.3, 0, -2.5)
            text("delete", 3.8, 0, 3.7)
        default:
            if key.cluster == .function, let n = Int(key.legend.dropFirst()), n <= 12 {
                let start = CGMutablePath()
                func line(_ pts: [CGPoint]) { start.addLines(between: pts) }
                func ring(_ r: CGFloat) { start.addEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)) }
                switch n {
                case 1, 2:
                    let r: Double = n == 1 ? 1.45 : 2.0
                    ring(r)
                    for i in 0..<8 {
                        let a = Double(i) * Double.pi / 4
                        line([
                            CGPoint(x: cos(a) * (r + 0.45), y: sin(a) * (r + 0.45)),
                            CGPoint(x: cos(a) * (r + 1.55), y: sin(a) * (r + 1.55)),
                        ])
                    }
                case 3:
                    for box in [
                        CGRect(x: -3.8, y: -2.8, width: 3.1, height: 2),
                        CGRect(x: 0.5, y: -2.7, width: 3.5, height: 4.3),
                        CGRect(x: -3.8, y: 0.5, width: 3.4, height: 2.3),
                    ] { start.addRect(box) }
                case 4:
                    ring(2.6)
                    line([CGPoint(x: 1.9, y: 1.9), CGPoint(x: 4, y: 4)])
                case 5:
                    start.addRoundedRect(
                        in: CGRect(x: -1.25, y: -3.6, width: 2.5, height: 4.9), cornerWidth: 1.24, cornerHeight: 1.24)
                    start.addArc(center: .zero, radius: 2.6, startAngle: 0, endAngle: .pi, clockwise: false)
                    line([CGPoint(x: 0, y: 2.6), CGPoint(x: 0, y: 3.9)])
                case 6:
                    start.addArc(center: .zero, radius: 3.3, startAngle: 0.1, endAngle: 4.51, clockwise: false)
                    start.addQuadCurve(to: CGPoint(x: 3.28, y: 0.33), control: CGPoint(x: -1.6, y: 1.2))
                case 7, 9:
                    let dir: CGFloat = n == 7 ? -1 : 1
                    for x in [-3.6, 0.3] {
                        line([
                            CGPoint(x: x * dir, y: -2.6), CGPoint(x: (x + 3.35) * dir, y: 0),
                            CGPoint(x: x * dir, y: 2.6),
                        ])
                        start.closeSubpath()
                    }
                case 8:
                    line([CGPoint(x: -3.25, y: -2.8), CGPoint(x: 0.65, y: 0), CGPoint(x: -3.25, y: 2.8)])
                    start.closeSubpath()
                    for x in [2.0, 3.7] { line([CGPoint(x: x, y: -2.6), CGPoint(x: x, y: 2.6)]) }
                default:
                    line([
                        CGPoint(x: -3.6, y: -1.3), CGPoint(x: -2.1, y: -1.3), CGPoint(x: 0, y: -3.2),
                        CGPoint(x: 0, y: 3.2), CGPoint(x: -2.1, y: 1.3), CGPoint(x: -3.6, y: 1.3),
                    ])
                    start.closeSubpath()
                    if n > 10 {
                        for i in 0..<(n - 10) {
                            let r = 2.2 + Double(i) * 1.65
                            start.move(to: CGPoint(x: r * cos(0.8), y: -r * sin(0.8)))
                            start.addArc(center: .zero, radius: r, startAngle: -0.8, endAngle: 0.8, clockwise: false)
                        }
                    }
                }
                stroke.addPath(
                    start,
                    transform: CGAffineTransform(translationX: 0, y: -2.4 * adjust).scaledBy(x: adjust, y: adjust))
                text(key.legend, 3.2, 0, 4.7 * adjust)
            } else if key.cluster == .typing && key.legend.count == 2 {
                text(String(key.legend.suffix(1)), 4.6, 0, -3.35)
                text(String(key.legend.prefix(1)), 4.8, 0, 3.3)
            } else {
                text(key.legend, key.legend.count == 1 ? 6.3 : 4.1)
            }
        }
        if !stroke.isEmpty {
            path.addPath(stroke.copy(strokingWithWidth: 0.62, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
        return path
    }
}
