import Cocoa

extension ResolvedAction {
    /// A stale or unsupported binding must never turn off a physical button.
    var canHandlePointerTrigger: Bool {
        switch self {
        case .systemShortcut(let name): return SystemShortcut.getShortcut(named: name)?.isAvailable == true
        case .logiAction: return false  // A HID++ action requires its owning hardware session.
        case .customMouseButton(let number, _): return number < 64
        case .customKey(let code, _): return code < 0xFFFC
        case .mouseButton, .mosScroll, .openTarget: return true
        }
    }

    var canPulseForWheel: Bool {
        guard canHandlePointerTrigger else { return false }
        switch self {
        case .mosScroll: return false
        case .customKey(let code, _): return !KeyCode.modifierKeys.contains(code)
        default: return true
        }
    }
}

/// A discrete wheel event has no matching button-up. Each bound axis fires
/// once and completes its own action. The other axis can still scroll normally.
enum AtlasWheelDirection: UInt16, CaseIterable {
    case up = 100, down = 101, left = 102, right = 103

    static func effectiveGroup(for application: Application?) -> OPTIONS_BUTTONS_DEFAULT {
        application?.buttons ?? AtlasEventGate.baseButtons ?? Options.shared.buttons
    }

    /// Called only after device and target admission, before direction reversal,
    /// shifting, phase simulation, WPS compatibility and smooth interpolation.
    static func consume(_ wheel: ScrollEvent, in group: OPTIONS_BUTTONS_DEFAULT,
                        scrollRoleHeld: Bool, inverted: Bool? = nil,
                        processor: InputProcessor = .shared) -> Bool {
        let event = wheel.event
        guard event.type == .scrollWheel,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0,
              !AtlasEventGate.isSynthetic(event),
              ButtonUtils.shared.hasWheelBindings(in: group) else { return false }

        let flags = event.flags
        let mask = KeyCode.modifiersMask | CGEventFlags.maskSecondaryFn.rawValue
        let modifiers = flags.rawValue & mask
        // Keep a held side button's scroll role and keyboard wheel shortcuts.
        // Only a deliberately assigned matching chord overrides a modifier.
        guard !scrollRoleHeld || modifiers != 0 else { return false }
        let natural = inverted ?? NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? false
        let device = AtlasEventGate.deviceForButton?(event)
        func apply(_ direction: Self) -> Bool {
            let input = InputEvent(type: .mouse, code: direction.rawValue, modifiers: flags, phase: .down,
                                   source: .cgEvent(event), device: device)
            guard let binding = ButtonUtils.shared.getBestMatchingBinding(for: input, in: group, where: {
                UInt64($0.triggerEvent.modifiers) & mask == modifiers
            }), let action = ShortcutExecutor.shared.resolveAction(named: binding.systemShortcutName, binding: binding),
                  action.canPulseForWheel else { return false }
            return processor.pulse(action, modifiers: flags)
        }

        var consumed = false
        let y = wheel.Y.usableValue
        let x = wheel.X.usableValue
        if y != 0, apply((y > 0) != natural ? .up : .down) {
            ScrollEvent.clearY(wheel)
            consumed = true
        }
        if x != 0, apply((x > 0) != natural ? .left : .right) {
            ScrollEvent.clearX(wheel)
            consumed = true
        }
        return consumed
    }
}
