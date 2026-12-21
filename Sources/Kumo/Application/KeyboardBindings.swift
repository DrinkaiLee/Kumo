import AppKit
import Carbon
import SwiftUI

/// The diagram uses stable ANSI identifiers. Match the logical key delivered by
/// macOS, after any external keyboard's Option/Command exchange.
struct KeyboardBindingKey: Identifiable {
    let id: String
    let title: String
    let code: UInt16

    var trigger: RecordedEvent {
        RecordedEvent(type: .keyboard, code: code, modifiers: 0, deviceFilter: nil)
    }

    static let codes: [String: UInt16] = [
        "Esc": 53, "F1": 122, "F2": 120, "F3": 99, "F4": 118, "F5": 96, "F6": 97,
        "F7": 98, "F8": 100, "F9": 101, "F10": 109, "F11": 103, "F12": 111,
        "F16": 106, "F17": 64, "F18": 79, "F19": 80, "PadEqual": 81,
        "PrintScreen": 105, "ScrollLock": 107, "Pause": 113,
        "Backquote": 50, "Digit1": 18, "Digit2": 19, "Digit3": 20, "Digit4": 21, "Digit5": 23,
        "Digit6": 22, "Digit7": 26, "Digit8": 28, "Digit9": 25, "Digit0": 29, "Minus": 27,
        "Equal": 24, "Backspace": 51, "Tab": 48,
        "Q": 12, "W": 13, "E": 14, "R": 15, "T": 17, "Y": 16, "U": 32, "I": 34, "O": 31,
        "P": 35, "LeftBracket": 33, "RightBracket": 30, "Backslash": 42, "CapsLock": 57,
        "A": 0, "S": 1, "D": 2, "F": 3, "G": 5, "H": 4, "J": 38, "K": 40, "L": 37,
        "Semicolon": 41, "Quote": 39, "Enter": 36, "ShiftLeft": 56, "Z": 6, "X": 7, "C": 8,
        "V": 9, "B": 11, "N": 45, "M": 46, "Comma": 43, "Period": 47, "Slash": 44, "ShiftRight": 60,
        "ControlLeft": 59, "MetaLeft": 55, "AltLeft": 58, "Space": 49, "AltRight": 61, "MetaRight": 54,
        "Menu": 110, "ControlRight": 62, "Insert": 114, "Home": 115, "PageUp": 116, "Delete": 117,
        "End": 119, "PageDown": 121, "Up": 126, "Left": 123, "Down": 125, "Right": 124,
        "NumLock": 71, "PadDivide": 75, "PadMultiply": 67, "PadSubtract": 78, "PadAdd": 69,
        "Pad7": 89, "Pad8": 91, "Pad9": 92, "Pad4": 86, "Pad5": 87, "Pad6": 88,
        "Pad1": 83, "Pad2": 84, "Pad3": 85, "Pad0": 82, "PadDecimal": 65, "PadEnter": 76,
    ]

    private static let catalog = Dictionary(uniqueKeysWithValues: KeyboardLayout.standard.keys.map { ($0.id, $0) })
    init?(_ id: String, on cap: KeyboardKey? = nil) {
        guard let code = Self.codes[id] else { return nil }
        let key = cap ?? Self.catalog[id]
        self.id = id
        self.code = code
        switch id {
        case "Space": title = "空格"
        case "PrintScreen": title = cap?.lowProfile == nil ? "PrtSc / F13" : "F13"
        case "ScrollLock": title = cap?.lowProfile == nil ? "ScrLk / F14" : "F14"
        case "Pause": title = cap?.lowProfile == nil ? "Pause / F15" : "F15"
        case "NumLock": title = cap?.lowProfile == nil ? "Num / Clear" : "Clear"
        case "PadEqual": title = "数字键盘 ="
        case "Delete" where cap?.lowProfile != nil: title = "向前删除 ⌦"
        case "Backspace" where cap?.lowProfile != nil: title = "Delete ⌫"
        case "F16", "F17", "F18", "F19": title = id
        default:
            guard let key else { return nil }
            if KeyCode.modifierKeys.contains(code) {
                title = (id.hasSuffix("Left") ? "左 " : "右 ") + AtlasBindingLabel.keyboard(code)
            } else {
                title = (key.cluster == .keypad ? "数字键盘 " : "") + key.legend
            }
        }
    }
}

