import Cocoa

/// In-memory probes only. No event taps, postings or changes to user profiles.
func checkLocalScrolling() {
    let profile = DevicePreset()
    let host = NSRunningApplication.current
    let rule = Application(path: "/Applications/Kumo.app")

    precondition(!profile.permits(nil, host))
    precondition(profile.inputRoute(nil, host, listWheel: false) == .native)
    precondition(profile.inputRoute(nil, host, listWheel: true) == .scrollOnly)
    var inspected = false
    func hit() -> Bool { inspected = true; return true }
    precondition(profile.inputRoute(nil, nil, listWheel: hit()) == .enhanced)
    precondition(!inspected)

    profile.allowlist = true
    precondition(profile.inputRoute(nil, host, listWheel: true) == .native)
    precondition(profile.inputRoute(rule, host, listWheel: true) == .scrollOnly)
    profile.bypass.insert(rule.path)
    precondition(profile.inputRoute(rule, host, listWheel: true) == .native)
    profile.bypass.removeAll()
    profile.enabled = false
    precondition(profile.inputRoute(rule, host, listWheel: true) == .native)

    let savedRoute = AtlasEventGate.route
    let savedScroll = Options.shared.scroll
    let savedApps = Options.shared.application
    defer {
        AtlasEventGate.route = savedRoute
        Options.shared.scroll = savedScroll
        Options.shared.application = savedApps
    }
    let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!
    wheel.flags = []
    wheel.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(host.processIdentifier))
    AtlasEventGate.route = { _ in .scrollOnly }
    precondition(!AtlasEventGate.shouldProcess(wheel))
    let replay = wheel.copy()!
    ScrollUtils.shared.markSyntheticSmoothEvent(replay)
    precondition(AtlasEventGate.inputRoute(replay) == .native)
    let options = OPTIONS_SCROLL_DEFAULT()
    options.smooth = false
    options.reverse = true
    options.reverseVertical = true
    Options.shared.scroll = options
    Options.shared.application = OPTIONS_APPLICATION_DEFAULT()
    let before = ScrollEvent(with: wheel).Y.usableValue
    precondition(before != 0)
    precondition(ScrollCore.shared.handleScroll(wheel, route: .standard) != nil)
    precondition(ScrollEvent(with: wheel).Y.usableValue == -before)
    print("PASS list-only wheel routing, reversal, disabled devices, exclusions and synthetic event isolation")
}
