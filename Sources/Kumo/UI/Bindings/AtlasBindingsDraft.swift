import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Detached action editor. The layout owns the physical key and its scope.
/// No selection, recording or target change writes to a profile until Save.
final class AtlasBindingsDraft: ObservableObject {
    enum Page: String, CaseIterable {
        case catalog = "动作库"
        case keys = "快捷键"
        case target = "打开或运行"
    }
    let trigger: RecordedEvent
    private let id: UUID
    private let createdAt: Date
    private let originalTarget: OpenTargetPayload?
    @Published var page = Page.catalog
    @Published var selected = ""
    @Published var custom = ""
    @Published var category = ""
    @Published var query = ""
    @Published var path = ""
    @Published var kind = OpenTargetKind.application
    @Published var arguments = ""
    @Published var note = ""

    init(trigger: RecordedEvent, existing: ButtonBinding?) {
        self.trigger = trigger
        id = existing?.id ?? UUID()
        createdAt = existing?.createdAt ?? Date()
        originalTarget = existing?.openTarget
        guard let existing else { return }
        if let target = existing.openTarget {
            path = target.path
            kind = target.kind
            arguments = target.arguments
            page = .target
        } else {
            selected = existing.systemShortcutName
            if existing.isCustomBinding {
                custom = selected
                if !AtlasBindingChoice.common.contains(where: { $0.id == selected }) { page = .keys }
            } else if let key = SystemShortcut.getShortcut(named: selected), key.code < 0xFFFC {
                custom = ButtonBinding.normalizedCustomBindingName(
                    code: key.code, modifiers: UInt64(key.modifiers.rawValue))
            }
        }
    }

    static func standardButtons(count: Int) -> [UInt16] {
        ([2, 3, 4] as [UInt16]).filter { Int($0) < count }
    }
    static func mouse(_ code: UInt16) -> RecordedEvent {
        RecordedEvent(type: .mouse, code: code, modifiers: 0, deviceFilter: nil)
    }
    static func fromRecording(_ input: InputEvent) -> RecordedEvent {
        let event = RecordedEvent(from: input)
        guard event.type == .mouse, LogiCenter.shared.isLogiCode(event.code) else { return event }
        let diagnosis = LogiCenter.shared.buttonCaptureDiagnosis(forMosCode: event.code)
        return event.normalizedForButtonBinding(diagnosis: diagnosis)
    }
    /// A private hardware control can trigger actions but cannot itself be
    /// synthesized as a Quartz button. Use its standard alias when one exists.
    static func outputName(_ input: InputEvent) -> String? {
        if input.type == .mouse, LogiCenter.shared.isLogiCode(input.code) {
            guard let code = LogiCenter.shared.nativeMouseButton(forMosCode: input.code) else { return nil }
            return ButtonBinding.normalizedCustomBindingName(
                type: .mouse, code: code, modifiers: input.modifiers.rawValue)
        }
        return ButtonBinding.normalizedCustomBindingName(from: input)
    }
    private static func compared(_ event: RecordedEvent) -> RecordedEvent {
        let normalized = event.standardMouseAliasTriggerIfAvailable() ?? event
        return RecordedEvent(
            type: normalized.type, code: normalized.code, modifiers: normalized.modifiers & UInt(KeyCode.modifiersMask),
            deviceFilter: nil)
    }
    func repeats(_ name: String) -> Bool {
        let target: RecordedEvent
        if let key = ButtonBinding.normalizedCustomBindingDescriptor(from: name) {
            target = RecordedEvent(type: key.type, code: key.code, modifiers: UInt(key.modifiers), deviceFilter: nil)
        } else if let preset = SystemShortcut.getShortcut(named: name) {
            if preset.code == 0xFFFF {
                target = Self.mouse(UInt16(preset.modifiers.rawValue))
            } else if preset.code < 0xFFFC {
                target = RecordedEvent(
                    type: .keyboard, code: preset.code, modifiers: preset.modifiers.rawValue, deviceFilter: nil)
            } else {
                return false
            }
        } else {
            return false
        }
        return Self.compared(trigger) == Self.compared(target)
    }

