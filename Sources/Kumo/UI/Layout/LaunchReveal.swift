import AppKit
import QuartzCore

/// A short-lived cover for the first window. Device discovery and normal
/// layout proceed underneath. Core Animation owns all per-frame work.
final class LaunchReveal: NSView {
    override var isFlipped: Bool { true }
    private weak var state: AtlasState?
    private let line = CAShapeLayer()
    private let start = CACurrentMediaTime()
    private var playing = false
    private static let halfLine: CGFloat = 74

    static func mount(_ host: NSView, in window: NSWindow, state: AtlasState) -> LaunchReveal? {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            let bounds = window.contentView?.bounds else {
            window.contentView = host
            return nil
        }
        // SwiftUI rebuilds its own layer tree. Give the cover a stable sibling.
        let root = NSView(frame: bounds)
        root.wantsLayer = true
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        root.addSubview(host)
        window.contentView = root
        let cover = LaunchReveal(frame: bounds)
        cover.state = state
        cover.autoresizingMask = [.width, .height]
        cover.wantsLayer = true
        cover.setAccessibilityElement(false)
        root.addSubview(cover, positioned: .above, relativeTo: host)
        cover.prepare()
        state.onOpeningFrame = { [weak cover] view in cover?.schedule(view) }
        // Do not hold the UI up for a sleeping or unavailable receiver.
        cover.timeout(after: 0.36, ifOffline: true)
        cover.timeout(after: 1.8, ifOffline: false)
        return cover
    }

    private func prepare() {
        guard let layer else { return }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer.zPosition = 1
        layer.backgroundColor = NSColor(rgb: dark ? 0x171B22 : 0xF1F4F9).cgColor
        line.strokeColor = NSColor(rgb: dark ? 0x69C6FF : 0x0063C6).cgColor
        line.lineCap = .round
        line.lineJoin = .round
        line.fillColor = nil
        line.lineWidth = 2
        line.frame = bounds
        line.contentsScale = window?.backingScaleFactor ?? 1
        let path = CGMutablePath()
        path.move(to: CGPoint(x: bounds.midX - Self.halfLine, y: bounds.midY))
        path.addLine(to: CGPoint(x: bounds.midX + Self.halfLine, y: bounds.midY))
        line.path = path
        layer.addSublayer(line)
    }

    private func timeout(after delay: Double, ifOffline: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.playing else { return }
            if !ifOffline || (self.state?.scanning == false && self.state?.device == nil) {
                self.fadeOut()
            }
        }
    }

    private func schedule(_ view: ModelViewport) {
        // Defer until SwiftUI has committed the viewport's window coordinates.
        state?.onOpeningFrame = nil
        let delay = max(0, start + 0.22 - CACurrentMediaTime())
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak view] in
            guard let self, !self.playing, self.superview != nil, let view, view.window === self.window,
                let (frame, image) = view.openingDrawing()
            else { return }
            self.play(frame: frame, image: image, target: view.convert(view.bounds, to: self))
        }
    }

    /// Flatten the perimeter itself into the initial line. Equal point counts
    /// let Core Animation unfold it without a jump or a substitute mouse icon.
    private func play(frame: Frame, image: CGImage, target: CGRect) {
        guard let layer, let edge = frame.outlines().max(by: { $0.count < $1.count }) else {
            fadeOut()
            return
        }
        let shape = CGMutablePath()
        shape.addLines(between: edge)
        let box = shape.boundingBox
        guard box.width > 1, box.height > 1 else { fadeOut(); return }
        playing = true
        let flat = CGMutablePath()
        flat.addLines(between: edge.map {
            CGPoint(x: target.width / 2 + ($0.x - box.midX) * 2 * Self.halfLine / box.width,
                    y: target.height / 2)
        })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let group = CALayer()
        group.frame = target
        layer.addSublayer(group)

        // Reuse the viewport's transparent wire plate, including the actual
        // buttons, wheel, grid and hidden edges. A soft leading edge reveals it.
        let wires = CALayer()
        wires.frame = group.bounds
        wires.contents = image
        group.addSublayer(wires)
        let mask = CAGradientLayer()
        mask.frame = group.bounds.insetBy(dx: -target.width, dy: 0)
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
        mask.locations = [0.44, 0.56]
        mask.position.x = target.width
        wires.mask = mask

        line.removeFromSuperlayer()
        line.frame = group.bounds
        line.path = shape
        line.opacity = 0
        group.addSublayer(line)
        let origin = layer.convertTime(CACurrentMediaTime(), from: nil)
        func tween(_ item: CALayer, _ key: String, _ from: Any, _ to: Any, _ time: Double, _ length: Double) {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = from
            animation.toValue = to
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 1 / 3, 0, 2 / 3, 1)
            animation.beginTime = origin + time
            animation.duration = length
            animation.fillMode = .backwards
            item.add(animation, forKey: key)
        }
        tween(line, "path", flat, shape, 0, 0.72)
        tween(mask, "position.x", 0, target.width, 0.60, 0.78)
        tween(line, "opacity", 1, 0, 0.95, 0.44)
        tween(group, "position", CGPoint(x: bounds.midX, y: bounds.midY), group.position, 1.12, 0.62)
        CATransaction.commit()
        // Keep the two renderings aligned throughout the final dissolve.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.74) { [weak self] in self?.fadeOut() }
    }

    private func fadeOut() {
        let duration = playing ? 0.55 : 0.21
        playing = true
        state?.onOpeningFrame = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = 0
        } completionHandler: { [weak self] in self?.dismiss() }
    }

    override func mouseDown(with event: NSEvent) { dismiss() }
    override func rightMouseDown(with event: NSEvent) { dismiss() }
    override func scrollWheel(with event: NSEvent) { dismiss() }
    func dismiss() {
        guard superview != nil else { return }
        state?.onOpeningFrame = nil
        removeFromSuperview()
    }
}
