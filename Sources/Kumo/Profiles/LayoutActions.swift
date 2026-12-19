import AtlasHardware
import SwiftUI

/// Stable identifiers for physical controls. Keep scroll pulses and firmware
/// buttons outside the 0...63 Quartz range and below the HID++ CID namespace.
extension Control {
    var programmable: Bool { inputCode != nil }
    var trigger: RecordedEvent? {
        guard let code = inputCode else { return nil }
        return RecordedEvent(type: .mouse, code: code, modifiers: 0, deviceFilter: nil)
    }
    func defaultLabel(_ hardware: HardwareCapabilities?) -> String {
        guard let button = hardware?.button(for: id) else { return action }
        if let n = button.mouseButton, Int(inputCode ?? 255) == n, n < 3 { return action }
        if button.keyboardUsage == 0, button.keyboardModifiers == 1 { return "左 Control" }
        return button.description
    }
}

/// A sheet always operates on one device, one rule and one control. A change
/// of device or rule discards the draft before it can change another profile.
struct KeySelection: Identifiable {
    let id = UUID()
    let mouse: String
    let scope: String?
    let control: Control
    let trigger: RecordedEvent
    let saved: ButtonBinding?
}

extension DevicePreset {
    static func matches(_ binding: ButtonBinding, _ code: UInt16, mouse: DetectedMouse) -> Bool {
        let src = binding.triggerEvent
        let key = src.standardMouseAliasTriggerIfAvailable() ?? src
        guard key.type == .mouse, key.modifiers == 0, key.code == code else { return false }
        if let filter = src.deviceFilter {
            let device = InputDevice(
                vendorId: UInt16(clamping: mouse.vendorID), productId: UInt16(clamping: mouse.productID),
                name: mouse.name)
            return filter.matches(device)
        }
        return true
    }
    func binding(_ control: Control, scope: String?, mouse: DetectedMouse) -> ButtonBinding? {
        guard let code = control.inputCode else { return nil }
        let targeted = actions(scope).filter { Self.matches($0, code, mouse: mouse) }
        return targeted.first { $0.isEnabled && $0.triggerEvent.deviceFilter != nil } ?? targeted.first { $0.isEnabled }
            ?? targeted.first
    }
    /// Make a local copy on the first save in an inheriting application.
    /// Resetting does not discard modifier chords, unrelated rules or other keys.
    func assign(_ next: ButtonBinding?, to keys: [Control], scope: String?, mouse: DetectedMouse) {
        let codes = Set(keys.compactMap(\.inputCode))
        guard !codes.isEmpty, scope == nil || rule(scope) != nil else { return }
        if let next {
            guard keys.count == 1, let code = codes.first, Self.matches(next, code, mouse: mouse) else { return }
        }
        var list = actions(scope)
        list.removeAll { entry in codes.contains { Self.matches(entry, $0, mouse: mouse) } }
        if let next { list.append(next) }
        setActions(list, scope)
    }
}
extension InputController {
    func binding(_ key: Control) -> ButtonBinding? {
        guard let device else { return nil }
        return preset.binding(key, scope: scope, mouse: device)
    }
    func customize(_ control: Control) {
        guard let device, !bypass, !testing, let trigger = control.trigger else { return }
        let saved = binding(control)
        editor = KeySelection(mouse: device.id, scope: scope, control: control, trigger: trigger, saved: saved)
    }
    func commit(_ binding: ButtonBinding, for selection: KeySelection) {
        guard editor?.id == selection.id, let device, device.id == selection.mouse, selection.scope == scope,
            !bypass, !testing
        else { return }
        change { $0.assign(binding, to: [selection.control], scope: self.scope, mouse: device) }
        closeEditor()
    }
    func restore(_ controls: [Control]) {
        guard let device, !bypass, !testing else { return }
        closeEditor()
        change { $0.assign(nil, to: controls, scope: self.scope, mouse: device) }
    }
}
