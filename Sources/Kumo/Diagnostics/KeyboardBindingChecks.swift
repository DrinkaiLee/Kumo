import AppKit

/// All events stay in memory. Neither an input tap nor a real action is started.
func checkKeyboardBindings() {
    let codes = KeyboardBindingKey.codes
    precondition(Set(codes.keys) == Set(KeyboardLayout.standard.keys.map(\.id)).union(["F16","F17","F18","F19","PadEqual"]))
    precondition(Set(codes.values).count == 109)
    precondition(codes["A"] == 0 && codes["PadEnter"] == 76 && codes["Enter"] == 36)
    precondition(codes["AltRight"] == 61 && codes["MetaLeft"] == 55)
    let name = "local.kumo.binding-check.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let first = KeyboardBindings()
    first.load(defaults, preview: true)
    let key = KeyboardBindingKey("A")!
    first.selection = key
    let edit = AtlasBindingsDraft(trigger: key.trigger, existing: nil)
    edit.page = .keys
    edit.chooseKey(.keyboard, code: key.code)
    precondition(edit.committedBinding() == nil && first.actions.isEmpty)
    edit.chooseKey(.keyboard, code: 8)
    edit.changeModifiers(CGEventFlags.maskCommand.rawValue)
    first.save(edit.committedBinding()!, for: key)
    precondition(first.selection == nil && first.actions.count == 1)
    let reopened = KeyboardBindings()
    reopened.load(defaults, preview: true)
    let saved = reopened.actions["A"]!
    precondition(saved.triggerEvent == key.trigger && saved.systemShortcutName == edit.custom)
    precondition(AtlasBindingsDraft(trigger: key.trigger, existing: saved).custom == edit.custom)
    reopened.save(nil, for: key)
    let reset = KeyboardBindings()
    reset.load(defaults, preview: true)
    precondition(reset.actions.isEmpty)
    print("PASS 104 unique keyboard triggers, same-key guard, shortcut save, reopen and reset")

    var output = [InputPhase]()
    let router = KeyboardRouter { action, phase, _ in
        guard case .customKey(8, CGEventFlags.maskCommand.rawValue) = action else {
            preconditionFailure("Unexpected action")
        }
        output.append(phase)
        return .none
    }
    let shift = KeyboardBindingKey("ShiftRight")!
    let modifier = AtlasBindingsDraft(trigger: shift.trigger, existing: nil)
    modifier.page = .keys
    modifier.custom = edit.custom
    let rules = [saved, modifier.committedBinding()!]
    router.configure([saved])
    let wheelMask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
    precondition(router.mask & wheelMask == 0)
    router.configure(rules)
    precondition(router.mask & wheelMask != 0)
    func event(_ key: KeyboardBindingKey, _ flags: CGEventFlags = []) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key.code, keyDown: true)!
        event.flags = flags
        return event
    }
    let a = event(key)
    precondition(!router.consume(.keyDown, a, suspended: true))
    precondition(!router.consume(.keyDown, event(key, .maskCommand)))
    let loop = event(key)
    loop.setIntegerValueField(.eventSourceUserData, value: MosEventMarker.syntheticCustom)
    precondition(!router.consume(.keyDown, loop) && output.isEmpty)
    precondition(router.consume(.keyDown, a))
    a.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
    precondition(router.consume(.keyDown, a) && output == [.down])
    router.configure([])
    precondition(router.consume(.keyUp, a, suspended: true) && output == [.down, .up])
    precondition(!router.consume(.keyDown, a))
    router.configure(rules)
    output.removeAll()
    let down = event(shift, .maskShift)
    let up = event(shift)
    down.timestamp = 10_000_000
    up.timestamp = 140_000_000
    precondition(!router.consume(.flagsChanged, down))
    precondition(!router.consume(.keyDown, event(key, .maskShift)))
    precondition(!router.consume(.flagsChanged, up) && output.isEmpty)
    precondition(!router.consume(.flagsChanged, down))
    precondition(!router.consume(.scrollWheel, a))
    precondition(!router.consume(.flagsChanged, up) && output.isEmpty)
    precondition(!router.consume(.flagsChanged, down))
    precondition(!router.consume(.flagsChanged, up) && output == [.down, .up])
    output.removeAll()
    precondition(router.consume(.keyDown, event(key)))
    router.releaseAll()
    precondition(output == [.down, .up] && !router.consume(.keyUp, event(key)))
    print("PASS keyboard delivery, modifiers, repeat suppression, synthetic guard, bypass and balanced releases")
}
