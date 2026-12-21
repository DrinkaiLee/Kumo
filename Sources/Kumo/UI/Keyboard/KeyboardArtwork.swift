import AppKit
import simd

extension KeyboardKey {
    var capSurface: CGPath {
        let w = mmWidth, h = mmHeight
        let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
        let gap: CGFloat = lowProfile == nil ? 2.8 : 1.4
        return CGPath(roundedRect: rect.insetBy(dx: gap, dy: gap), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
    }

    var bindingMark: CGPath {
        let rect = CGRect(x: -2.5, y: -mmHeight / 2 + (lowProfile == nil ? 3.7 : 1.8), width: 5, height: 1.3)
        return CGPath(roundedRect: rect, cornerWidth: 0.65, cornerHeight: 0.65, transform: nil)
    }
}

struct KeyboardArtwork {
    let size: CGSize
    let layout: KeyboardLayout
    let drawing: [Part]
    private let actuators = CGMutablePath()
    private let press: KeyDepression?
    let lights: [Light]
    struct Light {
        let key: String
        let lens: CGPath
        let caption: CGPath?
        var on: Bool { key == "NumLock" }
    }
    struct Part {
        let key: KeyboardKey?
        let strokes: [CGMutablePath]
        let legend: CGPath?
        let surface: CGPath?
        var mark: CGPath? = nil
    }

    // Indexed by Kumo's Ink. Outer profile, key shoulders and wells use
    // separate weights so the lines remain legible at smaller sizes.
    static let weights: [CGFloat] = [0.69, 0.75, 1.07, 1.48, 0.89, 1.26, 1.35]
    static let day = ["#839ab3", "#7891aa", "#385572", "#122f50", "#6281a1", "#183858", "#075da7"]
    static let night = ["#5e7c98", "#688aa8", "#a4c2dc", "#e6f5ff", "#8cabc7", "#d4e9fc", "#72c8ff"]
    var weight: [CGFloat] { Self.weights }
    var light: [String] { Self.day }
    var dark: [String] { Self.night }

    init(shell: Shell, layout: KeyboardLayout, top: Bool) {
        self.init(shell: shell, layout: layout, camera: .keyboard(top ? .top : .iso))
        precondition(drawing.compactMap(\.surface).count == layout.rawValue && lights.count == 3)
    }

