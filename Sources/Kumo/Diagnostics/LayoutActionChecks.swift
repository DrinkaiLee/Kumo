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
