import AppKit
import Foundation

/// Presentation labels stay independent of the identifiers in saved profiles.
enum AtlasBindingLabel {
    static let titles: [String: String] = [
        "missionControl": "调度中心", "appExpose": "显示应用窗口", "spotlightSys": "聚焦搜索键",
        "dictation": "听写", "doNotDisturb": "勿扰模式", "showDesktop": "显示桌面", "escapeKey": "退出键",
        "switchApp": "切换应用", "switchAppReverse": "反向切换应用",
        "copy": "复制", "paste": "粘贴", "cut": "剪切", "undo": "撤销", "redo": "重做",
        "selectAll": "全选", "find": "查找", "bold": "粗体", "italic": "斜体", "underline": "下划线",
        "newFinderWindow": "新建访达窗口", "moveToTrash": "移到废纸篓", "emptyTrash": "清倒废纸篓",
        "duplicateFile": "制作副本", "getInfo": "显示简介", "newFolder": "新建文件夹", "goToFolder": "前往文件夹",
        "viewAsIcons": "图标视图", "viewAsList": "列表视图", "viewAsColumns": "分栏视图", "viewAsGallery": "画廊视图",
        "spotlight": "聚焦搜索", "characterViewer": "表情与符号", "forceQuit": "强制退出窗口", "lockScreen": "锁定屏幕",
        "logout": "退出登录", "shutdownDialog": "关机对话框", "screenshot": "截取全屏", "screenshotSelection": "截取选区",
        "screenshotAndRecording": "截屏与录屏工具", "moveSpaceLeft": "移到左侧空间", "moveSpaceRight": "移到右侧空间",
        "minimizeWindow": "最小化窗口", "hideApplication": "隐藏应用", "hideOthers": "隐藏其他应用",
        "nextWindow": "下一个窗口", "closeWindow": "关闭窗口", "closeAllWindows": "关闭所有窗口", "quitApp": "退出应用",
        "navigateBack": "后退", "navigateForward": "前进", "nextTab": "下一标签页", "previousTab": "上一标签页",
        "switchTabLeft": "切到左侧标签页", "switchTabRight": "切到右侧标签页",
        "invertColors": "反转颜色", "zoomIn": "放大屏幕", "zoomOut": "缩小屏幕",
        "mouseLeftClick": "左键", "mouseRightClick": "右键", "mouseMiddleClick": "中键",
        "mouseBackClick": "鼠标后退键", "mouseForwardClick": "鼠标前进键",
        "mosScrollDash": "按住加速滚动", "mosScrollToggle": "按住切换横滚", "mosScrollBlock": "按住暂停平滑",
        "modifierShift": "按住 Shift", "modifierOption": "按住 Option", "modifierControl": "按住 Control",
        "modifierCommand": "按住 Command", "modifierFn": "按住 Fn",
        "logiSmartShiftToggle": "切换智能滚轮", "logiDPICycleUp": "提高 DPI", "logiDPICycleDown": "降低 DPI",
        "logiHost1": "切到主机 1", "logiHost2": "切到主机 2", "logiHost3": "切到主机 3",
        "logiHiResScrollToggle": "切换高分辨率滚动", "logiScrollInvertToggle": "切换硬件滚动方向",
        "logiThumbWheelToggle": "切换拇指滚轮", "logiPointerSpeedCycle": "循环指针速度",
    ]
    static let modifierKeys: [(String, UInt16, UInt64)] = [
        ("⇧", 56, CGEventFlags.maskShift.rawValue), ("⌃", 59, CGEventFlags.maskControl.rawValue),
        ("⌥", 58, CGEventFlags.maskAlternate.rawValue), ("⌘", 55, CGEventFlags.maskCommand.rawValue),
    ]
    static let keyboardGroups: [(String, [UInt16])] = [
        ("字母", [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]),
        ("数字与符号", [29, 18, 19, 20, 21, 23, 22, 26, 28, 25, 24, 27, 33, 30, 39, 41, 42, 43, 44, 47, 50]),
        ("方向与导航", [126, 125, 123, 124, 116, 121, 115, 119, 48, 36, 49, 51, 53]),
        ("功能键", [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]),
    ]
    static func keyboard(_ code: UInt16) -> String {
        switch code {
        case 49: return "空格"
        case 48: return "Tab"
        case 53: return "Esc"
        case 55, 54: return "⌘ Command"
        case 56, 60: return "⇧ Shift"
        case 58, 61: return "⌥ Option"
        case 59, 62: return "⌃ Control"
        case 63, 179: return "Fn"
        default: return KeyCode.keyMap[code] ?? "键 \(code)"
        }
    }
    static func mouse(_ code: UInt16) -> String {
        switch code {
        case 0: return "左键"
        case 1: return "右键"
        case 2: return "中键"
        case 3: return "后侧键"
        case 4: return "前侧键"
        default:
            if LogiCenter.shared.isLogiCode(code) {
                if let title = LogiCenter.shared.name(forMosCode: code), !title.isEmpty { return title }
                return "罗技按键 \(code)"
            }
            return "按键 \(Int(code)+1)"
        }
    }
    static func hotkey(_ key: ScrollHotkey?) -> String {
        guard let key else { return "关闭" }
        return key.type == .keyboard ? keyboard(key.code) : mouse(key.code)
    }
    static func shortcut(_ type: EventType, _ code: UInt16, _ flags: UInt64) -> String {
        var symbols = modifierKeys.compactMap { flags & $0.2 != 0 ? $0.0 : nil }.joined()
        if flags & CGEventFlags.maskSecondaryFn.rawValue != 0 { symbols = "Fn " + symbols }
        let name = type == .keyboard ? keyboard(code) : mouse(code)
        return symbols + (!symbols.isEmpty && name.count > 1 ? " " : "") + name
    }
    static func trigger(_ event: RecordedEvent) -> String {
        let text = shortcut(event.type, event.code, UInt64(event.modifiers))
        return event.deviceFilter == nil ? text : text + " · 指定设备"
    }
    static func action(_ binding: ButtonBinding) -> String {
        if let target = binding.openTarget {
            return (target.kind == .script ? "运行 " : "打开 ") + URL(fileURLWithPath: target.path).lastPathComponent
        }
        return actionName(binding.systemShortcutName)
    }
    static func actionName(_ id: String) -> String {
        if let action = ButtonBinding.normalizedCustomBindingDescriptor(from: id) {
            let key = shortcut(action.type, action.code, action.modifiers)
            let name = AtlasBindingChoice.common.first { $0.id == id }?.title
            return name.map { $0 + "  " + key } ?? key
        }
        return titles[id] ?? (id.isEmpty ? "未绑定" : "未识别的动作")
    }
}

