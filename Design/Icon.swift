// Render each physical size separately for clean edges on standard and Retina displays.
import AppKit

guard CommandLine.arguments.count == 2 else {
    fputs("Run swift Design/Icon.swift <output.iconset>\n", stderr)
    exit(2)
}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ rgb: Int, _ opacity: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: opacity)
}

func render(_ size: Int) -> Data {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let unit = CGFloat(size) / 1024
    c.translateBy(x: 0, y: CGFloat(size))
    c.scaleBy(x: unit, y: -unit)
    c.setLineJoin(.round)
    c.setLineCap(.round)
    let mint = color(0x61E2D0)
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func stroke(_ path: CGPath, _ tint: CGColor, _ width: CGFloat) {
        c.addPath(path)
        c.setStrokeColor(tint)
        c.setLineWidth(width)
        c.strokePath()
    }
    func gradient(_ colors: [CGColor]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                   colors: colors as CFArray, locations: nil)!
    }

    // Continuous, flattened corners with an inset bevel and a soft base shadow.
    let tile = CGMutablePath()
    tile.move(to: point(512, 100))
    for corner in 0..<4 {
        let t = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(corner) * .pi / 2)
            .translatedBy(x: -512, y: -512)
        tile.addLine(to: point(636, 100).applying(t))
        tile.addCurve(to: point(924, 388).applying(t),
                      control1: point(864, 100).applying(t),
                      control2: point(924, 160).applying(t))
    }
    tile.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -16 * unit), blur: 28 * unit, color: color(0x000000, 0.32))
    c.addPath(tile)
    c.setFillColor(color(0x12191F))
    c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(tile)
    c.clip()
    c.drawLinearGradient(gradient([color(0x2C3B42), color(0x131D25), color(0x0D131B)]),
                         start: point(350, 100), end: point(674, 924),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.drawRadialGradient(gradient([color(0x33BFA7, 0.13), color(0x33BFA7, 0)]),
                         startCenter: point(605, 330), startRadius: 0,
                         endCenter: point(605, 330), endRadius: 476, options: [])
    stroke(tile, color(0xC6E5ED, 0.18), 9)
    c.restoreGState()

    // Mouse in plan view. The palm follows a sparse, curved wireframe.
    c.translateBy(x: 516, y: 509)
    c.rotate(by: 32 * .pi / 180)
    let body = CGMutablePath()
    body.move(to: point(0, -302))
    body.addCurve(to: point(203, -110), control1: point(128, -302), control2: point(202, -239))
    body.addCurve(to: point(216, 93), control1: point(204, -44), control2: point(215, 8))
    body.addCurve(to: point(0, 304), control1: point(218, 227), control2: point(135, 304))
    body.addCurve(to: point(-216, 93), control1: point(-135, 304), control2: point(-218, 227))
    body.addCurve(to: point(-203, -110), control1: point(-215, 8), control2: point(-204, -44))
    body.addCurve(to: point(0, -302), control1: point(-202, -239), control2: point(-128, -302))
    body.closeSubpath()
    let seam = CGMutablePath()
    seam.move(to: point(-207, -63))
    seam.addCurve(to: point(207, -63), control1: point(-109, -17), control2: point(109, -17))

    c.saveGState()
    c.addPath(body)
    c.clip()
    c.drawLinearGradient(gradient([color(0x25464A), color(0x11202A), color(0x101F27)]),
                         start: point(-120, -250), end: point(160, 250),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let mesh = CGMutablePath()
    for side: CGFloat in [-1, 1] {
        mesh.move(to: point(side * 81, -32))
        mesh.addCurve(to: point(side * 51, 304), control1: point(side * 108, 99), control2: point(side * 111, 228))
    }
    for y: CGFloat in size > 48 ? [43, 160] : [99] {
        mesh.move(to: point(-222, y))
        mesh.addCurve(to: point(222, y), control1: point(-111, y + 79), control2: point(111, y + 79))
    }
    if size >= 32 { stroke(mesh, color(0x55CBBF, 0.68), size < 64 ? 18 : 12) }
    c.restoreGState()

    c.saveGState()
    c.setShadow(offset: .zero, blur: 32 * unit, color: color(0x3DE7C4, 0.28))
    stroke(body, mint, size <= 32 ? 48 : 32)
    stroke(seam, mint, size <= 32 ? 34 : 23)
    c.restoreGState()

    if size >= 48 {
        c.setStrokeColor(mint)
        c.setLineWidth(18)
        c.strokeLineSegments(between: [point(0, -294), point(0, -247),
                                       point(0, -94), point(0, -32)])
    }
    let wheelWidth: CGFloat = size < 48 ? 78 : 58
    let wheel = CGPath(roundedRect: CGRect(x: -wheelWidth / 2, y: -225,
                                           width: wheelWidth, height: 113),
                       cornerWidth: wheelWidth / 2, cornerHeight: wheelWidth / 2, transform: nil)
    c.addPath(wheel)
    c.setFillColor(color(0xA1FFEA))
    c.fillPath()
    let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
    return bitmap.representation(using: .png, properties: [:])!
}

for dimension in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        let name = "icon_\(dimension)x\(dimension)\(suffix).png"
        try render(dimension * scale).write(to: output.appendingPathComponent(name))
    }
}
