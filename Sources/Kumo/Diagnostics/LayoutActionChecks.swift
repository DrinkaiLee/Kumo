import AtlasHardware
import Cocoa

/// Pure layout and preset checks. The receivers, app paths and Quartz wheel
/// events are fixtures. No system settings, input taps or hardware are used.
func checkLayoutActions() {
    func receiver(_ model: String, product: Int) -> DetectedMouse {
        DeviceDiscovery.identify(
            id: String(product), vendorID: 0x046D, productID: product,
            product: "USB Receiver", transport: "USB", buttons: 16,
            pairedName: model)
    }
    let large = receiver("G502 X LIGHTSPEED", product: 0xC547)
    let compact = receiver("G304 LIGHTSPEED", product: 0xC53F)
    precondition(large.isG502X && compact.isG304)
    let basic: [String: UInt16] = [
        "G1": 0, "G2": 1, "G3": 2, "G4": 3, "G5": 4, "G6": 106,
        "up": 100, "down": 101,
    ]
    let extended = basic.merging(["G7": 107, "G8": 108, "G9": 109, "tiltL": 102, "tiltR": 103]) { _, _ in
        preconditionFailure("Duplicate layout key")
    }
    func exercise(_ mouse: DetectedMouse, expected: [String: UInt16], switches: Set<String>) {
        let groups = Layout.groups(for: mouse, extra: false) + Layout.groups(for: mouse, extra: true)
        let controls = groups.flatMap(\.rows)
        let editable = controls.filter(\.programmable)
        let mechanical = controls.filter { !$0.programmable }
        precondition(editable.count == expected.count)
        precondition(Set(editable.map(\.id)) == Set(expected.keys))
        precondition(Set(editable.compactMap(\.inputCode)).count == expected.count)
        precondition(Set(mechanical.map(\.id)) == switches && mechanical.count == switches.count)
        precondition(mechanical.allSatisfy { $0.inputCode == nil && $0.trigger == nil })

        let profile = DevicePreset()
        var assignments = [String: UUID]()
        for control in editable {
            guard let trigger = control.trigger else { preconditionFailure("Missing trigger for \(control.id)") }
            precondition(trigger.type == .mouse && trigger.modifiers == 0 && trigger.deviceFilter == nil)
            precondition(control.inputCode == expected[control.id] && trigger.code == control.inputCode)
            let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "copy")
            profile.assign(binding, to: [control], scope: nil, mouse: mouse)
            assignments[control.id] = binding.id
        }
        precondition(profile.bindings.count == expected.count)
        let original = profile.bindings
        for key in mechanical {
            profile.assign(original.first, to: [key], scope: nil, mouse: mouse)
            profile.assign(nil, to: [key], scope: nil, mouse: mouse)
            precondition(profile.binding(key, scope: nil, mouse: mouse) == nil)
        }
        // Wrong trigger, wrong scope or an ambiguous multi-key edit must be inert.
        profile.assign(original.first, to: [editable[1]], scope: nil, mouse: mouse)
        profile.assign(original.first, to: editable, scope: nil, mouse: mouse)
        profile.assign(nil, to: editable, scope: "/Missing.app", mouse: mouse)
        precondition(profile.bindings.map(\.id) == original.map(\.id))

        let saved = DevicePreset.clone(profile)!
        for key in editable {
            precondition(saved.binding(key, scope: nil, mouse: mouse)?.id == assignments[key.id])
            saved.assign(nil, to: [key], scope: nil, mouse: mouse)
            precondition(saved.binding(key, scope: nil, mouse: mouse) == nil)
            precondition(Set(saved.bindings.map(\.id)) == Set(assignments.filter { $0.key != key.id }.values))
            saved.assign(profile.binding(key, scope: nil, mouse: mouse), to: [key], scope: nil, mouse: mouse)
        }
    }
    exercise(large, expected: extended, switches: ["mode", "power"])
    exercise(compact, expected: basic, switches: ["power"])

    let profile = DevicePreset()
    let side = Layout.lookup("G4")!
    let other = Layout.lookup("G5")!
    let sideCode = side.inputCode!
    func binding(
        _ name: String, type: EventType = .mouse, flags: CGEventFlags = [],
        product: Int? = nil
    ) -> ButtonBinding {
        let condition = product.map { DeviceFilter(vendorId: 0x046D, productId: UInt16($0)) }
        let trigger = RecordedEvent(
            type: type, code: sideCode, modifiers: UInt(flags.rawValue), deviceFilter: condition)
        return ButtonBinding(triggerEvent: trigger, systemShortcutName: name)
    }
    let chord = binding("undo", flags: .maskShift)
    let keyboard = binding("find", type: .keyboard)
    let otherMouse = binding("cut", product: compact.productID)
    let adjacent = ButtonBinding(triggerEvent: other.trigger!, systemShortcutName: "redo")
    let protected = [chord, keyboard, otherMouse, adjacent]
    let filtered = binding("paste", product: large.productID)
    profile.bindings = protected + [binding("copy"), filtered]
    precondition(profile.binding(side, scope: nil, mouse: large)?.id == filtered.id)
    precondition(profile.binding(side, scope: nil, mouse: compact)?.id == otherMouse.id)
    let replacement = binding("selectAll")
    profile.assign(replacement, to: [side], scope: nil, mouse: large)
    precondition(profile.bindings.map(\.id) == (protected + [replacement]).map(\.id))
    profile.assign(nil, to: [side], scope: nil, mouse: large)
    precondition(profile.bindings.map(\.id) == protected.map(\.id))
    precondition(profile.binding(side, scope: nil, mouse: large) == nil)
    profile.assign(replacement, to: [side], scope: nil, mouse: large)

    let path = "/Applications/LayoutFixture.app"
    let target = Application(path: path)
    let peer = Application(path: "/Applications/UnrelatedFixture.app")
    profile.rules = [target, peer]
    precondition(target.inherit && target.buttons == nil)
    precondition(profile.binding(side, scope: path, mouse: large)?.id == replacement.id)
    let local = binding("bold")
    profile.assign(local, to: [side], scope: path, mouse: large)
    precondition(target.inherit && target.buttons != nil && peer.buttons == nil)
    precondition(profile.effective(path) === profile.scroll)
    precondition(profile.actions(path).map(\.id) == (protected + [local]).map(\.id))
    precondition(profile.actions(peer.path).map(\.id) == profile.bindings.map(\.id))
    let restored = DevicePreset.clone(profile)!
    precondition(restored.binding(side, scope: path, mouse: large)?.id == local.id)
    precondition(restored.binding(side, scope: nil, mouse: large)?.id == replacement.id)
    restored.assign(nil, to: [side], scope: path, mouse: large)
    precondition(restored.actions(path).map(\.id) == protected.map(\.id))
    precondition(restored.binding(side, scope: path, mouse: large) == nil)
    precondition(restored.binding(side, scope: peer.path, mouse: large)?.id == replacement.id)

    // Disabled legacy hints must not reintroduce a per-device WPS off switch.
    var legacy = InputSettings()
    legacy.wps = false
    legacy.speed = 2.25
    let imported = DevicePreset.imported(large, external: nil, legacy: legacy)
    let encoder = JSONEncoder()
    var old = try! JSONSerialization.jsonObject(with: encoder.encode(imported)) as! [String: Any]
    old["wps"] = false
    let data = try! JSONSerialization.data(withJSONObject: old)
    let current = try! JSONDecoder().decode(DevicePreset.self, from: data)
    let encoded = try! JSONSerialization.jsonObject(with: encoder.encode(current)) as! [String: Any]
    precondition(current.scroll.speed == 2.25 && (encoded["wps"] as? Bool) != false)
    let wheel = CGEvent(
        scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
        wheel1: 1, wheel2: 0, wheel3: 0)!
    let wps = "com.kingsoft.wpsoffice.mac"
    wheel.flags = .maskShift
    precondition(ScrollPoster.needsShiftWheel(wheel, target: wps, simTrackpad: false))
    precondition(!ScrollPoster.needsShiftWheel(wheel, target: "fixture.other", simTrackpad: false))
    wheel.flags = .maskControl
    precondition(ScrollCore().prepareWPSZoom(ScrollEvent(with: wheel), bundleIdentifier: wps))
    print(
        "PASS 13 G502 X and 8 G304 actions, mechanical switches, scoped resets, device filters and legacy WPS settings")
}