    private var action: String { page == .keys ? custom : selected }
    var actionLabel: String {
        if page != .target { return AtlasBindingLabel.actionName(action) }
        return (kind == .script ? "运行 " : "打开 ") + URL(fileURLWithPath: path).lastPathComponent
    }
    var problem: String? {
        if page == .target {
            if path.isEmpty { return "请选择目标。" }
            if kind == .script && !FileManager.default.isExecutableFile(atPath: path) { return "文件不可执行，请更换脚本。" }
            return nil
        }
        if action.isEmpty { return page == .keys ? "请选择或录制快捷键。" : "选择一项动作。" }
        return problem(for: action)
    }

    func problem(for action: String) -> String? {
        if trigger.type == .keyboard && AtlasBindingChoice.requiresHold(action) {
            return "请选择一次按键即可执行的动作。"
        }
        if AtlasBindingChoice.isWheelEvent(trigger) && AtlasBindingChoice.requiresHold(action) {
            return "滚轮不支持需要按住的动作。"
        }
        if action.hasPrefix("logi") && (trigger.type != .mouse || !LogiCenter.shared.isLogiCode(trigger.code)) {
            return "该动作需要罗技专用按键。"
        }
        if repeats(action) { return "该动作与原按键相同。" }
        if let custom = ButtonBinding.normalizedCustomBindingDescriptor(from: action) {
            let output: ResolvedAction
            if custom.type == .mouse {
                let alias = LogiCenter.shared.nativeMouseButton(forMosCode: custom.code)
                let code = custom.modifiers == 0 ? alias ?? custom.code : custom.code
                output = .customMouseButton(buttonNumber: code, modifiers: custom.modifiers)
            } else {
                output = .customKey(code: custom.code, modifiers: custom.modifiers)
            }
            if !output.canHandlePointerTrigger { return "系统无法模拟该按键。" }
        } else if !AtlasBindingChoice.catalog.contains(where: { $0.id == action }) {
            return "请重新选择受支持的动作。"
        }
        return nil
    }

    func committedBinding() -> ButtonBinding? {
        guard problem == nil else { return nil }
        if page == .target {
            let previousID = originalTarget?.path == path ? originalTarget?.bundleID : nil
            let bundleID = kind == .application ? previousID ?? Bundle(path: path)?.bundleIdentifier : nil
            let target = OpenTargetPayload(path: path, bundleID: bundleID, arguments: arguments, kind: kind)
            return ButtonBinding(
                id: id, triggerEvent: trigger, openTarget: target, isEnabled: true, createdAt: createdAt)
        }
        var result = ButtonBinding(
            id: id, triggerEvent: trigger, systemShortcutName: action, isEnabled: true, createdAt: createdAt)
        result.prepareCustomCache()
        return result
    }

    func changeModifiers(_ mask: UInt64) {
        guard let key = ButtonBinding.normalizedCustomBindingDescriptor(from: custom) else { return }
        custom = ButtonBinding.normalizedCustomBindingName(
            type: key.type, code: key.code, modifiers: key.modifiers ^ mask)
        note = ""
    }
    func chooseKey(_ type: EventType, code: UInt16) {
        let modifiers = ButtonBinding.normalizedCustomBindingDescriptor(from: custom)?.modifiers ?? 0
        custom = ButtonBinding.normalizedCustomBindingName(type: type, code: code, modifiers: modifiers)
        note = ""
    }
    func chooseTarget() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "选择"
        if kind == .application {
            panel.allowedContentTypes = [.applicationBundle]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if kind != .application && url.pathExtension.lowercased() == "app" {
            note = "请选择应用类型来打开应用。"
            return
        }
        if kind == .script && !FileManager.default.isExecutableFile(atPath: url.path) {
            note = "需要选择带执行权限的脚本。"
            return
        }
        path = url.path
        note = ""
    }
}
