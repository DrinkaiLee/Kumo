import AtlasCore
import AtlasHardware
import Foundation

enum WorkspaceTab: String, CaseIterable {
    case layout = "布局"
    case scroll = "滚动"
    case preferences = "设置"
    var icon: String {
        switch self {
        case .layout: return "cube"
        case .scroll: return "arrow.up.and.down"
        case .preferences: return "gearshape"
        }
    }
}

/// A button's display ID and input source are intentionally independent.
/// A side button labelled S1, for example, may send HID button 4.
struct Control: Codable, Identifiable {
    let id: String
    let title: String
    let action: String
    let input: String
    private let anchor: String?
    private let badge: String?
    let view: String?
    private enum CodingKeys: String, CodingKey {
        case id, title, action, input, view
        case anchor = "target"
        case badge = "label"
    }
    init(_ id: String, _ title: String, _ action: String, input: String, anchor: String? = nil) {
        self.id = id
        self.title = title
        self.action = action
        self.input = input
        self.anchor = anchor
        self.badge = nil
        view = nil
    }
    var target: String { anchor ?? id }
    var label: String { badge ?? id }
    var preferredView: Pose? { view.flatMap { name in Pose.allCases.first { String(describing: $0) == name } } }
    var inputCode: UInt16? {
        switch input {
        case "wheel:up": return 100
        case "wheel:down": return 101
        case "wheel:left": return 102
        case "wheel:right": return 103
        default:
            if input.hasPrefix("button:"), let n = UInt16(input.dropFirst(7)), (1...64).contains(n),
                input == "button:\(n)"
            {
                return n - 1
            }
            if input.hasPrefix("physical:G"), let n = UInt16(input.dropFirst(10)), (6...9).contains(n),
                input == "physical:G\(n)"
            {
                return 100 + n
            }
            return nil
        }
    }
    var eventKey: String? {
        guard let code = inputCode else { return nil }
        switch code {
        case 0...4: return "G\(code+1)"
        case 5...63: return "B\(code+1)"
        case 100: return "up"
        case 101: return "down"
        case 102: return "tiltL"
        case 103: return "tiltR"
        default: return "G\(code-100)"
        }
    }
}
struct SectionGroup: Codable {
    let name: String
    let page: String
    let rows: [Control]
    private enum CodingKeys: String, CodingKey {
        case name, page
        case rows = "buttons"
    }
    init(_ name: String, _ rows: [Control], page: String = "buttons") {
        self.name = name
        self.rows = rows
        self.page = page
    }
}

enum Layout {
    /// Firmware-specific bindings are restricted to the two known receiver layouts.
    static var all: [Control] { MouseLibrary.builtins.first(where: { $0.id == "g502" })?.controls ?? [] }
    static func lookup(_ id: String) -> Control? { all.first { $0.id == id } }
    static func controls(for mouse: DetectedMouse) -> [Control] {
        if let item = MouseLibrary.builtins.first(where: { $0.score(mouse) > 0 }) { return item.controls }
        return generic(mouse).flatMap(\.rows)
    }
    static func groups(for mouse: DetectedMouse?, extra: Bool) -> [SectionGroup] {
        if let mouse, let item = MouseLibrary.builtins.first(where: { $0.score(mouse) > 0 }) {
            return item.groups(extra)
        }
        return extra ? [] : generic(mouse)
    }
    static func generic(_ mouse: DetectedMouse?) -> [SectionGroup] {
        let primary = [
            Control("G1", "左键", "主点按", input: "button:1"), Control("G2", "右键", "辅助点按", input: "button:2"),
            Control("G3", "中键", "按下滚轮", input: "button:3"),
        ]
        let count = max(0, mouse?.reportedButtons ?? 0)
        var list = [SectionGroup("通用示意", Array(primary.prefix(count == 0 ? 3 : min(3, count))))]
        if count > 3 {
            list.append(
                SectionGroup(
                    "HID 报告的其他按键位",
                    (4...min(count, 64)).map {
                        Control("B\($0)", "按键 \($0)", "位置未知", input: "button:\($0)")
                    }))
        }
        list.append(
            SectionGroup(
                "滚轮动作",
                [
                    Control("up", "向上滚动", "上滚", input: "wheel:up", anchor: "G3"),
                    Control("down", "向下滚动", "下滚", input: "wheel:down", anchor: "G3"),
                ]))
        return list
    }
}
