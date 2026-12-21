import AppKit
import CoreText

/// Build legends on the plane of each keycap. Text is converted to outlines so
/// the SVG has the same spacing as the app, even on a machine without SF fonts.
enum KeyLegend {
    static func path(for key: KeyboardKey) -> CGPath {
        if key.lowProfile != nil { return apple(key) }
        let glyphs = CGMutablePath()
        func text(_ word: String, _ size: CGFloat, x: CGFloat = 0, y: CGFloat = 0,
                  maxWidth: CGFloat = 11, weight: NSFont.Weight = .medium) {
            glyphs.addPath(lettering(word, size, x: x, y: y, maxWidth: maxWidth, weight: weight))
        }

        let icon = CGMutablePath()
        func line(_ points: [(Double, Double)]) {
            icon.addLines(between: points.map { CGPoint(x: $0, y: $1) })
        }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat) {
            icon.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r)
        }
        switch key.id {
        case "Space": break
        case "Left", "Right", "Up", "Down":
            let angle = ["Left": 1.0, "Right": 0.0, "Up": -0.5, "Down": 0.5][key.id]! * .pi
            let rotation = CGAffineTransform(rotationAngle: angle)
            line([(-3.6, 0), (3.6, 0)])
            line([(0.55, -2.95), (3.6, 0), (0.55, 2.95)])
            glyphs.addPath(icon.copy(strokingWithWidth: 0.78, lineCap: .round, lineJoin: .round, miterLimit: 1),
                           transform: rotation)
            return glyphs
        case "Menu":
            rect(-3.5, -3.4, 7, 6.8, r: 1.0)
            for y in [-1.65, 0, 1.65] { line([(-1.8, y), (1.8, y)]) }
        case "MediaTrackPrevious", "MediaTrackNext":
            let direction = key.id == "MediaTrackPrevious" ? -1.0 : 1.0
            line([(-3.65 * direction, -3.4), (2.1 * direction, 0), (-3.65 * direction, 3.4)])
            icon.closeSubpath()
            line([(3.65 * direction, -3.4), (3.65 * direction, 3.4)])
        case "MediaPlayPause":
            line([(-4.6, -3.4), (0.65, 0), (-4.6, 3.4)])
            icon.closeSubpath()
            line([(2.3, -3.2), (2.3, 3.2)])
            line([(4.55, -3.2), (4.55, 3.2)])
        case "Mute":
            line([(-4.65, -1.5), (-3.0, -1.5), (-0.45, -3.6), (-0.45, 3.6), (-3.0, 1.5),
                  (-4.65, 1.5), (-4.65, -1.5)])
            line([(1.45, -1.5), (4.45, 1.5)])
            line([(1.45, 1.5), (4.45, -1.5)])
        case "PadMultiply": text("×", 7.8)
        case "PadDivide": text("÷", 7.8)
        case "PadDecimal": text(".", 7, y: 1.8)
        case "PadAdd", "PadSubtract": text(key.legend, 8)
        default:
            if key.cluster == .typing && key.legend.count == 2 {
                text(String(key.legend.prefix(1)), 5.45, x: -2.3, y: 1.55, weight: .semibold)
                text(String(key.legend.suffix(1)), 4.5, x: 2.35, y: -1.75)
            } else if key.legend.count == 1 {
                text(key.legend, 6.35, weight: .semibold)
            } else if key.cluster == .function {
                text(key.legend, 4.7, weight: .semibold)
            } else {
                text(key.legend, 4.25, maxWidth: key.width * KeyboardLayout.unit - 8.7)
            }
        }
        if !icon.isEmpty {
            glyphs.addPath(icon.copy(strokingWithWidth: 0.64, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
        return glyphs
    }

    static func lettering(_ word: String, _ size: CGFloat, x: CGFloat = 0, y: CGFloat = 0,
                          maxWidth: CGFloat = 11, weight: NSFont.Weight = .medium) -> CGPath {
        let font = NSFont.systemFont(ofSize: 100, weight: weight)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: [.font: font]))
        let outline = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let face = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for index in 0..<CTRunGetGlyphCount(run) {
                let range = CFRange(location: index, length: 1)
                var g = CGGlyph()
                var position = CGPoint.zero
                CTRunGetGlyphs(run, range, &g)
                CTRunGetPositions(run, range, &position)
                if let path = CTFontCreatePathForGlyph(face, g, nil) {
                    outline.addPath(path, transform: CGAffineTransform(translationX: position.x, y: position.y))
                }
            }
        }
        let box = outline.boundingBoxOfPath
        guard box.width > 0, box.height > 0 else { return outline }
        let s = min(size / 100, maxWidth / box.width)
        var transform = CGAffineTransform(
            a: s, b: 0, c: 0, d: -s, tx: x - box.midX * s, ty: y + box.midY * s)
        return outline.copy(using: &transform)!
    }
}
