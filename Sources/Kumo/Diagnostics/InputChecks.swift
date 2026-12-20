import AtlasHardware
import Cocoa

/// These checks use fake devices and an isolated preferences domain. No event
/// tap, device handle, application launch or shortcut dispatch is required.
func checkInputSettings() {
    func receiver(_ id: String, _ pid: Int, _ model: String) -> DetectedMouse {
        DeviceDiscovery.identify(
            id: id, vendorID: 0x046D, productID: pid, product: "USB Receiver",
            transport: "USB", buttons: 16, pairedName: model)
    }
    let compact = receiver("100000001", 0xC53F, "G304 LIGHTSPEED")
    let large = receiver("100000002", 0xC547, "G502 X LIGHTSPEED")
    let replugged = receiver("100000003", 0xC53F, "G304 LIGHTSPEED")
    precondition(compact.isG304 && large.isG502X && compact.profileID != large.profileID)
    precondition(compact.id != replugged.id && compact.profileID == replugged.profileID)
    checkProfileStorage(compact, large, replugged)
    checkProfileMigration(compact)
    let standard = DevicePreset.fresh(for: compact)
    let controller = InputDevice(vendorId: 0x046D, productId: 0xc53F, name: compact.name)
    let other = InputDevice(vendorId: 0x046D, productId: 0xc547, name: large.name)
    let code = LogiCIDDirectory.toMosCode(0x00c3)
    let trigger = RecordedEvent(
        type: .mouse, code: code, modifiers: 0, deviceFilter: DeviceFilter(vendorId: 0x046D, productId: 0xc53F))
    standard.bindings.append(ButtonBinding(triggerEvent: trigger, systemShortcutName: "copy"))
    precondition(standard.hardwareCodes(for: controller, app: nil) == [code])
    precondition(standard.hardwareCodes(for: other, app: nil).isEmpty)
    standard.enabled = false
    precondition(standard.hardwareCodes(for: controller, app: nil).isEmpty)
    checkZoomSteps()
    print("PASS isolated device presets, reconnect, migration, app rules, custom buttons and WPS zoom steps")
}

private func checkProfileStorage(_ compact: DetectedMouse, _ large: DetectedMouse, _ replugged: DetectedMouse) {
    let domain = "local.mouseatlas.check." + UUID().uuidString
    guard let store = UserDefaults(suiteName: domain) else { preconditionFailure("Unable to create test domain") }
    defer { store.removePersistentDomain(forName: domain) }
    let path = "/Applications/AtlasFixture.app"
    let external: [String: Any] = [
        "speed": 1.75, "allowlist": true, "applications": try! JSONEncoder().encode([Application(path: path)]),
    ]
    let shelf = ProfileShelf(defaults: store, inherited: external)
    let first = shelf.get(compact)
    let second = shelf.get(large)
    precondition(first !== second && first.scroll !== second.scroll)
    precondition(first.bindings.map { $0.triggerEvent.code } == [3, 4])
    precondition(first.bindings.map { PreferenceBridge.action($0.systemShortcutName) } == ["back", "forward"])

    for preset in [first, second] {
        precondition(preset.rules.isEmpty && preset.bypass.isEmpty && !preset.allowlist)
        precondition(preset.scroll.speed == 1.75 && preset.permits(nil, nil))
    }
    let manual = DevicePreset.imported(compact, external: external, legacy: nil)
    precondition(manual.allowlist && manual.rule(path) != nil)
    let rule = Application(path: path)
    first.scroll.speed = 1.5
    second.scroll.speed = 4
    first.rules = [rule]
    rule.scroll.speed = 3
    precondition(first.effective(path) === first.scroll && first.actions(path).count == 2)
    rule.inherit = false
    precondition(first.effective(path) === rule.scroll && first.effective(nil) === first.scroll)
    precondition(first.actions(path).count == 2)
    first.setActions([], path)
    precondition(first.actions(path).isEmpty && first.actions(nil).count == 2)
    rule.buttons = nil
    precondition(first.actions(path).count == 2)
    let binding = DevicePreset.keyboard(ShortcutSpec.named("reopenTab")!, button: 2)
    first.setActions([binding], path)
    rule.inherit = true
    precondition(first.effective(path) === first.scroll && first.actions(path).first?.id == binding.id)
    rule.inherit = false
    precondition(first.permits(nil, nil))
    first.allowlist = true
    precondition(!first.permits(nil, nil) && first.permits(rule, nil))
    first.bypass.insert(path)
    precondition(!first.permits(rule, nil))
    second.enabled = false
    precondition(!second.permits(nil, nil) && second.rule(path) == nil)
    shelf.save(first, device: compact)
    shelf.save(second, device: large)
    precondition(!shelf.failure && shelf.get(replugged) === first)

    // A saved local rule takes precedence even when a different external list is available.
    let reopened = ProfileShelf(defaults: store, inherited: external)
    let a = reopened.get(replugged, persist: false)
    let b = reopened.get(large, persist: false)
    precondition(!reopened.failure && a !== first && a.scroll.speed == 1.5 && a.effective(path).speed == 3)
    precondition(a.allowlist && a.bypass.contains(path) && a.actions(path).map { $0.id } == [binding.id])
    precondition(!b.enabled && b.scroll.speed == 4 && b.rules.isEmpty && !b.allowlist && b.bypass.isEmpty)
    let copy = DevicePreset.clone(a)!
    copy.rule(path)?.scroll.speed = 5
    copy.setActions([], path)
    precondition(a.effective(path).speed == 3 && a.actions(path).count == 1)
}

