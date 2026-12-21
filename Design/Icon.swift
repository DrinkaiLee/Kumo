// Kumo's keyboard and mouse share one blue glass stroke. Coordinates are in the 1024 pt
// master with a centered origin. Render smaller sizes with optical corrections.
import AppKit

guard CommandLine.arguments.count == 2 else {
    fputs("Run swift -O Design/Icon.swift <output.iconset>\n", stderr)
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

typealias RGB = SIMD3<Double>
let white = RGB(repeating: 255)
func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB { a + (b - a) * clamp(t) }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = clamp((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}
func glow(_ x: Double, _ width: Double) -> Double {
    let u = x / width
    return exp(-u * u)
}

// A white tile keeps the glass and the color on the two devices.
func tile(_ x: Double, _ y: Double) -> (RGB, Double) {
    let a = max(0, (abs(x) - 137) / 275), b = max(0, (abs(y) - 137) / 275)
    let distance = (1 - pow(pow(a, 2.75) + pow(b, 2.75), 1 / 2.75)) * 275
    let edge = clamp(distance + 0.5)
    let shadow = 0.21 * glow(max(0, -distance - y * 0.027), 17)
    let gray = (7 + 6 * y / 412) * smooth(0, 32, distance)
    let alpha = edge + (1 - edge) * shadow
    let paper = white - RGB(gray, gray, gray * 0.86)
    return (mix(RGB(13, 18, 33), paper, edge / max(alpha, 0.0001)), alpha)
}

// One blue pigment. Highlights vary only its luminance and opacity.
let blue = RGB(0, 128, 255)
func tint(_ x: Double, _ y: Double) -> RGB {
    let light = 0.006 + 0.16 * glow(y + x * 0.27 + 270, 172)
    return mix(blue, white, light)
}

// Signed distance to a rounded key or bezel. The gap around the mouse
// cuts through the keyboard outline, including the small optical masters.
func rounded(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Double {
    let a = abs(x) - w + r, b = abs(y) - h + r
    return hypot(max(a, 0), max(b, 0)) + min(0, max(a, b)) - r
}

func strokes(_ u: Double, _ v: Double, small: Double) -> Double {
    let weight = 26 + 10 * small
    let dx = u - 167, dy = v - 74
    let x = 0.9703 * dx + 0.2419 * dy
    let y = 0.9703 * dy - 0.2419 * dx
    let shell = hypot(x, max(0, abs(y) - 54)) - (105 + 7 * small)
    let wheel = hypot(x, max(0, abs(y + 56) - 23)) - (22 + 6 * small)
    let mouse = min(abs(shell) - weight, wheel)

    let kx = u + 65, ky = v + 57
    // Round both terminals where the bezel disappears behind the mouse.
    let bottomEnd = -38 - 21 * small
    let rim: Double
    if v > -57 && u > bottomEnd {
        rim = hypot(u - bottomEnd, v - 100)
    } else if u > 101 && v > -158 {
        rim = hypot(u - 157, v + 158)
    } else {
        rim = rounded(kx, ky, 222, 157, 56)
    }
    var board = abs(rim) - weight
    if small < 0.75 {
        // Rounded key marks and a longer space bar survive downsampling.
        let keyX = kx + 125
        let col = min(ky > -31 ? 2.0 : 3.0, max(0, (keyX / 80).rounded()))
        let row = min(1, max(0, ((ky + 66) / 70).rounded()))
        let key = rounded(keyX - 80 * col, ky + 66 - 70 * row, 23, 20, 14)
        board = min(board, key, rounded(kx + 68, ky - 76, 80, 18, 18))
    } else {
        board = min(board, hypot(abs(kx + 70) - 55, ky + 52) - 29,
                    rounded(kx + 70, ky - 46, 83, 25, 25))
    }
    return min(mouse, board)
}

func pixel(_ x: Double, _ y: Double, small: Double) -> (RGB, Double) {
    let (base, alpha) = tile(x, y)
    guard abs(x) < 383, abs(y) < 361 else { return (base, alpha) }
    let distance = strokes(x, y, small: small)
    let shadow = strokes(x, y - 11, small: small)
    let ground = mix(base, blue * 0.66, 0.16 * glow(max(shadow, 0), 16))
    if distance > 1 { return (ground, alpha) }

    // A fine highlight follows the upper left edge of each glass stroke.
    let light = strokes(x - 0.43, y - 0.9, small: small) - distance
    let detail = 1 - small
    var line = tint(x, y)
    line = mix(line, blue * 0.89, detail * 0.48 * glow(distance + 1, 2))
    line = mix(line, white, detail * (0.38 + 0.24 * light) * glow(distance + 3.8, 2.3))
    line = mix(line, white, detail * (0.068 + 0.05 * light) * glow(distance + 13, 7))
    return (mix(ground, line, clamp(0.5 - distance)), alpha)
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
func render(_ size: Int) -> Data {
    // Supersample the small masters before reducing to actual pixels.
    let n = min(1024, max(512, 4 * size))
    let scale = 1024.0 / Double(n)
    let small = 16.0 / Double(size)
    let image = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                          space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let bytes = image.data!.assumingMemoryBound(to: UInt8.self)
    for row in 0..<n {
        for col in 0..<n {
            let x = (Double(col) + 0.5) * scale - 512
            let y = (Double(row) + 0.5) * scale - 512
            let (rgb, alpha) = pixel(x, y, small: small)
            let i = (row * n + col) * 4
            for k in 0..<3 { bytes[i + k] = UInt8(clamping: Int((rgb[k] * alpha).rounded())) }
            bytes[i + 3] = UInt8((255 * alpha).rounded())
        }
    }
    let bitmap = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                           space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    bitmap.interpolationQuality = .high
    bitmap.draw(image.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    return NSBitmapImageRep(cgImage: bitmap.makeImage()!).representation(using: .png, properties: [:])!
}

var cache = [Int: Data]()
for dimension in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        let name = "icon_\(dimension)x\(dimension)\(suffix).png"
        let size = dimension * scale
        if cache[size] == nil { cache[size] = render(size) }
        try cache[size]!.write(to: output.appendingPathComponent(name))
    }
}
