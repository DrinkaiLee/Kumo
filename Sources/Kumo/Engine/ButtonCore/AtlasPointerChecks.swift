import Cocoa

/// Exercises in-memory events and an isolated action sink. No device is opened,
/// no tap is installed and the sink cannot post any input or launch targets.
enum AtlasPointerChecks {
    static func run() {
        let previousButtons = Options.shared.buttons
        let previousBase = AtlasEventGate.baseButtons
        let previousGate = AtlasEventGate.route
        let previousDevice = AtlasEventGate.deviceForButton
        let previousSuppression = AtlasEventGate.suppressOnboard
        defer {
            Options.shared.buttons = previousButtons
            AtlasEventGate.baseButtons = previousBase
            AtlasEventGate.route = previousGate
            AtlasEventGate.deviceForButton = previousDevice
            AtlasEventGate.suppressOnboard = previousSuppression
        }
        let mouse = InputDevice(vendorId: 0x046D, productId: 0xc539, name: "Test mouse")
        AtlasEventGate.deviceForButton = { _ in mouse }
        let buttons = OPTIONS_BUTTONS_DEFAULT()
        Options.shared.buttons = buttons
        AtlasEventGate.baseButtons = buttons
        var admitted = true
        AtlasEventGate.route = { _ in admitted ? .enhanced : .native }
        var output = [String]()
        let held = UUID()
        let processor = InputProcessor { action, phase, session, _ in
            switch action {
            case .mouseButton(.right):
                if phase == .down {
                    output.append("press")
                    return ActionExecutionResult(mouseSessionID: held)
                }
                precondition(session == held)
                output.append("release")
            case .systemShortcut(let name):
                precondition(phase == .down)
                output.append(name)
            default: preconditionFailure("Unexpected action")
            }
            return .none
        }

        func binding(_ code: UInt16, _ action: String, flags: CGEventFlags = []) -> ButtonBinding {
            let trigger = RecordedEvent(type: .mouse, code: code, modifiers: UInt(flags.rawValue), deviceFilter: nil)
            return ButtonBinding(triggerEvent: trigger, systemShortcutName: action)
        }
        func click(_ type: CGEventType, _ number: Int64, synthetic: Bool = false) -> CGEvent {
            let right = type == .rightMouseDown || type == .rightMouseUp || type == .rightMouseDragged
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero,
                                mouseButton: right ? .right : .left)!
            event.flags = []
            event.setIntegerValueField(.mouseEventNumber, value: number)
            if synthetic { event.setIntegerValueField(.eventSourceUserData, value: MosEventMarker.syntheticCustom) }
            return event
        }
        func passes(_ event: CGEvent) -> Bool {
            ButtonCore.filter(event.type, event: event, processor: processor) != nil
        }

