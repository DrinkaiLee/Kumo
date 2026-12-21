import Foundation

/// Index by physical cluster, but filter and edit with the same ANSI IDs as
/// the 3D surface. Searching "Enter" also finds its numeric keypad variant.
struct KeyboardIndex {
    struct Group: Identifiable {
        let id: KeyboardKey.Cluster
        let title: String
        let icon: String
        let keys: [KeyboardBindingKey]
    }

    static let groups: [Group] = {
        let labels: [(KeyboardKey.Cluster, String, String)] = [
            (.typing, "主键区", "keyboard"), (.function, "功能键", "fn"),
            (.navigation, "导航键", "arrow.up.to.line"), (.arrows, "方向键", "arrow.up.and.down.and.arrow.left.and.right"),
            (.keypad, "数字键盘", "number"),
        ]
        let layout = Dictionary(grouping: KeyboardLayout.standard.keys, by: \.cluster)
        return labels.map { cluster, title, icon in
            Group(
                id: cluster, title: title, icon: icon,
                keys: (layout[cluster] ?? []).compactMap { KeyboardBindingKey($0.id) })
        }
    }()
    static let keys = groups.flatMap(\.keys)

    static func matches(_ query: String) -> [KeyboardBindingKey] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.isEmpty { return keys }
        return keys.filter { key in
            let name = key.title.lowercased()
            let code = key.id.lowercased()
            if text.count == 1 {
                return name == text || code == text || (code.hasPrefix("digit") && name.contains(text))
                    || name.hasSuffix(" " + text) || (text.first?.isLetter == false && name.contains(text))
            }
            let aliases = code.replacingOccurrences(of: "meta", with: "command")
                .replacingOccurrences(of: "alt", with: "option")
                .replacingOccurrences(of: "control", with: "ctrl")
            return name.contains(text) || code.contains(text) || aliases.contains(text)
        }
    }
}
