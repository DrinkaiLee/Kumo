import AtlasHardware
import Cocoa

/// A value stored per hardware identity. Mutable engine objects never cross
/// preset boundaries: all copies pass through Codable to deep-copy the rules.
final class DevicePreset: Codable {
    var scroll = OPTIONS_SCROLL_DEFAULT()
    var bindings = [ButtonBinding]()
    var rules = [Application]()
    var bypass = Set<String>()
    var allowlist = false
    var frameSync = false
    var enabled = true

    func rule(_ path: String?) -> Application? {
        guard let path else { return nil }
        return rules.first { $0.path == path }
    }
    func rule(for app: NSRunningApplication?) -> Application? {
        rule(app?.bundleURL?.path) ?? rule(app?.executableURL?.path)
    }
    func permits(_ rule: Application?, _ app: NSRunningApplication?) -> Bool {
        inputRoute(rule, app, listWheel: false) == .enhanced
    }

    /// Button and hardware callers can never opt in to the list-only route.
    func inputRoute(_ rule: Application?, _ app: NSRunningApplication?,
                    listWheel: @autoclosure () -> Bool) -> AtlasEventGate.Route {
        guard enabled, !allowlist || rule != nil else { return .native }
        if let id = app?.bundleIdentifier, bypass.contains(id) { return .native }
        if let path = rule?.path, bypass.contains(path) { return .native }
        guard app?.processIdentifier == ProcessInfo.processInfo.processIdentifier else { return .enhanced }
        return listWheel() ? .scrollOnly : .native
    }
    func effective(_ path: String?) -> OPTIONS_SCROLL_DEFAULT {
        guard let target = rule(path), !target.inherit else { return scroll }
        return target.scroll
    }
    func actions(_ path: String?) -> [ButtonBinding] { rule(path)?.buttons?.binding ?? bindings }
    func setActions(_ next: [ButtonBinding], _ path: String?) {
        if let target = rule(path) {
            let group = OPTIONS_BUTTONS_DEFAULT()
            group.binding = next
            target.buttons = group
        } else {
            bindings = next
        }
    }
    /// Only subscribe to the dedicated controls this device uses in the
    /// foreground application. Native buttons keep their normal HID path.
    func hardwareCodes(for input: InputDevice, app: NSRunningApplication?) -> Set<UInt16> {
        let target = rule(for: app)
        guard permits(target, app) else { return [] }
        let effectiveWheel = effective(target?.path)
        var codes = Set<UInt16>()
        for binding in actions(target?.path) where binding.isEnabled {
            let event = binding.triggerEvent
            guard event.type == .mouse, LogiCIDDirectory.isLogitechCode(event.code),
                event.deviceFilter?.matches(input) != false
            else { continue }
            codes.insert(event.code)
        }
        for case let value? in [effectiveWheel.dash, effectiveWheel.toggle, effectiveWheel.block] {
            if value.type == .mouse, LogiCIDDirectory.isLogitechCode(value.code) { codes.insert(value.code) }
        }
        return codes
    }
    func sanitize() {
        var paths = Set<String>()
        rules = rules.filter { !$0.path.isEmpty && paths.insert($0.path).inserted }
        for value in [scroll] + rules.map(\.scroll) {
            value.restoreLegacyTrackpadDuration()
            value.speed = value.speed.isFinite ? clamp(value.speed, 0.1, 10) : 2.7
            value.duration = value.duration.isFinite ? clamp(value.duration, 0, 5) : 4.35
            value.step = value.step.isFinite ? clamp(value.step, 1, 200) : 33.6
            value.deadZone = value.deadZone.isFinite ? clamp(value.deadZone, 0.01, 20) : 1
        }
    }
    static func clone<T: Codable>(_ value: T) -> T? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    static func keyboard(_ spec: ShortcutSpec, button: Int) -> ButtonBinding {
        let t = RecordedEvent(type: .mouse, code: UInt16(button), modifiers: 0, deviceFilter: nil)
        return ButtonBinding(
            triggerEvent: t,
            systemShortcutName: ButtonBinding.normalizedCustomBindingName(
                code: spec.code, modifiers: spec.flags.rawValue))
    }
    static func fresh(for device: DetectedMouse) -> DevicePreset {
        let result = DevicePreset()
        if device.isG304 || device.isG502X || (device.reportedButtons ?? 0) >= 5 {
            result.bindings = [
                keyboard(ShortcutSpec.named("back")!, button: 3), keyboard(ShortcutSpec.named("forward")!, button: 4),
            ]
        }
        return result
    }
    /// Import complete binding records including modifiers and target payloads.
    /// A missing or incompatible binding is never converted into a different action.
    static func imported(_ device: DetectedMouse, external: [String: Any]?, legacy: InputSettings?) -> DevicePreset {
        let profile = fresh(for: device)
        let input = external ?? [:]
        let sc = profile.scroll
        let decoder = JSONDecoder()
        func hotkey(_ key: String, _ fallback: ScrollHotkey?) -> ScrollHotkey? {
            if let data = input[key] as? Data { return try? decoder.decode(ScrollHotkey.self, from: data) }
            if let number = input[key] as? Int, let code = UInt16(exactly: number) {
                return ScrollHotkey(type: .keyboard, code: code)
            }
            return input["optionsExist"] == nil ? fallback : nil
        }
        sc.toggle = hotkey("toggle", sc.toggle)
        sc.dash = hotkey("dash", sc.dash)
        sc.block = hotkey("block", sc.block)
        sc.smooth = input["smooth"] as? Bool ?? sc.smooth
        sc.smoothHorizontal = input["smoothHorizontal"] as? Bool ?? sc.smoothHorizontal
        sc.smoothVertical = input["smoothVertical"] as? Bool ?? sc.smoothVertical
        sc.reverse = input["reverse"] as? Bool ?? sc.reverse
        sc.reverseHorizontal = input["reverseHorizontal"] as? Bool ?? sc.reverseHorizontal
        sc.reverseVertical = input["reverseVertical"] as? Bool ?? sc.reverseVertical
        sc.step = input["step"] as? Double ?? sc.step
        sc.speed = input["speed"] as? Double ?? sc.speed
        sc.duration = input["duration"] as? Double ?? sc.duration
        sc.deadZone = input["deadZone"] as? Double ?? sc.deadZone
        sc.smoothSimTrackpad = input["smoothSimTrackpad"] as? Bool ?? false
        profile.frameSync =
            input["scrollFrameSync"] as? Bool
            ?? ((input["scrollTimeNormalization"] as? Bool ?? false)
                || (input["scrollScreenFrameClock"] as? Bool ?? false))
        profile.allowlist = input["allowlist"] as? Bool ?? false
        func items<T: Decodable>(_ name: String, _ type: T.Type) -> [T]? {
            guard let data = input[name] as? Data,
                let array = try? JSONSerialization.jsonObject(with: data) as? [Any]
            else { return nil }
            return array.compactMap {
                guard JSONSerialization.isValidJSONObject($0),
                    let entry = try? JSONSerialization.data(withJSONObject: $0)
                else { return nil }
                return try? decoder.decode(type, from: entry)
            }
        }
        profile.rules = items("applications", Application.self) ?? []
        if let bindings = items("buttonBindings", ButtonBinding.self) { profile.bindings = bindings }
        if let old = legacy {
            sc.smooth = old.smooth
            sc.smoothVertical = old.smoothVertical
            sc.smoothHorizontal = old.smoothHorizontal
            sc.reverse = old.reverse
            sc.reverseVertical = old.reverseVertical
            sc.reverseHorizontal = old.reverseHorizontal
            sc.step = old.step
            sc.speed = old.speed
            sc.duration = old.duration
            let known = ["command": 55, "shift": 56, "option": 58, "control": 59]
            func translated(_ name: String, _ original: ScrollHotkey?) -> ScrollHotkey? {
                if let original,
                    original.type != .keyboard || ![54, 55, 56, 58, 59, 60, 61, 62].contains(original.code)
                {
                    return original
                }
                if let code = known[name] {
                    let mirrors = [55: 54, 56: 60, 58: 61, 59: 62]
                    if let original, Int(original.code) == mirrors[code] { return original }
                    return ScrollHotkey(type: .keyboard, code: UInt16(code))
                }
                return nil
            }
            sc.dash = translated(old.dash, sc.dash)
            sc.toggle = translated(old.toggle, sc.toggle)
            sc.block = translated(old.block, sc.block)
            for n in 2...4 {
                let existing = profile.bindings.firstIndex {
                    $0.triggerEvent.type == .mouse && Int($0.triggerEvent.code) == n && $0.triggerEvent.modifiers == 0
                        && $0.isEnabled
                }
                if let i = existing {
                    let entry = profile.bindings[i]
                    guard entry.openTarget == nil, PreferenceBridge.migratable(entry.systemShortcutName) else {
                        continue
                    }
                    if PreferenceBridge.action(entry.systemShortcutName) == old.action(for: n) { continue }
                    profile.bindings.remove(at: i)
                }
                if let spec = ShortcutSpec.named(old.action(for: n)) {
                    profile.bindings.append(keyboard(spec, button: n))
                }
            }
            for (id, name) in old.excluded {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    if profile.rule(url.path) == nil {
                        let rule = Application(path: url.path)
                        rule.displayName = name
                        profile.rules.append(rule)
                    }
                    profile.bypass.insert(url.path)
                } else {
                    profile.bypass.insert(id)
                }
            }
        }
        profile.sanitize()
        return profile
    }
}

