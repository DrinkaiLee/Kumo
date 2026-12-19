import Cocoa

/// Legacy 1.2 preferences, retained for first-run migration only.
/// Values are stored separately from other input tools. No setting
/// in this type changes the receiver or writes to another application's domain.
struct InputSettings: Codable, Equatable {
    var smooth = true
    var smoothVertical = true
    var smoothHorizontal = true
    var reverse = true
    var reverseVertical = true
    var reverseHorizontal = true
    var step = 33.6
    var speed = 2.7
    var duration = 4.35
    var toggle = "shift"
    var dash = "option"
    var block = "command"
    var middle = "native"
    var back = "back"
    var forward = "forward"
    var wps = true
    var excluded: [String: String] = [:]

    init() {}
    init(_ values: PreferenceBridge) {
        smooth = values.smooth
        smoothVertical = values.smoothVertical
        smoothHorizontal = values.smoothHorizontal
        reverse = values.reverse
        reverseVertical = values.reverseVertical
        reverseHorizontal = values.reverseHorizontal
        step = values.step
        speed = values.speed
        duration = values.duration
        toggle = values.toggle
        dash = values.dash
        block = values.block
        middle = values.middle
        back = values.back
        forward = values.forward
        sanitize()
    }
    mutating func sanitize() {
        step = step.isFinite ? clamp(step, 1, 120) : 33.6
        speed = speed.isFinite ? clamp(speed, 0.5, 8) : 2.7
        duration = duration.isFinite ? clamp(duration, 0.1, 5) : 4.35
        var used = Set<String>()
        for field in Self.hotkeys {
            let name = self[keyPath: field]
            if Self.modifiers[name] == nil || !used.insert(name).inserted { self[keyPath: field] = "off" }
        }
        for field in Self.actions {
            if ShortcutSpec.named(self[keyPath: field]) == nil { self[keyPath: field] = "native" }
        }
    }
    // The external profile uses a unitless transition slider. This renderer uses a finite
    // easing interval, so only slider position, not a time constant, is imported.
    var seconds: Double { 0.045 + duration * 0.060 }
    static let hotkeys: [WritableKeyPath<Self, String>] = [\.toggle, \.dash, \.block]
    static let actions: [WritableKeyPath<Self, String>] = [\.middle, \.back, \.forward]
    static let modifiers: [String: CGEventFlags] = [
        "shift": .maskShift, "option": .maskAlternate,
        "command": .maskCommand, "control": .maskControl, "off": [],
    ]
    static let relevant: CGEventFlags = [.maskShift, .maskAlternate, .maskCommand, .maskControl, .maskSecondaryFn]
    mutating func setModifier(_ field: WritableKeyPath<Self, String>, _ value: String) {
        guard Self.modifiers[value] != nil else { return }
        let old = self[keyPath: field]
        if value != "off" {
            for other in Self.hotkeys where other != field && self[keyPath: other] == value {
                self[keyPath: other] = old
            }
        }
        self[keyPath: field] = value
    }
    func action(for number: Int) -> String {
        (2...4).contains(number) ? self[keyPath: Self.actions[number - 2]] : "native"
    }
}

struct ShortcutSpec {
    let id: String
    let title: String
    let glyph: String
    let code: CGKeyCode
    let flags: CGEventFlags
    init(_ id: String, _ title: String, _ glyph: String, _ code: CGKeyCode, _ shift: Bool = false) {
        self.id = id
        self.title = title
        self.glyph = glyph
        self.code = code
        flags = shift ? [.maskCommand, .maskShift] : .maskCommand
    }
    static let list = [
        ShortcutSpec("back", "后退", "⌘[", 33), ShortcutSpec("forward", "前进", "⌘]", 30),
        ShortcutSpec("newTab", "新建标签页", "⌘T", 17), ShortcutSpec("closeTab", "关闭标签页", "⌘W", 13),
        ShortcutSpec("reopenTab", "重新打开标签页", "⇧⌘T", 17, true),
        ShortcutSpec("previousTab", "上一标签页", "⇧⌘[", 33, true), ShortcutSpec("nextTab", "下一标签页", "⇧⌘]", 30, true),
        ShortcutSpec("copy", "复制", "⌘C", 8), ShortcutSpec("paste", "粘贴", "⌘V", 9),
        ShortcutSpec("undo", "撤销", "⌘Z", 6), ShortcutSpec("redo", "重做", "⇧⌘Z", 6, true),
        ShortcutSpec("selectAll", "全选", "⌘A", 0), ShortcutSpec("find", "查找", "⌘F", 3),
        ShortcutSpec("reload", "重新载入", "⌘R", 15), ShortcutSpec("zoomIn", "放大", "⌘+", 24),
        ShortcutSpec("zoomOut", "缩小", "⌘−", 27), ShortcutSpec("resetZoom", "实际大小", "⌘0", 29),
    ]
    static func named(_ id: String) -> Self? { list.first { $0.id == id } }
}
