import AppKit
import QuartzCore

/// A perimeter and its collapsed form always have the same number of
/// points. Two different models can meet at the line without matching meshes.
struct WirePerimeter {
    static let halfLine: CGFloat = 74
    let shape: CGPath
    let line: CGPath

    init?(_ frame: Frame, size: CGSize) {
        guard let edge = frame.outlines().max(by: { $0.count < $1.count }) else { return nil }
        let path = CGMutablePath()
        path.addLines(between: edge)
        let box = path.boundingBox
        guard box.width > 1, box.height > 1 else { return nil }
        let flat = CGMutablePath()
        flat.addLines(between: edge.map {
            CGPoint(x: size.width / 2 + ($0.x - box.midX) * 2 * Self.halfLine / box.width, y: size.height / 2)
        })
        shape = path
        line = flat
    }
}

/// The new model is already live below the animation. Its picking buffer
/// and the current device are never replaced by a transitional frame.
final class ModelStage: NSView {
    override var isFlipped: Bool { true }
    let surface = WireSurface()
    private var overlay: CALayer?
    var switching: Bool { overlay != nil }

    func cancel() {
        guard let overlay else { return }
        self.overlay = nil
        overlay.removeFromSuperlayer()
        surface.layer?.removeAnimation(forKey: "arrive")
    }

    override func viewDidHide() {
        super.viewDidHide()
        cancel()
    }

    override func setFrameSize(_ size: NSSize) {
        if size != frame.size { cancel() }
        super.setFrameSize(size)
    }

    func swap(from old: Frame, image: CGImage, to new: Frame, dark: Bool) {
        let interrupted = switching
        cancel()
        guard let layer, let live = surface.layer,
              let incoming = WirePerimeter(new, size: bounds.size) else { return }
        let outgoing = interrupted ? nil : WirePerimeter(old, size: bounds.size)
        let meeting: Double = outgoing == nil ? 0 : 0.28
        let group = CALayer()
        group.frame = bounds
        group.zPosition = 1
        group.masksToBounds = true
        overlay = group
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.addSublayer(group)
        CATransaction.setCompletionBlock { [weak self, weak group] in
            guard let self, let group, self.overlay === group else { return }
            self.cancel()
        }
        let now = CACurrentMediaTime()
        func animate(_ target: CALayer, _ key: String, _ a: Any, _ b: Any, _ delay: Double,
                     _ duration: Double, name: String? = nil) {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = a
            animation.toValue = b
            animation.beginTime = target.convertTime(now, from: nil) + delay
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            target.add(animation, forKey: name ?? key)
        }
        func trace() -> CAShapeLayer {
            let path = CAShapeLayer()
            path.frame = group.bounds
            path.contentsScale = window?.backingScaleFactor ?? 1
            path.fillColor = nil
            path.strokeColor = NSColor(rgb: dark ? 0x69C6FF : 0x0063C6).cgColor
            path.lineWidth = 1.8
            path.lineJoin = .round
            path.lineCap = .round
            group.addSublayer(path)
            return path
        }
        if let outgoing {
            let oldWires = CALayer()
            oldWires.frame = group.bounds
            oldWires.contents = image
            group.addSublayer(oldWires)
            animate(oldWires, "opacity", 1, 0, 0, 0.14)
            let outline = trace()
            animate(outline, "path", outgoing.shape, outgoing.line, 0.045, meeting - 0.045)
            animate(outline, "opacity", 1, 0, meeting, 0.045)
        }
        let next = trace()
        animate(next, "path", incoming.line, incoming.shape, meeting + 0.04, 0.29)
        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [0, 1, 1, 0]
        opacity.keyTimes = [0, 0.08, 0.68, 1]
        opacity.beginTime = next.convertTime(now, from: nil) + meeting
        opacity.duration = 0.47
        opacity.fillMode = .both
        opacity.isRemovedOnCompletion = false
        next.add(opacity, forKey: "trace")
        animate(live, "opacity", 0, 1, meeting + 0.25, 0.22, name: "arrive")
        CATransaction.commit()
    }
}
