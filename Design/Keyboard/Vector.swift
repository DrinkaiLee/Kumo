import AppKit
import Foundation

private extension CGPath {
    /// Store coordinates in hundredths of a point. Each cap remains a separate
    /// named group and its legend is an editable vector path.
    var commands: String {
        var result = ""
        applyWithBlock { element in
            let e = element.pointee
            func pair(_ i: Int) -> String {
                let p = e.points[i]
                return "\(Int((p.x * 100).rounded())) \(Int((p.y * 100).rounded()))"
            }
            switch e.type {
            case .moveToPoint: result += "M" + pair(0)
            case .addLineToPoint: result += "L" + pair(0)
            case .addQuadCurveToPoint: result += "Q" + pair(0) + " " + pair(1)
            case .addCurveToPoint: result += "C" + pair(0) + " " + pair(1) + " " + pair(2)
            case .closeSubpath: result += "Z"
            @unknown default: fatalError("Unknown path element")
            }
        }
        return result
    }
}

extension KeyboardArtwork {
    func svg(view: String) -> String {
        let w = Int(size.width), h = Int(size.height)
        var result = """
        <svg xmlns="http://www.w3.org/2000/svg" id="\(view)" width="\(w)" height="\(h)"
             viewBox="0 0 \(w * 100) \(h * 100)" fill="none" stroke-linecap="round" stroke-linejoin="round">
        <title>Kumo · \(layout.rawValue) 键机械键盘 · \(view == "top" ? "俯视" : "立体")</title>
        """
        for part in drawing {
            if let key = part.key {
                result += "\n<g id=\"\(view)-\(key.id)\" data-key=\"\(key.id)\" data-block=\"\(key.cluster.rawValue)\">"
                result += "<title>\(key.id)</title>"
            } else { result += "\n<g id=\"\(view)-case\">" }
            for (i, path) in part.strokes.enumerated() where !path.isEmpty {
                result += "\n<path stroke=\"\(light[i])\" stroke-width=\"\(Int((weight[i] * 100).rounded()))\" d=\"\(path.commands)\"/>"
            }
            if let legend = part.legend, !legend.isEmpty {
                let ink = part.key?.cluster == .media ? Ink.selected : Ink.control
                result += "\n<path class=\"legend\" fill=\"\(light[ink.rawValue])\" d=\"\(legend.commands)\"/>"
            }
            if let face = part.surface {
                result += "\n<path class=\"face\" fill=\"transparent\" d=\"\(face.commands)\"/>"
            }
            result += "\n</g>"
        }
        for lamp in lights {
            let ink = lamp.on ? Ink.selected : Ink.section
            result += "\n<g id=\"\(view)-lamp-\(lamp.key)\" data-indicator=\"\(lamp.key)\">"
            result += "<title>\(lamp.key)</title>"
            result += "<path class=\"lens\" fill=\"\(light[ink.rawValue])\" fill-opacity=\"\(lamp.on ? 1 : 0.23)\" d=\"\(lamp.lens.commands)\"/>"
            if let caption = lamp.caption {
                result += "<path class=\"legend\" fill=\"\(light[Ink.seam.rawValue])\" d=\"\(caption.commands)\"/>"
            }
            result += "</g>"
        }
        return result + "\n</svg>"
    }

    var darkRules: String {
        zip(light, dark).map { light, dark in
            ".dark [stroke='\(light)']{stroke:\(dark)}.dark [fill='\(light)']{fill:\(dark)}"
        }.joined(separator: "\n")
    }
}

extension KeyboardArtwork {
    func bitmap(darkMode: Bool, labels: Bool, scale: Int = 2) throws -> Data {
        let width = Int(size.width) * scale, height = Int(size.height) * scale
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        c.setFillColor(Self.color(darkMode ? "#151c26" : "#f5f8fc"))
        c.fill(CGRect(origin: .zero, size: size))
        draw(in: c, darkMode: darkMode, labels: labels)
        let image = NSBitmapImageRep(cgImage: c.makeImage()!)
        return image.representation(using: .png, properties: [:])!
    }
}