/// Independent of the selected mouse, its application profiles and Mac mode.
/// The editor and the preview use the same drafts but separate defaults domains.
final class KeyboardBindings: ObservableObject {
    @Published var selection: KeyboardBindingKey?
    @Published private(set) var actions: [String: ButtonBinding] = [:]
    @Published private(set) var status = ""
    @Published private(set) var missingPermission: PermissionHelper.Permission?
    @Published var saveFailed = false
    private static let storage = "Kumo.keyboard.bindings.v1"
    private var defaults: UserDefaults?
    private var preview = false
    private var authorized = false
    private var tap: Interceptor?
    private let router = KeyboardRouter()

    func load(_ defaults: UserDefaults, preview: Bool) {
        self.defaults = defaults
        self.preview = preview
        guard let data = defaults.data(forKey: Self.storage),
            let saved = try? JSONDecoder().decode([String: ButtonBinding].self, from: data)
        else { return }
        actions = saved.filter { id, action in
            guard let key = KeyboardBindingKey(id) else { return false }
            return action.isEnabled && action.triggerEvent == key.trigger
        }
        rebuild()
    }

    func save(_ binding: ButtonBinding?, for key: KeyboardBindingKey) {
        guard let defaults, binding == nil || binding?.triggerEvent == key.trigger else {
            saveFailed = true
            return
        }
        var updated = actions
        updated[key.id] = binding
        guard let data = try? JSONEncoder().encode(updated) else {
            saveFailed = true
            return
        }
        if updated.isEmpty {
            defaults.removeObject(forKey: Self.storage)
        } else {
            defaults.set(data, forKey: Self.storage)
        }
        guard defaults.data(forKey: Self.storage) == (updated.isEmpty ? nil : data) else {
            saveFailed = true
            return
        }
        saveFailed = false
        actions = updated
        selection = nil
        rebuild()
    }

    private func rebuild() {
        let previous = router.mask
        router.configure(actions.values)
        if router.mask != previous {
            tap?.stop()
            tap = nil
        }
        reconcile(available: authorized)
    }

    func reconcile(available: Bool) {
        authorized = available
        let required: PermissionHelper.Permission? =
            defaults != nil && !preview && !available
            ? [.accessibility, .inputMonitoring].first(where: { !$0.granted }) : nil
        if missingPermission != required { missingPermission = required }
        let next = updateTap()
        if status != next { status = next }
    }

    private func updateTap() -> String {
        guard !preview, authorized, !router.empty else {
            tap?.stop()
            tap = nil
            router.releaseAll()
            if actions.isEmpty { return "" }
            if preview { return "预览 · 仅保存" }
            if let missingPermission { return "已保存，需开启「\(missingPermission.name)」" }
            return authorized ? "动作不可用" : "已保存，映射已暂停"
        }
        if let tap, let port = tap.eventTapRef, CFMachPortIsValid(port) {
            return tap.isRunning() ? "" : "按键自定义已暂停"
        }
        router.releaseAll()
        do {
            let interceptor = try Interceptor(
                event: router.mask,
                handleBy: { [weak self] _, type, event, _ in
                    let original = Unmanaged.passUnretained(event)
                    guard let self else { return original }
                    return self.router.consume(type, event, suspended: self.suspended) ? nil : original
                }, listenOn: .cgSessionEventTap, placeAt: .tailAppendEventTap, for: .defaultTap)
            interceptor.onRestart = { [weak self] in self?.router.releaseAll() }
            tap = interceptor
            return ""
        } catch {
            tap = nil
            return "按键自定义启动失败，请检查权限"
        }
    }

    private var suspended: Bool {
        if selection != nil || AtlasEventGate.activeRecorder?.isRecording == true || IsSecureEventInputEnabled() {
            return true
        }
        guard NSApp.isActive, let window = NSApp.keyWindow else { return false }
        return window.sheetParent != nil || window.attachedSheet != nil || NSApp.modalWindow != nil
            || window.firstResponder is NSTextView
    }
}
