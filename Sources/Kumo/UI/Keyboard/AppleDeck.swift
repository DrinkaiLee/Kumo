import Foundation

/// Simplified unibody and desktop enclosures, in millimetres. The case dimensions
/// are from the product specs. Key wells, grilles and trackpad are approximations.
struct AppleDeck {
    let model: KeyboardVariant
    let palmRest: Bool
    var pitchX: Double { model.laptop ? 18.85 : (model.fullSize ? 18.36 : 18.15) }
    var pitchY: Double { model.laptop ? 18.15 : 19.0 }
    var fieldWidth: Double { pitchX * (model.fullSize ? 22.4 : 15) }
    var fieldDepth: Double { pitchY * (model.shortRow ? 5.64 : 6) }
    var fieldX: Double { -fieldWidth / 2 }
    var fieldY: Double {
        guard model.laptop && palmRest else { return -fieldDepth / 2 }
        let margin: Double
        switch model {
        case .pro16: margin = 24
        case .air15: margin = 19
        case .neo: margin = 10
        default: margin = 13
        }
        return -model.dimensions.height / 2 + margin
    }
    var slope: Double { model.laptop ? 0 : -0.060 }
    func height(at y: Double) -> Double {
        if !model.laptop { return 6.0 + slope * y }
        switch model {
        case .pro14, .pro16: return 11
        case .airM1: return 7.4
        default: return 8.2
        }
    }
    func makeShell() -> Shell {
        var shell = Shell()
        let notebook = model.laptop && palmRest
        let width = model.dimensions.width
        let depth = model.laptop && !palmRest ? fieldDepth + 11 : model.dimensions.height
        let radius: Double = notebook ? 14 : 7
        func ring(_ inset: Double, _ z: Double, _ sloped: Bool = false) -> [Point3] {
            roundedBox(0, 0, width - inset * 2, depth - inset * 2, radius - inset).map { x, y in
                Point3(x, y, z + (sloped ? height(at: y) : 0))
            }
        }
        let taper: Double = notebook ? 3.5 : 1.25
        shell.loft([
            (ring(taper, 0), .seam), (ring(0, 1.25), .detail),
            (ring(0, -0.9, true), .seam), (ring(0.65, 0, true), .rim),
        ])
        func trim(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ ink: Ink = .seam) {
            shell.line(roundedBox(x, y, w, h, r).map { Point3($0, $1, height(at: $1) + 0.055) }, ink, loop: true)
        }
        if model.laptop {
            trim(0, fieldY + fieldDepth / 2, fieldWidth + 3.6, fieldDepth + 3.6, 5, .detail)
            if model == .pro13 {
                let x = fieldX + 7.75 * pitchX
                let y = fieldY + pitchY * 0.32
                trim(x, y, 12.5 * pitchX - 2, 10, 2.7, .control)
                trim(x, y, 12.5 * pitchX - 5, 7.4, 1.65, .detail)
            }
            if [.pro14, .pro16, .pro13, .airM1].contains(model) {
                let side = (width - fieldWidth) / 2
                let cols = max(2, Int((side - 7) / 1.65))
                for sign in [-1.0, 1.0] {
                    for col in 0..<cols {
                        let x = sign * ((width + fieldWidth) / 4 + (Double(col) - Double(cols - 1) / 2) * 1.65)
                        for row in 0..<Int((fieldDepth - 3) / 1.8) {
                            let y = fieldY + 2.0 + Double(row) * 1.8 + Double(col % 2) * 0.7
                            let dot = Point3(x, y, height(at: y) + 0.08)
                            shell.line([dot, dot + Point3(0, 0.56, 0)], .texture)
                        }
                    }
                }
            }
        }
        if notebook {
            let padTop = fieldY + fieldDepth + 7.5
            let padHeight = depth / 2 - padTop - 8.0
            let padWidth = min(width * 0.47, padHeight * 1.56)
            let padY = padTop + padHeight / 2
            trim(0, padY, padWidth, padHeight, 6.1, .control)
            trim(0, padY, padWidth - 1.25, padHeight - 1.25, 5.65, .section)
            trim(0, -depth / 2 + 3.3, width - 38, 3.6, 1.75, .seam)
            let lip = depth / 2 - 0.8
            shell.line(
                [(-34.0, 0.0), (-31, -2.25), (-27, -2.8), (27, -2.8), (31, -2.25), (34, 0)].map {
                    Point3($0, lip + $1, height(at: lip) + 0.07)
                }, .seam)
        }
        if !model.laptop {
            let y = -depth / 2 - 0.06
            func port(_ x: Double, _ w: Double, _ h: Double) {
                shell.line(roundedBox(x, 4.75, w, h, h / 2).map { Point3($0, y, $1) }, .control, loop: true)
            }
            port(0, 9, 3.2)
            port(-width / 2 + 20, 13, 4.5)
            port(-width / 2 + 23, 6, 3.1)
        }
        let foot = notebook ? 11.6 : 8.0
        for x in [-1.0, 1.0] {
            for y in [-1.0, 1.0] {
                let cx = x * (width / 2 - (notebook ? 19 : 11))
                let cy = y * (depth / 2 - (notebook ? 17 : 11))
                func base(_ diameter: Double, _ z: Double) -> [Point3] {
                    roundedBox(cx, cy, diameter, diameter, diameter / 2).map { Point3($0, $1, z) }
                }
                shell.loft([(base(foot - 1, -0.82), .detail), (base(foot, 0), .seam)])
            }
        }
        return shell
    }
}