/// Each device profile has an independent key. Replugging does not replace an
/// edited profile, and editing another mouse cannot mutate this mouse's rules.
final class ProfileShelf {
    private let defaults: UserDefaults
    private var table = [String: DevicePreset]()
    private(set) var failure = false
    private let inherited: [String: Any]?
    private var old: InputSettings?
    init(defaults: UserDefaults = .standard, inherited: [String: Any]? = PreferenceBridge.values()) {
        self.defaults = defaults
        // The external app list and its allowlist switch belong together.
        // Only an explicit import should copy them into a device profile.
        self.inherited = inherited?.filter { $0.key != "applications" && $0.key != "allowlist" }
        if let data = defaults.data(forKey: "MouseAtlas.input.v1") {
            old = try? JSONDecoder().decode(InputSettings.self, from: data)
            old?.sanitize()
        }
    }
    private func storage(_ id: String) -> String { "MouseAtlas.devices.v2." + id }
    func get(_ device: DetectedMouse, persist: Bool = true) -> DevicePreset {
        let id = device.profileID
        if let preset = table[id] { return preset }
        if let data = defaults.data(forKey: storage(id)) {
            if let preset = try? JSONDecoder().decode(DevicePreset.self, from: data) {
                preset.sanitize()
                table[id] = preset
                return preset
            }
            // Keep an unreadable record available for recovery.
            if persist { defaults.set(data, forKey: storage(id) + ".previous") }
            failure = true
        }
        let preset = DevicePreset.imported(device, external: inherited, legacy: old)
        table[id] = preset
        if persist { save(preset, device: device) }
        return preset
    }
    func save(_ preset: DevicePreset, device: DetectedMouse) {
        guard let data = try? JSONEncoder().encode(preset) else {
            failure = true
            return
        }
        table[device.profileID] = preset
        defaults.set(data, forKey: storage(device.profileID))
    }
}