/// A click may leave an editing target in the footer, never a painted row.
func checkLayoutFeedbackAndEditor() {
    let suite = "Kumo.LayoutChecks." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let devices = LaunchOptions.sampleDevices()
    let state = AtlasState()
    let input = state.input
    input.preparePreview(defaults: defaults)
    state.apply([])
    precondition(state.device == nil && state.devices.isEmpty && state.linkName == "未连接")
    state.showModel("g304")
    precondition(state.canEdit && !state.canTest && !state.supportsReceiverStatus)
    precondition(state.device == nil && state.devices.isEmpty && state.linkName == "机型预览")
    state.showModel("g502")
    precondition(state.preview == "g502" && state.lastResolution == nil && state.lastProfile == nil)
    state.showModel(nil)
    precondition(input.device == nil && !state.canEdit && !state.canTest && state.preview == nil)
    state.apply(devices)
    precondition(state.lastResolution == nil && state.lastProfile == nil)
    print("PASS optional editor models never imply connected hardware or simulated DPI")
    precondition(MouseLibrary.userDirectory(preview: true) != MouseLibrary.userDirectory(preview: false))
    state.openSettings(.mouse)
    input.value(\.enabled).wrappedValue = false
    input.value(\.allowlist).wrappedValue = true
    state.showModel("g502")
    precondition(state.preview == nil && state.tab == .layout && state.device == devices[1])
    precondition(input.preset.enabled && !input.preset.allowlist)
    state.showModel("g304")
    precondition(state.canTest && state.device == devices[0] && !input.preset.enabled && input.preset.allowlist)
    let settings = ProfileShelf(defaults: defaults, inherited: nil).get(devices[0])
    precondition(!settings.enabled && settings.allowlist && !input.runningSession)
    input.value(\.enabled).wrappedValue = true
    input.value(\.allowlist).wrappedValue = false
    print("PASS editable preview device settings, catalog separation and model switching")
    for mouse in devices {
        state.switchDevice(mouse)
        for key in ["G1", "up", "down", "G5"] {
            state.hover = key
            state.locate(key, fromList: true)
            precondition(state.rowState(key) == .hovered && state.locatedKey == key)
            state.hover = nil
            precondition(state.rowState(key) == .idle && state.focus.isEmpty)
            state.locate(key, fromList: true)
            precondition(state.rowState(key) == .idle && state.focus.isEmpty)
        }
        state.locate("up", fromList: true)
        for hover in ["down", nil, "G3", "up", "power", nil] as [String?] {
            state.hover = hover
            precondition(state.more && state.locatedKey == "up")
            precondition(state.rowState("up") == (hover == "up" ? .hovered : .idle))
            precondition(state.rowState("down") == (hover == "down" ? .hovered : .idle))
            precondition(state.focus == (hover == nil ? [] : [hover == "power" ? "power" : "G3"]))
        }
        state.locate("G1")
        precondition(state.focus.isEmpty && state.rowState("G1") == .idle)
        state.tab = .scroll
        precondition(state.locatedKey == nil)
        state.tab = .layout
        state.testing = true
        state.event("up", true)
        precondition(state.rowState("up") == .pressed && state.rowState("down") == .idle)
        state.event("up", false)
        state.stopTesting()
    }
    print("PASS transient row and model hover, repeated clicks, shared wheel target and test feedback")
    state.switchDevice(devices[0])
    let toggle = input.wheel(\.smooth)
    toggle.wrappedValue = false
    precondition(!input.scroll.smooth)
    toggle.wrappedValue = true
    input.wheel(\.step).wrappedValue = 88
    input.addApps([URL(fileURLWithPath: "/Applications/Fixture.app")])
    input.setRuleMode(0, buttons: false)
    input.restoreScrollParameters()
    precondition(input.scroll.step == 88)
    input.setRuleMode(1, buttons: false)
    input.wheel(\.reverse).wrappedValue = false
    input.wheel(\.speed).wrappedValue = 3.55
    input.restoreScrollParameters()
    precondition(input.scroll.speed == OPTIONS_SCROLL_DEFAULT().speed && !input.scroll.reverse)
    precondition(input.scroll.step == OPTIONS_SCROLL_DEFAULT().step && input.preset.scroll.step == 88)
    input.removeApp()
    precondition(input.scope == nil && input.preset.rules.isEmpty && input.scroll.smooth)
    input.restoreScrollParameters()
    print("PASS scroll switches, application scopes and isolated parameter reset")
    let up = state.control("up")!
    let down = state.control("down")!
    let g5 = state.control("G5")!
    input.customize(up)
    let original = input.editor!
    let draft = AtlasBindingsDraft(trigger: original.trigger, existing: original.saved)
    draft.selected = "copy"
    let copy = draft.committedBinding()!
    input.commit(copy, for: original)
    precondition(input.editor == nil && input.binding(up)?.id == copy.id && input.binding(down) == nil)
    input.customize(down)
    let next = input.editor!
    let paste = ButtonBinding(triggerEvent: next.trigger, systemShortcutName: "paste")
    input.commit(paste, for: next)
    input.customize(g5)
    let old = input.editor!
    state.switchDevice(devices[1])
    precondition(input.editor == nil && input.binding(up) == nil && input.binding(down) == nil)
    input.commit(ButtonBinding(triggerEvent: old.trigger, systemShortcutName: "copy"), for: old)
    precondition(input.binding(g5)?.systemShortcutName != "copy")
    state.switchDevice(devices[0])
    precondition(input.binding(up)?.id == copy.id && input.binding(down)?.id == paste.id)
    let reopened = InputController()
    reopened.preparePreview(defaults: defaults)
    reopened.select(devices[0], available: devices)
    precondition(reopened.binding(up)?.id == copy.id && reopened.binding(down)?.id == paste.id)
    reopened.restore([up])
    let restored = ProfileShelf(defaults: defaults, inherited: nil).get(devices[0])
    precondition(restored.binding(up, scope: nil, mouse: devices[0]) == nil)
    precondition(restored.binding(down, scope: nil, mouse: devices[0])?.id == paste.id)
    let snapshot = InputController()
    snapshot.select(devices[0], available: devices)
    precondition(snapshot.binding(down) == nil && !snapshot.editingPreview)
    print("PASS editable preview save, reload, single reset, stale draft rejection and profile isolation")
}
