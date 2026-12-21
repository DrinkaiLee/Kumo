import AppKit
import QuartzCore

/// Interpolate the orbit itself, so every frame can resolve depth and silhouettes.
struct CameraMove {
    let from: Orbit
    let to: Orbit
    let yaw: Double
    let duration: Double

    init(from: Orbit, to: Orbit, duration: Double? = nil) {
        self.from = from
        self.to = to
        let delta = (to.yaw - from.yaw).truncatingRemainder(dividingBy: 360)
        yaw = delta > 180 ? delta - 360 : (delta < -180 ? delta + 360 : delta)
        let angle = hypot(yaw, to.elevation - from.elevation)
        self.duration = duration ?? clamp(0.23 + angle * 0.00125, 0.23, 0.48)
    }

    func at(_ progress: Double) -> Orbit {
        if progress <= 0 { return from }
        if progress >= 1 { return to }
        let t = progress * progress * (3 - 2 * progress)
        return Orbit(
            yaw: from.yaw + yaw * t, elevation: mix(from.elevation, to.elevation, t),
            zoom: mix(from.zoom, to.zoom, t),
            pan: CGPoint(x: mix(from.pan.x, to.pan.x, t), y: mix(from.pan.y, to.pan.y, t)), pose: nil)
    }
}

/// Keep the selected segment at its destination. Only invalidate the viewport
/// on a display tick, never the rest of the SwiftUI inspector.
final class CameraMotion: NSObject {
    private(set) var presented: Orbit?
    private(set) var target: Orbit?
    private var move: CameraMove?
    private(set) var separation = 0.0
    private var destination = 0.0
    private var travel: (from: Double, start: CFTimeInterval, duration: Double)?
    private var start: CFTimeInterval = 0
    private var stopClock: (() -> Void)?
    private weak var view: NSView?
    var running: Bool { move != nil || travel != nil }

    func set(_ next: Orbit, in view: NSView, animated: Bool, expanded: Bool = false) {
        let end = expanded ? 1.0 : 0.0
        let changingStack = end != destination
        guard next != target || changingStack || !animated else { return }
        self.view = view
        target = next
        destination = end
        guard let current = presented, animated,
            view.window?.isVisible == true, !view.isHiddenOrHasHiddenAncestor,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else {
            finish()
            return
        }
        start = CACurrentMediaTime()
        if changingStack {
            let duration = max(0.19, abs(end - separation) * 0.84)
            travel = (separation, start, duration)
            move = CameraMove(from: current, to: next, duration: duration)
        } else if next.pose != nil && (current.yaw != next.yaw || current.elevation != next.elevation) {
            move = CameraMove(from: current, to: next)
        } else {
            move = nil
            if travel == nil {
                finish()
                return
            }
            presented = next
            invalidate()
        }
        guard stopClock == nil else { return }
        if #available(macOS 14, *), let screen = view.window?.screen {
            let clock = screen.displayLink(target: self, selector: #selector(tick))
            clock.add(to: .main, forMode: .common)
            stopClock = { clock.invalidate() }
        } else {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            stopClock = { timer.invalidate() }
        }
    }

    @objc private func tick() {
        guard let view, view.window?.isVisible == true, !view.isHiddenOrHasHiddenAncestor,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else {
            finish()
            return
        }
        let now = CACurrentMediaTime()
        if let travel {
            let u = clamp((now - travel.start) / travel.duration)
            separation = mix(travel.from, destination, u)
            if u >= 1 {
                separation = destination
                self.travel = nil
            }
        }
        if let move {
            let progress = (now - start) / move.duration
            presented = move.at(progress)
            if progress >= 1 { self.move = nil }
        }
        if !running { finish() }
        invalidate()
    }

    /// Start a manual drag at the last displayed angle, even on a rapid reversal.
    func takeOver() -> Orbit? {
        guard move != nil, var orbit = presented else { return nil }
        orbit.pose = nil
        target = orbit
        presented = orbit
        move = nil
        if travel == nil { finish() }
        return orbit
    }

    private func invalidate() {
        view?.needsLayout = true
        view?.needsDisplay = true
    }
    func finish() {
        let changed = presented != target || running || separation != destination
        presented = target
        separation = destination
        travel = nil
        move = nil
        stopClock?()
        stopClock = nil
        if changed { invalidate() }
    }
    deinit { stopClock?() }
}
