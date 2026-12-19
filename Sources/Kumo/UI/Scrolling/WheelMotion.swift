import Darwin

/// A clock-driven filter for discrete wheel distances. One owner supplies
/// monotonic timestamps in seconds, then sends only nonzero integer frames.
/// Reset on a change of target or input mode.
struct WheelMotion {
    private struct Axis {
        // Integral of the requested motion minus whole pixels already sent.
        private var pending = 0.0
        private var remaining = 0.0
        private var slope = 0.0
        private var negative = false

        mutating func append(_ pixels: Double) {
            // The other axis becoming active must not redirect the old tail.
            if pixels == 0 || negative != (pixels < 0) { self = Axis() }
            negative = pixels < 0
            let distance = abs(pixels)
            pending += distance
            remaining += distance
            slope += 0.8 * distance
        }

        // The distance left after u time constants is (a + b*u)*exp(-u).
        // Updating both coefficients makes consecutive steps compose exactly.
        // New notches add to them without queuing or restarting prior notches.
        mutating func step(_ u: Double, decay: Double) {
            remaining = (remaining + slope * u) * decay
            slope *= decay
        }

        mutating func output(final: Bool) -> Int {
            if final {
                remaining = 0
                slope = 0
            }
            // Round cumulative progress, retaining subpixel error even between
            // separated notches. Half-pixel ties cannot cause reverse motion.
            let due = max(0.0, (pending - remaining).rounded())
            guard let whole = Int(exactly: due) else {
                self = Axis()
                return 0
            }
            pending -= due
            return negative ? -whole : whole
        }
    }

    private var horizontal = Axis()
    private var vertical = Axis()
    private var updated = 0.0
    private var lastTick = 0.0
    private var deadline = 0.0
    private var rate = 0.0
    private(set) var isActive = false

    init() {}

    mutating func reset() { self = WheelMotion() }

    private mutating func integrate(to time: Double) {
        let elapsed = time - updated
        guard elapsed > 0 else { return }
        updated = time
        let u = min(40, elapsed * rate)
        let decay = exp(-u)
        horizontal.step(u, decay: decay)
        vertical.step(u, decay: decay)
    }

    /// Distances are already signed, accelerated, and expressed in pixels.
    mutating func add(x: Double, y: Double, at time: Double, duration: Double) {
        guard time.isFinite, duration.isFinite, x.isFinite, y.isFinite, x != 0 || y != 0 else { return }
        if isActive && time - lastTick > 0.35 { reset() }
        if isActive {
            integrate(to: time)
        } else {
            updated = time
            lastTick = time
        }
        horizontal.append(x)
        vertical.append(y)
        // Initial velocity is nonzero, peaks early, then fades to under
        // 0.2% of the original distance remaining by the final tick.
        rate = 8.75 / max(0.001, duration)
        deadline = updated + max(0, duration)
        isActive = true
    }

    mutating func advance(to now: Double) -> (x: Int, y: Int) {
        guard isActive, now.isFinite, now >= updated else { return (0, 0) }
        // Discard delayed events rather than jumping after sleep or a stall.
        guard now - lastTick <= 0.35 else {
            reset()
            return (0, 0)
        }
        lastTick = now
        integrate(to: now)
        isActive = now < deadline
        return (horizontal.output(final: !isActive), vertical.output(final: !isActive))
    }

    /// Deterministic checks also run in optimized command-line builds.
    static func selfCheck() {
        for hz in [60.0, 75, 120, 144] {
            for sign in [-1.0, 1.0] {
                var wheel = WheelMotion()
                var totalX = 0
                var totalY = 0
                var notch = 0
                for i in 0...Int(hz) {
                    let now = Double(i) / hz
                    while notch < 15 && Double(notch) * 0.025 <= now {
                        wheel.add(
                            x: 1.25 * sign, y: -90.75 * sign,
                            at: Double(notch) * 0.025, duration: 0.28)
                        notch += 1
                    }
                    let frame = wheel.advance(to: now)
                    precondition(frame.x * Int(sign) >= 0 && frame.y * Int(sign) <= 0)
                    if i == 1 { precondition(frame.y != 0) }
                    totalX += frame.x
                    totalY += frame.y
                }
                precondition(totalX == 19 * Int(sign) && totalY == -1361 * Int(sign))
                precondition(!wheel.isActive)
            }
        }
        var wheel = WheelMotion()
        wheel.add(x: 0, y: 450, at: 0, duration: 0.28)
        precondition(wheel.advance(to: 0.02).y > 0)
        wheel.add(x: 0, y: -90, at: 0.03, duration: 0.28)
        precondition(wheel.advance(to: 0.05).y < 0)
        wheel.add(x: 90, y: 0, at: 0.06, duration: 0.28)
        precondition(wheel.advance(to: 0.35) == (90, 0))
        wheel.add(x: 0, y: 450, at: 1.0, duration: 0.28)
        precondition(wheel.advance(to: 1.5) == (0, 0) && !wheel.isActive)
        wheel.add(x: 0.5, y: 0, at: 2, duration: 0.28)
        precondition(wheel.advance(to: 2.3) == (1, 0))
        wheel.add(x: 0.5, y: 0, at: 2.4, duration: 0.28)
        precondition(wheel.advance(to: 2.7) == (0, 0))
        wheel.reset()
        precondition(!wheel.isActive && wheel.advance(to: 3) == (0, 0))
    }
}