struct AtlasBindingChoice: Identifiable {
    let id: String
    let title: String
    let section: String
    let symbol: String
    let keys: String
    init(_ title: String, _ code: UInt16, _ flags: CGEventFlags = .maskCommand) {
        id = ButtonBinding.normalizedCustomBindingName(code: code, modifiers: flags.rawValue)
        self.title = title
        section = "常用快捷键"
        symbol = "command"
        keys = AtlasBindingLabel.shortcut(.keyboard, code, flags.rawValue)
    }
    init(_ action: SystemShortcut.Shortcut, _ group: String) {
        id = action.identifier
        section = group
        title = AtlasBindingLabel.titles[action.identifier] ?? action.localizedName
        symbol = action.symbolName
        keys =
            action.code >= 0xFFFC
            ? "" : AtlasBindingLabel.shortcut(.keyboard, action.code, UInt64(action.modifiers.rawValue))
    }
    static let common: [Self] = [
        Self("后退", 33), Self("前进", 30), Self("新建标签页", 17), Self("关闭标签页", 13),
        Self("重新打开标签页", 17, [.maskShift, .maskCommand]), Self("重新载入", 15),
        Self("上一标签页", 33, [.maskShift, .maskCommand]), Self("下一标签页", 30, [.maskShift, .maskCommand]),
        Self("放大", 24), Self("缩小", 27), Self("实际大小", 29), Self("保存", 1), Self("打印", 35),
    ]
    static let catalog: [Self] = {
        let groups: [(String, [SystemShortcut.Shortcut])] = [
            ("鼠标按键", SystemShortcut.mouseButtonsCategory.shortcuts),
            ("滚轮", SystemShortcut.mosMouseScrollCategory.shortcuts),
            ("修饰键", SystemShortcut.modifierKeysCategory.shortcuts),
        ]
        let labels = [
            "categoryFunctionKeys": "功能键与空间", "categoryAppsAndWindows": "应用与窗口",
            "categoryDocumentEditing": "文档编辑", "categoryFinderActions": "访达", "categorySystem": "系统",
            "categoryScreenshot": "截屏", "categoryNavigation": "导航",
        ]
        let native = SystemShortcut.shortcutsByCategory.map { (labels[$0.category] ?? $0.category, $0.shortcuts) }
        let more: [(String, [SystemShortcut.Shortcut])] = [
            ("辅助功能", [SystemShortcut.invertColors, SystemShortcut.zoomIn, SystemShortcut.zoomOut]),
            ("罗技设备", SystemShortcut.logiActionsCategory.shortcuts),
        ]
        return common
            + (groups + native + more).flatMap { group, rows in
                rows.filter { $0.isAvailable && $0.identifier != "shutdownDialog" }.map { Self($0, group) }
            }
    }()
    static func isWheelEvent(_ trigger: RecordedEvent?) -> Bool {
        guard let trigger else { return false }
        return trigger.type == .mouse && AtlasWheelDirection(rawValue: trigger.code) != nil
    }
    /// A scroll impulse does not supply a separate physical key release.
    static func requiresHold(_ id: String) -> Bool {
        if MosScrollActionKind(shortcutIdentifier: id) != nil || SystemShortcut.predefinedModifierCode(for: id) != nil {
            return true
        }
        guard let key = ButtonBinding.normalizedCustomBindingDescriptor(from: id) else { return false }
        return key.type == .keyboard && KeyCode.modifierKeys.contains(key.code)
    }
    static func options(for trigger: RecordedEvent?, query: String, category: String) -> [Self] {
        let allowHardware = trigger.map { $0.type == .mouse && LogiCenter.shared.isLogiCode($0.code) } ?? false
        let pulse = isWheelEvent(trigger) || trigger?.type == .keyboard
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return catalog.filter { item in
            (allowHardware || item.section != "罗技设备") && (!pulse || !requiresHold(item.id))
                && (category.isEmpty || item.section == category)
                && (words.isEmpty
                    || [item.title, item.section, item.keys, item.id].contains {
                        $0.localizedCaseInsensitiveContains(words)
                    })
        }
    }
}
