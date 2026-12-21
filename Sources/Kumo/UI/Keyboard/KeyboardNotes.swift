import AppKit

extension KeyboardViewport {
    /// Anchor leaders in model space and keep their type in screen points.
    func drawNotes(in c: CGContext, projection: Projection, camera: Orbit, dark: Bool, kind: SwitchKind) {
        let tx = KeyboardArtwork.transform(from: projection.size, in: bounds.size, camera: camera)
        let ink = dark ? KeyboardArtwork.night : KeyboardArtwork.day
        let accent = KeyboardArtwork.color(kind.accent(dark: dark))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor(cgColor: KeyboardArtwork.color(ink[Ink.control.rawValue]))!,
        ]
        let notes: [(String, Point3, Bool)] = [
            ("上盖", Point3(4.4, -6.3, 34.3), false),
            ("十字轴芯", Point3(-1.85, 0, 23.8), true),
            ("复位弹簧", Point3(-2.5, 0.95, 11.9), true),
            ("金属簧片", Point3(2.4, -5.0, 10.6), false),
            ("底座", Point3(-7.65, 4.8, 5.5), true),
            ("导电引脚", Point3(2.54, -5.08, -2.65), false),
        ]
        let reach = min(bounds.width * 0.218, bounds.height * 0.425)
        for (name, point, right) in notes {
            let p = projection.project(point)
            let anchor = CGPoint(x: p.x, y: p.y).applying(tx)
            let sign: CGFloat = right ? 1 : -1
            let y = anchor.y + (point.z > 7 ? -1 : 1) * 11
            let label = name as NSString
            let size = label.size(withAttributes: attributes)
            let x = bounds.midX + camera.pan.x + sign * reach * max(0.9, camera.zoom)
            let rect = CGRect(
                x: x + (right ? 10 : -size.width - 10), y: y - size.height / 2,
                width: size.width, height: size.height)
            guard bounds.contains(rect), bounds.contains(anchor), (x - anchor.x) * sign > 20 else { continue }
            c.setStrokeColor(accent.copy(alpha: 0.58)!)
            c.setLineWidth(0.85)
            c.move(to: anchor)
            c.addLine(to: CGPoint(x: anchor.x + sign * 18, y: y))
            c.addLine(to: CGPoint(x: x, y: y))
            c.strokePath()
            c.setFillColor(accent)
            c.fillEllipse(in: CGRect(x: anchor.x - 2.4, y: anchor.y - 2.4, width: 4.8, height: 4.8))
            label.draw(at: rect.origin, withAttributes: attributes)
        }
        // At the minimum window width the label column and cam profile cannot
        // sit side by side. Use the empty lower corner below the last label.
        let end = bounds.midX + camera.pan.x + reach * max(0.9, camera.zoom)
        let compact = bounds.width * 0.875 <= end + 131
        guard
            !compact
                || (camera.zoom <= 1.05 && abs(camera.pan.x) < 12 && abs(camera.pan.y) < 12
                    && bounds.width >= 630 && bounds.height >= 360)
        else { return }
        let center = CGPoint(
            x: compact ? bounds.width - 84 : bounds.width * 0.875,
            y: compact ? bounds.height - 83 : bounds.height * 0.5)
        let outline = kind.profile
        let side = CGRect(x: center.x - 55, y: center.y - 65, width: 110, height: 110)
        c.setStrokeColor(accent.copy(alpha: 0.35)!)
        c.setLineWidth(0.9)
        c.strokeEllipse(in: side)
        func xy(_ sample: SIMD2<Double>) -> CGPoint {
            CGPoint(x: side.midX + (sample.y - 3.4) * 25, y: side.midY - (sample.x - 7.62) * 25)
        }
        let profile = outline.map(xy)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: side.midX - 29, y: profile[0].y))
        for point in profile { path.addLine(to: point) }
        path.addLine(to: CGPoint(x: side.midX - 29, y: profile.last!.y))
        path.closeSubpath()
        c.addPath(path)
        c.setFillColor(accent.copy(alpha: 0.09)!)
        c.drawPath(using: .fillStroke)
        c.setLineJoin(.round)
        c.setLineWidth(2.0)
        c.setStrokeColor(accent)
        c.addLines(between: profile)
        c.strokePath()
        let name = ("触脚侧面 · " + kind.feature) as NSString
        name.draw(
            at: CGPoint(x: center.x - name.size(withAttributes: attributes).width / 2, y: side.maxY + 11),
            withAttributes: attributes)
    }

    func drawStackNotes(in c: CGContext, projection: Projection, camera: Orbit, dark: Bool) {
        let tx = KeyboardArtwork.transform(from: projection.size, in: bounds.size, camera: camera)
        let palette = dark ? KeyboardArtwork.night : KeyboardArtwork.day
        let ink = KeyboardArtwork.color(palette[Ink.control.rawValue])
        let accent = KeyboardArtwork.color(palette[Ink.selected.rawValue])
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor(cgColor: ink)!,
        ]
        for part in KeyboardStack.Part.allCases {
            let right = part.rawValue % 2 == 1
            let s = right ? 1.0 : -1.0
            let y = 51.0
            let z = KeyboardLayout.deck(at: y)
            let anchor: Point3
            switch part {
            case .caps: anchor = Point3(-211, y, z + 7)
            case .bezel: anchor = Point3(223, y, z + 0.6)
            case .switches: anchor = Point3(-208, y, z + 4.6)
            case .plate: anchor = Point3(219, y, z - 0.5)
            case .pcb: anchor = Point3(-219, y, z - 5.8)
            case .tray: anchor = Point3(223, y, z - 2.2)
            case .bottom: anchor = Point3(-222, y, 1.2)
            }
            let p = projection.project(anchor + Point3(0, 0, part.distance))
            let a = CGPoint(x: p.x, y: p.y).applying(tx)
            let x =
                bounds.midX + camera.pan.x + s * min(bounds.width * 0.424, abs(a.x - bounds.midX - camera.pan.x) + 72)
            let label = part.title as NSString
            let size = label.size(withAttributes: attributes)
            let rect = CGRect(
                x: x + (right ? 9 : -size.width - 9), y: a.y - size.height / 2, width: size.width, height: size.height)
            guard bounds.contains(rect), bounds.contains(a), (x - a.x) * s > 20 else { continue }
            c.setStrokeColor(accent.copy(alpha: 0.60)!)
            c.setLineWidth(0.88)
            c.move(to: a)
            c.addLine(to: CGPoint(x: x, y: a.y))
            c.strokePath()
            c.setFillColor(accent)
            c.fillEllipse(in: CGRect(x: a.x - 2.3, y: a.y - 2.3, width: 4.6, height: 4.6))
            label.draw(at: rect.origin, withAttributes: attributes)
        }
    }
}