    init(shell: Shell, layout: KeyboardLayout, camera: Orbit, exact: Bool = true, keycaps: Bool = true,
         lampLift: Double = 0, switchVertices: Range<Int>? = nil, projection: Projection? = nil,
         press: KeyDepression? = nil, apple: AppleKeyboard? = nil) {
        self.press = press
        self.layout = layout
        let orbit = camera.centered
        size = projection?.size ?? orbit.keyboardSize
        let frame = Frame(shell, size: size, view: orbit, labels: false, mesh: true, showHidden: false,
                          eyeDistance: orbit.keyboardEye, traceStrokes: !exact, using: projection)
        let p = frame.projection
        let keys = keycaps ? (apple?.keys ?? layout.keys) : []
        let index = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1.id, $0) })
        let paths = (0...keys.count).map { _ in Ink.allCases.map { _ in CGMutablePath() } }
        for edge in exact ? VisibleEdges.trace(frame) : frame.visible {
            let group = edge.key.flatMap { index[$0] } ?? keys.count
            let actuator = edge.ink == .selected && (!keycaps || switchVertices?.contains(edge.sourceVertex) == true)
            let path = actuator ? actuators : paths[group][edge.ink.rawValue]
            path.move(to: edge.a)
            path.addLine(to: edge.b)
        }
        var layers = [Part(key: nil, strokes: paths[keys.count], legend: nil, surface: nil)]
        for (i, key) in keys.enumerated() {
            let anchor = frame.projection.targets[key.id]!
            guard orbit.elevation > 6, frame.front(anchor),
                  frame.key(at: CGPoint(x: anchor.x, y: anchor.y)) == key.id else {
                layers.append(Part(key: key, strokes: paths[i], legend: nil, surface: nil))
                continue
            }
            let shift = press.flatMap { $0.id == key.id ? $0.offset : nil } ?? .zero
            let plane = KeyPlane(origin: shell.targets[key.id]! + shift, slope: key.pitch, projection: p)
            layers.append(Part(key: key, strokes: paths[i],
                               legend: plane.map(KeyLegend.path(for: key)), surface: plane.map(key.capSurface),
                               mark: plane.map(key.bindingMark)))
        }
        drawing = layers
        if !keycaps || apple != nil { lights = []; return }
        lights = layout.indicators.compactMap { indicator in
            let center = indicator.center
            let origin = Point3(center.x, center.y, KeyboardLayout.deck(at: center.y) + 0.06 + lampLift)
            let pos = p.project(origin)
            guard orbit.elevation > 6, frame.front(pos),
                  frame.key(at: CGPoint(x: pos.x, y: pos.y)) == nil else { return nil }
            let plane = KeyPlane(origin: origin, slope: KeyboardLayout.slope, projection: p)
            let w = indicator.width - 0.9, h = indicator.height - 0.9
            let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
            let lens = CGPath(roundedRect: rect, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)
            let caption = indicator.label.isEmpty ? nil : KeyLegend.lettering(
                indicator.label, 3.72, y: 6.65, maxWidth: 21.5, weight: .medium)
            return Light(key: indicator.key, lens: plane.map(lens), caption: caption.map(plane.map))
        }
    }

    func key(at point: CGPoint) -> KeyboardKey? {
        drawing.first { $0.surface?.contains(point) == true }?.key
    }

    static func color(_ code: String) -> CGColor {
        let h = Int(code.dropFirst(), radix: 16)!
        return CGColor(srgbRed: CGFloat(h >> 16) / 255, green: CGFloat(h >> 8 & 255) / 255,
                       blue: CGFloat(h & 255) / 255, alpha: 1)
    }

    static func bindingColor(dark: Bool) -> CGColor { color(dark ? "#60F0C5" : "#007B66") }

    func draw(in c: CGContext, darkMode: Bool, labels: Bool, lit: Set<String>? = nil, accent: String? = nil,
              customized: Set<String> = []) {
        let inks = (darkMode ? dark : light).map(Self.color)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        for item in drawing {
            if let press, let accent, item.key?.id == press.id, let cap = item.surface {
                c.setFillColor(Self.color(accent))
                c.setAlpha(0.32 * press.amount)
                c.addPath(cap)
                c.fillPath()
                c.setAlpha(1)
            }
            if let key = item.key, customized.contains(key.id), let cap = item.surface, let mark = item.mark {
                c.setFillColor(Self.bindingColor(dark: darkMode))
                c.setAlpha(0.28)
                c.addPath(cap)
                c.fillPath()
                c.setAlpha(1)
                c.addPath(mark)
                c.fillPath()
            }
            for (index, path) in item.strokes.enumerated() where !path.isEmpty {
                c.setStrokeColor(inks[index])
                c.setLineWidth(weight[index])
                c.addPath(path)
                c.strokePath()
            }
            if labels, let legend = item.legend {
                c.setFillColor(inks[item.key?.cluster == .media ? Ink.selected.rawValue : Ink.control.rawValue])
                c.addPath(legend)
                c.fillPath()
            }
        }
        if !actuators.isEmpty {
            c.setStrokeColor(accent.map(Self.color) ?? inks[Ink.selected.rawValue])
            c.setLineWidth(weight[Ink.selected.rawValue])
            c.addPath(actuators)
            c.strokePath()
        }
        for lamp in lights {
            let on = lit?.contains(lamp.key) ?? lamp.on
            c.setFillColor(inks[on ? Ink.selected.rawValue : Ink.section.rawValue])
            c.setAlpha(on ? 1 : 0.23)
            c.addPath(lamp.lens)
            c.fillPath()
            c.setAlpha(1)
            if labels, let caption = lamp.caption {
                c.setFillColor(inks[Ink.seam.rawValue])
                c.addPath(caption)
                c.fillPath()
            }
        }
    }
}

/// Project both the visible artwork and the interactive face of a switch
/// from the same sloped plane. Reusing a single screen-space affine scale
/// would leave distant keys and the three indicator labels misaligned.
private struct KeyPlane {
    let origin: Point3
    let slope: Double
    let projection: Projection

    func map(_ path: CGPath) -> CGPath {
        let result = CGMutablePath()
        path.applyWithBlock { element in
            let segment = element.pointee
            func point(_ index: Int) -> CGPoint {
                let q = segment.points[index]
                let p = projection.project(origin + Point3(q.x, q.y, slope * q.y))
                return CGPoint(x: p.x, y: p.y)
            }
            switch segment.type {
            case .moveToPoint: result.move(to: point(0))
            case .addLineToPoint: result.addLine(to: point(0))
            case .addQuadCurveToPoint: result.addQuadCurve(to: point(1), control: point(0))
            case .addCurveToPoint: result.addCurve(to: point(2), control1: point(0), control2: point(1))
            case .closeSubpath: result.closeSubpath()
            @unknown default: break
            }
        }
        return result
    }
}
