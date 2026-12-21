import AppKit
import AtlasCore
import AtlasHardware

func checkDriverPolicy() {
    var fresh = DriverPolicy(preference: nil)
    precondition(fresh.requested && fresh.state == .waitingForDevice)
    fresh.connected = true
    precondition(fresh.state == .permissionRequired)
    fresh.trusted = true
    precondition(fresh.canStart)
    fresh.conflict = true
    precondition(fresh.state == .conflict && !fresh.canStart)
    fresh.conflict = false
    fresh.awake = false
    precondition(fresh.state == .sleeping && fresh.requested)
    fresh.awake = true
    precondition(fresh.canStart)
    fresh.failed = true
    precondition(fresh.state == .failed && !fresh.canStart)
    var paused = DriverPolicy(preference: false)
    paused.connected = true
    paused.trusted = true
    precondition(paused.state == .paused && !paused.canStart)

    let raw = ButtonCore.shared.dispatchEventMask | ScrollCore.shared.hotkeyEventMask
    let mouseOnly = AtlasEventGate.eventMask(raw, keyboard: false)
    precondition(AtlasEventGate.eventMask(raw, keyboard: true) == raw)
    for type: CGEventType in [.keyDown, .keyUp] {
        precondition(mouseOnly & (1 << type.rawValue) == 0)
    }
    for type: CGEventType in [.flagsChanged, .leftMouseDown, .otherMouseDown, .otherMouseUp] {
        precondition(mouseOnly & (1 << type.rawValue) != 0)
    }
    print("PASS mouse and modifier event masks with and without keyboard access")

    var click = ButtonFeedback()
    for button in ["G4", "G5", "G6", "G7", "G8", "G9", "tiltL", "tiltR"] {
        precondition(click.button(button, down: true, at: 0, source: .receiver).map { $0.1 } == [true])
        precondition(click.button(button, down: true, at: 0.01, source: .window).isEmpty)
        precondition(click.button(button, down: true, at: 0.015, source: .hid).isEmpty)
        if button.hasPrefix("tilt") {
            precondition(click.pulse(button, at: 0.018).isEmpty)
        }
        precondition(click.button(button, down: false, at: 0.019, source: .receiver).isEmpty)
        precondition(click.button(button, down: false, at: 0.02, source: .window).isEmpty)
        precondition(click.button(button, down: true, at: 0.022, source: .hid).isEmpty)
        precondition(click.needsTimer && click.expire(at: 0.13).isEmpty)
        precondition(click.expire(at: 0.18) == [button] && !click.needsTimer)
    }
    checkWindowButtons()
    print("PASS default enhancement, manual pause, permissions, sleep, conflict and three-source button feedback")
}

private func checkWindowButtons() {
    // Pass local fixture objects directly, never post them to the system.
    let probe = ButtonProbe()
    var detected = [String]()
    probe.onButton = { key, down in if down { detected.append(key) } }
    for n in [3, 4] {
        guard let button = CGMouseButton(rawValue: UInt32(n)),
            let cg = CGEvent(
                mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero, mouseButton: button),
            let event = NSEvent(cgEvent: cg)
        else { preconditionFailure("Could not create local side-button fixture") }
        probe.receive(event)
        probe.receive(event)
        probe.receivePhysical("G\(n+1)", down: true)
        probe.receivePhysical("G\(n+1)", down: false)
    }
    precondition(detected == ["G4", "G5"])
    probe.stop()
    print("PASS foreground side buttons, responder deduplication and simultaneous receiver feedback")
}