private func checkProfileMigration(_ mouse: DetectedMouse) {
    var legacy = InputSettings()
    legacy.dash = "shift"
    legacy.duration = .nan
    legacy.sanitize()
    precondition(legacy.toggle == "shift" && legacy.dash == "off" && legacy.duration.isFinite)
    legacy.middle = "reopenTab"
    legacy.back = "copy"
    legacy.forward = "native"
    legacy.block = "control"
    legacy.speed = 2.25
    legacy.wps = false
    let encoder = JSONEncoder()
    let restored = try! JSONDecoder().decode(InputSettings.self, from: encoder.encode(legacy))
    let path = "/Applications/AtlasFixture.app"
    let rule = Application(path: path)
    rule.scroll.durationBeforeSimTrackpadLock = 2.5
    let target = OpenTargetPayload(path: path, bundleID: "local.mouseatlas.fixture", arguments: "", kind: .application)
    let open = ButtonBinding(
        triggerEvent: RecordedEvent(type: .mouse, code: 4, modifiers: 0, deviceFilter: nil),
        openTarget: target)
    let modified = ButtonBinding(
        triggerEvent: RecordedEvent(
            type: .mouse, code: 3,
            modifiers: NSEvent.ModifierFlags.shift.rawValue, deviceFilter: nil), systemShortcutName: "paste")
    let back = DevicePreset.keyboard(ShortcutSpec.named("back")!, button: 3)
    let external: [String: Any] = [
        "optionsExist": true, "speed": 3.75, "scrollScreenFrameClock": true, "allowlist": true,
        "toggle": 60, "dash": try! encoder.encode(ScrollHotkey(type: .mouse, code: 7)),
        "applications": try! encoder.encode([rule, rule, Application(path: "")]),
        "buttonBindings": try! encoder.encode([modified, back, open]),
    ]
    let base = DevicePreset.imported(mouse, external: external, legacy: nil)
    precondition(base.scroll.speed == 3.75 && base.scroll.block == nil && base.bindings.count == 3)
    let migrated = DevicePreset.imported(mouse, external: external, legacy: restored)
    precondition(migrated.frameSync && migrated.allowlist && migrated.scroll.speed == 2.25)
    precondition(migrated.scroll.toggle?.code == 60 && migrated.scroll.block?.code == 59)
    precondition(migrated.scroll.dash?.type == .mouse && migrated.scroll.dash?.code == 7)
    precondition(migrated.rules.count == 1 && migrated.rule(path)?.scroll.duration == 2.5)
    precondition(migrated.rule(path)?.scroll.durationBeforeSimTrackpadLock == nil)
    let bindings = migrated.bindings
    precondition(bindings.count == 4 && bindings.first { $0.id == open.id }?.openTarget == target)
    precondition(
        bindings.first { $0.id == modified.id }?.triggerEvent.modifiers == NSEvent.ModifierFlags.shift.rawValue)
    let plain = bindings.filter { $0.triggerEvent.modifiers == 0 && $0.openTarget == nil }
    precondition(
        plain.contains { $0.triggerEvent.code == 2 && PreferenceBridge.action($0.systemShortcutName) == "reopenTab" })
    precondition(
        plain.contains { $0.triggerEvent.code == 3 && PreferenceBridge.action($0.systemShortcutName) == "copy" })
}

private func checkZoomSteps() {
    var zoom = WPSZoomSteps()
    precondition(!zoom.hasMore && zoom.take() == 0)
    zoom.begin(points: 200)
    precondition((0..<4).map { _ in zoom.take() } == [50, 50, 50, 50] && !zoom.hasMore)
    zoom.begin(points: -200)
    let first = zoom.take()
    zoom.begin(points: -250)
    let rest = (0..<4).map { _ in zoom.take() }
    precondition(first + rest.reduce(0, +) == -450 && rest.allSatisfy { $0 < 0 } && !zoom.hasMore)
    zoom.begin(points: 250)
    precondition(zoom.take() > 0)
    zoom.begin(points: -100)
    let reversed = (0..<4).map { _ in zoom.take() }
    precondition(reversed.allSatisfy { $0 < 0 } && reversed.reduce(0, +) == -100 && !zoom.hasMore)
}