        var keyboardEdges = [CGEventType]()
        AtlasEventGate.suppressOnboard = { event in
            keyboardEdges.append(event.type)
            return true
        }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: down)!
            precondition(!passes(event))
            event.setIntegerValueField(.eventSourceUserData, value: MosEventMarker.syntheticCustom)
            precondition(passes(event))
        }
        precondition(keyboardEdges == [.keyDown, .keyUp])
        AtlasEventGate.suppressOnboard = nil

        for type in [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp,
                     .rightMouseDown, .rightMouseDragged, .rightMouseUp] {
            let event = click(type, 1)
            precondition(passes(event) && event.type == type)
        }
        buttons.binding = [binding(0, "mouseLeftClick"), binding(1, "unknown")]
        precondition(passes(click(.leftMouseDown, 2)) && passes(click(.leftMouseUp, 2)))
        precondition(passes(click(.rightMouseDown, 3)) && passes(click(.rightMouseUp, 3)))
        buttons.binding = [binding(0, "mouseRightClick"), binding(1, "copy")]
        precondition(passes(click(.leftMouseDown, 4, synthetic: true)))
        precondition(passes(click(.rightMouseDown, 5, synthetic: true)))
        admitted = false
        precondition(passes(click(.leftMouseDown, 6)))
        admitted = true
        precondition(passes(click(.leftMouseUp, 6)) && output.isEmpty)
        let recovery = click(.leftMouseDown, 27)
        recovery.flags = [.maskAlternate, .maskShift]
        precondition(passes(recovery) && passes(click(.leftMouseUp, 27)) && output.isEmpty)
        precondition(!passes(click(.leftMouseDown, 7)))
        let other = InputDevice(vendorId: 0x046D, productId: 0xc52b, name: "Other test mouse")
        AtlasEventGate.deviceForButton = { _ in other }
        precondition(passes(click(.leftMouseUp, 7)))
        AtlasEventGate.deviceForButton = { _ in mouse }
        let motion = click(.leftMouseDragged, 7)
        precondition(passes(motion) && motion.type == .mouseMoved)
        let unrelated = click(.leftMouseDragged, 8)
        precondition(passes(unrelated) && unrelated.type == .leftMouseDragged)
        precondition(passes(click(.leftMouseUp, 8)))
        admitted = false
        precondition(!passes(click(.leftMouseUp, 7)))
        precondition(passes(click(.leftMouseUp, 7)))
        precondition(output == ["press", "release"])
        admitted = true
        precondition(!passes(click(.rightMouseDown, 9)))
        AtlasEventGate.deviceForButton = { _ in other }
        precondition(passes(click(.rightMouseUp, 9)))
        AtlasEventGate.deviceForButton = { _ in mouse }
        buttons.binding = []
        precondition(!passes(click(.rightMouseUp, 9)))
        precondition(output.last == "copy")
        output.removeAll()
        // A new down repairs a missing up but cannot consume the new native press.
        buttons.binding = [binding(0, "mouseRightClick")]
        precondition(!passes(click(.leftMouseDown, 10)))
        buttons.binding = []
        precondition(passes(click(.leftMouseDown, 11)) && passes(click(.leftMouseUp, 11)))
        precondition(output == ["press", "release"])
        output.removeAll()

        func wheel(_ y: Int32, _ x: Int32, flags: CGEventFlags = []) -> ScrollEvent {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                wheel1: y, wheel2: x, wheel3: 0)!
            event.flags = flags
            return ScrollEvent(with: event)
        }
        func consume(_ event: ScrollEvent, inverted: Bool = false, role: Bool = false) -> Bool {
            AtlasWheelDirection.consume(event, in: buttons, scrollRoleHeld: role, inverted: inverted,
                                        processor: processor)
        }
        buttons.binding = [binding(100, "copy"), binding(101, "paste"),
                           binding(102, "undo"), binding(103, "redo")]
        precondition(consume(wheel(1, 0)) && consume(wheel(-1, 0)))
        precondition(consume(wheel(0, 1)) && consume(wheel(0, -1)))
        precondition(consume(wheel(1, 1), inverted: true))
        precondition(output == ["copy", "paste", "undo", "redo", "paste", "redo"])
        output.removeAll()
        for flag in [CGEventFlags.maskControl, .maskCommand, .maskShift, .maskAlternate] {
            precondition(!consume(wheel(1, 0, flags: flag)))
        }
        precondition(!consume(wheel(1, 0), role: true))
        let fake = wheel(1, 0)
        ScrollUtils.shared.markSyntheticSmoothEvent(fake.event)
        precondition(!consume(fake))
        let momentum = wheel(0, -1)
        momentum.event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1)
        precondition(!consume(momentum) && output.isEmpty)

        buttons.binding = [binding(100, "mouseRightClick"), binding(100, "find", flags: .maskShift)]
        let mixed = wheel(1, -2)
        let x = mixed.X.usableValue
        precondition(consume(mixed))
        let residual = ScrollEvent(with: mixed.event)
        precondition(residual.Y.usableValue == 0 && residual.X.usableValue == x && x != 0)
        precondition(output == ["press", "release"])
        precondition(consume(wheel(1, 0, flags: .maskShift), role: true) && output.last == "find")
        precondition(!consume(wheel(-1, 0)))
        let target = Application(path: "/Applications/Test.app")
        target.buttons = OPTIONS_BUTTONS_DEFAULT()
        precondition(AtlasWheelDirection.effectiveGroup(for: target) === target.buttons)
        target.buttons = nil
        precondition(AtlasWheelDirection.effectiveGroup(for: target) === buttons)
        // A failed synthetic press must leave the real click and wheel usable.
        let failed = InputProcessor { _, phase, _, _ in
            precondition(phase == .down)
            return .none
        }
        buttons.binding = [binding(0, "mouseRightClick"), binding(100, "mouseRightClick")]
        for type in [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let input = click(type, 31)
            precondition(ButtonCore.filter(type, event: input, processor: failed) != nil && input.type == type)
        }
        let original = wheel(1, 0)
        precondition(!AtlasWheelDirection.consume(original, in: buttons, scrollRoleHeld: false,
                                                  inverted: false, processor: failed))
        precondition(original.Y.usableValue > 0 && original.event.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 1)

        // Separate foreground and background indexes must both notice in-place edits.
        let background = OPTIONS_BUTTONS_DEFAULT()
        let cache = ButtonUtils.shared
        precondition(cache.hasWheelBindings(in: buttons) && !cache.hasWheelBindings(in: background))
        background.binding = [binding(100, "undo")]
        precondition(AtlasWheelDirection.consume(wheel(1, 0), in: background, scrollRoleHeld: false,
                                                inverted: false, processor: processor))
        precondition(output.last == "undo")
        buttons.binding = []
        precondition(!cache.hasWheelBindings(in: buttons) && cache.hasWheelBindings(in: background))
        background.binding = []
        precondition(!cache.hasWheelBindings(in: background))

        let registry = UsageRegistry(sessionProvider: { [] })
        registry.setUsage(source: .buttonBinding, codes: [1006])
        precondition(registry.hasUsage(for: mouse))
        registry.deviceCodes = { $0 == other ? [1007] : [] }
        precondition(!registry.hasUsage(for: mouse) && registry.hasUsage(for: other))
        registry.setUsage(source: .buttonBinding, codes: [])
        registry.deviceCodes = nil
        precondition(!registry.hasUsage(for: other))
        print("PASS primary clicks, drag ownership, paired releases, wheel axes, recovery, binding caches and hardware routing")
    }
}
