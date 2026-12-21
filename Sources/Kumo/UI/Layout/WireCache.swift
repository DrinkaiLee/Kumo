import AppKit

/// Everything that affects the static wire drawing, in logical points.
struct WireStyle: Equatable {
    let size: CGSize
    let scale: CGFloat
    let dark, contrast, labels, grid, hidden: Bool

    // The projection, visibility and picking buffers are independent of
    // drawing colors and backing scale.
    func sharesGeometry(with other: WireStyle) -> Bool {
        size == other.size && labels == other.labels && grid == other.grid && hidden == other.hidden
    }

    func project(_ shell: Shell, view: Orbit) -> Frame {
        Frame(shell, size: size, view: view, labels: labels, mesh: grid, showHidden: hidden)
    }

    func drawing(_ frame: Frame, focus: Set<String> = []) -> WireDrawing {
        WireDrawing(frame: frame, keys: focus, labels: labels, isDark: dark, increasedContrast: contrast)
    }
}

/// A plate and its matching hit map always travel together. Don't stretch a
/// bitmap across displays, or apply an old hit map after resizing a window.
final class WirePlate {
    let style: WireStyle
    let frame: Frame
    let image: CGImage

    init?(style: WireStyle, frame: Frame) {
        let width = Int(ceil(style.size.width * style.scale))
        let height = Int(ceil(style.size.height * style.scale))
        guard width > 0, height > 0, width * height <= 6_000_000,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / style.size.width, y: -CGFloat(height) / style.size.height)
        style.drawing(frame).drawShell(in: context)
        guard let image = context.makeImage() else { return nil }
        self.style = style
        self.image = image
        self.frame = frame
    }
}

/// Main-thread cache. Warm one other connected model at a time. Work queued
/// for an old size or theme is discarded before it can replace a newer entry.
final class WireCache {
    private var plates = [(id: String, plate: WirePlate)]()
    private var alternate: (id: String, plate: WirePlate)?
    private weak var tinting: WirePlate?
    private var preparing = false
    private var requested: (id: String, style: WireStyle)?

    func plate(_ id: String, style: WireStyle) -> WirePlate? {
        if let alternate, alternate.id == id, alternate.plate.style == style { return alternate.plate }
        return plates.first { $0.id == id && $0.plate.style == style }?.plate
    }

    // Only the current built-in model needs a second bitmap. Both colors
    // share the existing mesh projection, depth and picking data.
    func prepareAlternate(_ id: String, style: WireStyle) {
        guard let source = plate(id, style: style) else { return }
        let other = WireStyle(
            size: style.size, scale: style.scale, dark: !style.dark, contrast: style.contrast,
            labels: style.labels, grid: style.grid, hidden: style.hidden)
        guard plate(id, style: other) == nil, tinting !== source else { return }
        tinting = source
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = WirePlate(style: other, frame: source.frame)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.tinting === source else { return }
                self.tinting = nil
                guard let result, self.plate(id, style: style) === source else { return }
                self.alternate = (id, result)
            }
        }
    }

    func insert(_ plate: WirePlate, id: String) {
        if alternate?.id == id { alternate = nil }
        plates.removeAll { $0.id == id }
        if plates.count == 2 {
            let removed = plates.removeFirst()
            if alternate?.id == removed.id { alternate = nil }
        }
        plates.append((id, plate))
    }

    func warm(_ id: String?, style: WireStyle, library: MouseLibrary) {
        guard let id, plate(id, style: style) == nil else {
            requested = nil
            return
        }
        requested = (id, style)
        guard !preparing else { return }
        preparing = true
        library.prepareBuiltin(id) { [weak self] shell in
            guard let self else { return }
            guard let shell else {
                self.preparing = false
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let plate = WirePlate(style: style, frame: style.project(shell, view: Orbit()))
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.preparing = false
                    guard let next = self.requested else { return }
                    if next.id == id && next.style == style {
                        if let plate { self.insert(plate, id: id) }
                    } else {
                        self.warm(next.id, style: next.style, library: library)
                    }
                }
            }
        }
    }
}
