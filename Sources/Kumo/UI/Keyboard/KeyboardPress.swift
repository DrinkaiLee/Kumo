import AppKit
import QuartzCore

/// Pick against the unpressed pose, including occluders, at the one pixel
/// under the cursor. This avoids rasterizing a new depth map on every click.
struct KeyboardSurface {
    let shell: Shell
    let projection: Projection
    let caps: Range<Int>?
    let switches: Range<Int>?

    func key(at point: CGPoint) -> String? {
        let p = projection.projected
        var front = -Double.infinity
        var hit: String?
        for face in shell.faces {
            let a = p[face.a]
            let b = p[face.b]
            let c = p[face.c]
            guard point.x >= min(a.x, b.x, c.x), point.x <= max(a.x, b.x, c.x),
                point.y >= min(a.y, b.y, c.y), point.y <= max(a.y, b.y, c.y)
            else { continue }
            let u = b - a
            let v = c - a
            let det = u.x * v.y - v.x * u.y
            guard abs(det) > 0.00001 else { continue }
            let dx = point.x - a.x
            let dy = point.y - a.y
            let s = (dx * v.y - dy * v.x) / det
            let t = (dy * u.x - dx * u.y) / det
            guard min(s, t, 1 - s - t) >= -0.000001 else { continue }
            let depth = a.z + s * u.z + t * v.z
            guard depth > front else { continue }
            front = depth
            let movable = caps?.contains(face.a) != false || switches?.contains(face.a) == true
            hit = movable ? face.key : nil
        }
        guard let hit, shell.travelRanges[hit] != nil else { return nil }
        return hit
    }
}

/// A very short click still completes the downstroke. A long hold stays
/// bottomed out without a running timer, then returns from the same depth.
struct KeyStrokeMotion {
    let kind: SwitchKind
    let start: CFTimeInterval
    private(set) var lift: CFTimeInterval?
    var bottom: CFTimeInterval { start + (kind == .linear ? 0.060 : 0.072) }

    init(kind: SwitchKind, start: CFTimeInterval) {
        self.kind = kind
        self.start = start
    }

    mutating func release(at now: CFTimeInterval) {
        lift = max(bottom + 0.016, now)
    }

    func amount(at now: CFTimeInterval) -> Double {
        if let lift, now >= lift {
            let t = clamp((now - lift) / 0.105)
            // Fast spring return, with one small damped rebound against the stop.
            if t < 0.62 { return 1 - pow(t / 0.62, 1.6) }
            return 0.055 * pow(sin(.pi * (t - 0.62) / 0.38), 2)
        }
        let t = clamp((now - start) / (bottom - start))
        if kind == .linear { return t * (0.64 + 0.36 * t) }
        // Resistance builds before the cam crosses the leaf, then drops away.
        if t < 0.52 { return 0.40 * (1 - pow(1 - t / 0.52, 1.65)) }
        return 0.40 + 0.60 * pow((t - 0.52) / 0.48, 1.35)
    }
}

final class KeyboardPress {
    private var clock: Timer?
    private var motion: KeyStrokeMotion?
    private weak var view: NSView?
    private var struck = false
    private var returned = false
    var soundEnabled = true
    var reduceMotion = false
    var play: (SwitchKind, String, Bool) -> Void = { kind, key, up in
        KeyboardSound.shared.play(kind, key: key, release: up)
    }
    private(set) var depression: KeyDepression?

    func begin(_ id: String, kind: SwitchKind, in view: NSView) {
        // A second audition may start before the first spring has settled.
        if let motion, motion.lift != nil, struck, !returned, soundEnabled, let depression {
            play(motion.kind, depression.id, true)
        }
        cancel()
        self.view = view
        motion = KeyStrokeMotion(kind: kind, start: CACurrentMediaTime())
        depression = KeyDepression(id: id, amount: 0, reducedMotion: reduceMotion)
        run()
    }

    func release() {
        guard motion != nil, motion?.lift == nil else { return }
        motion?.release(at: CACurrentMediaTime())
        run()
    }

    private func run() {
        guard clock == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 90.0, repeats: true) { [weak self] _ in self?.tick() }
        clock = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func tick() {
        guard let view, let motion, let depression, view.window?.isVisible == true,
            !view.isHiddenOrHasHiddenAncestor
        else {
            cancel()
            return
        }
        let now = CACurrentMediaTime()
        // The recorded impact peaks about 23 ms into the downstroke clip.
        if !struck && now >= motion.bottom - 0.026 {
            struck = true
            if soundEnabled { play(motion.kind, depression.id, false) }
        }
        if let lift = motion.lift {
            if !returned && now >= lift + 0.045 {
                returned = true
                if soundEnabled && struck { play(motion.kind, depression.id, true) }
            }
            if now >= lift + 0.105 {
                cancel()
                return
            }
        } else if now >= motion.bottom {
            clock?.invalidate()
            clock = nil
        }
        let amount = reduceMotion ? 1.0 : motion.amount(at: now)
        guard amount != depression.amount else { return }
        self.depression = KeyDepression(id: depression.id, amount: amount, reducedMotion: reduceMotion)
        view.needsLayout = true
        view.needsDisplay = true
    }

    func cancel() {
        clock?.invalidate()
        clock = nil
        motion = nil
        struck = false
        returned = false
        guard depression != nil else { return }
        depression = nil
        view?.needsLayout = true
        view?.needsDisplay = true
    }

    deinit { clock?.invalidate() }
}
