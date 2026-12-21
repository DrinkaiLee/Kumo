import AppKit

/// Main run loop only. No text or unbound keystrokes are retained. A key-up
/// belongs to the action that consumed its down, even after a focus change.
final class KeyboardRouter {
    typealias Execute = (ResolvedAction, InputPhase, UUID?) -> ActionExecutionResult
    private let execute: Execute
    private struct Press: Hashable {
        let code: UInt16
        let sender: Int64
    }
    private struct Held {
        let action: ResolvedAction
        let session: UUID?
    }
    private var held: [Press: Held] = [:]
    private var candidate: (key: Press, time: UInt64)?
    private var rules: [UInt16: ResolvedAction] = [:]
    var empty: Bool { rules.isEmpty }
    private static let senderField = CGEventField(rawValue: 87)
    private(set) var mask: CGEventMask = 0

    init(
        execute: @escaping Execute = { action, phase, session in
            ShortcutExecutor.shared.execute(action: action, phase: phase, mouseSessionID: session, inputModifiers: [])
        }
    ) {
        self.execute = execute
    }

    func configure(_ bindings: some Sequence<ButtonBinding>) {
        candidate = nil
        rules.removeAll(keepingCapacity: true)
        for var binding in bindings where binding.isEnabled && binding.triggerEvent.type == .keyboard {
            binding.prepareCustomCache()
            let name = binding.systemShortcutName
            guard let action = ShortcutExecutor.shared.resolveAction(named: name, binding: binding),
                action.canPulse
            else { continue }
            rules[binding.triggerEvent.code] = action
        }
        // Only modifier tap detection needs to observe pointer gestures.
        var events: [CGEventType] = [.keyDown, .keyUp]
        let modifiers = !KeyCode.modifierKeys.isDisjoint(with: rules.keys)
        if modifiers || rules[57] != nil { events.append(.flagsChanged) }
        if modifiers { events += [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel] }
        mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    }

    func releaseAll() {
        candidate = nil
        let active = held
        held.removeAll()
        for press in active.values { end(press) }
    }

    private func end(_ press: Held) {
        if press.action.executionMode == .stateful {
            _ = execute(press.action, .up, press.session)
        }
    }

    func consume(_ type: CGEventType, _ event: CGEvent, suspended: @autoclosure () -> Bool = false) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            releaseAll()
            return false
        }
        guard !AtlasEventGate.isSynthetic(event) else { return false }
        guard type == .keyDown || type == .keyUp || type == .flagsChanged else {
            candidate = nil
            return false
        }
        let code = event.keyCode
        let sender = Self.senderField.map { event.getIntegerValueField($0) } ?? 0
        let key = Press(code: code, sender: sender)
        let tap = candidate
        candidate = nil
        if type == .keyUp {
            guard let press = held.removeValue(forKey: key) else { return false }
            end(press)
            return true
        }
        if type == .keyDown, let previous = held[key] {
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return true }
            // A fresh press following a lost release (e.g. device unplug).
            held[key] = nil
            end(previous)
        }
        guard let action = rules[code], !suspended() else { return false }
        if type == .flagsChanged {
            // Keep native chords, mouse gestures and lock state. Only a short
            // unaccompanied modifier tap fires when the modifier is released.
            if code == 57 {
                guard !event.hasModifiers else { return false }
            } else {
                guard let mask = KeyCode.keyCodeToMask[code] else { return false }
                if event.flags.contains(mask) {
                    if event.flags.rawValue & KeyCode.modifiersMask == mask.rawValue {
                        candidate = (key, event.timestamp)
                    }
                    return false
                }
                guard !event.hasModifiers, let tap, tap.key == key, event.timestamp >= tap.time,
                    event.timestamp - tap.time <= 400_000_000
                else { return false }
            }
            let result = execute(action, .down, nil)
            if result.started(action) { end(Held(action: action, session: result.mouseSessionID)) }
            return false
        }
        guard !event.hasModifiers, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return false }
        let result = execute(action, .down, nil)
        guard result.started(action) else { return false }
        held[key] = Held(action: action, session: result.mouseSessionID)
        return true
    }
}
