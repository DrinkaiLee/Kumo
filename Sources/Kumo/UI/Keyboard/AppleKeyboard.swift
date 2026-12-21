import Foundation

/// The key map, legends, Metal mesh and CPU picking all use the same physical coordinates.
/// Only the alphabetic rows are shared with the 104-key board.
struct AppleKeyboard {
    let variant: KeyboardVariant
    let keys: [KeyboardKey]
    let shell: Shell

    init(_ variant: KeyboardVariant, palmRest: Bool) {
        let deck = AppleDeck(model: variant, palmRest: palmRest)
        self.variant = variant
        keys = Self.keyMap(variant, deck)
        var shell = deck.makeShell()
        for key in keys { shell.addAppleKey(key, touchID: variant.touchID) }
        shell.finish()
        self.shell = shell
    }

    private static func keyMap(_ variant: KeyboardVariant, _ deck: AppleDeck) -> [KeyboardKey] {
        let full = variant.fullSize
        let top = variant.shortRow ? 0.64 : 1.0
        let px = deck.pitchX
        let py = deck.pitchY
        let replacements = [
            "Tab": "tab", "Backspace": "delete", "Enter": "return", "CapsLock": "caps lock",
            "ShiftLeft": "shift", "ShiftRight": "shift", "Esc": "esc", "Fn": "fn",
            "ControlLeft": "control", "ControlRight": "control", "MetaLeft": "command",
            "MetaRight": "command", "AltLeft": "option", "AltRight": "option", "Space": "",
            "PrintScreen": "F13", "ScrollLock": "F14", "Pause": "F15",
            "NumLock": "clear", "PadDivide": "/", "PadMultiply": "*", "PadSubtract": "−",
            "PadAdd": "+", "PadEnter": "enter", "PadDecimal": ".", "PadEqual": "=",
            "PageUp": "page up", "PageDown": "page down", "Delete": "delete", "Home": "home", "End": "end",
        ]
        var keys: [KeyboardKey] = []
        func add(
            _ id: String, _ group: KeyboardKey.Cluster, _ x: Double, _ y: Double,
            _ width: Double = 1, _ height: Double = 1, legend: String? = nil
        ) {
            let cy = deck.fieldY + (y + height / 2) * py
            let cx = deck.fieldX + (x + width / 2) * px
            let origin = Point3(cx, cy, deck.height(at: cy) + 1.28)
            let text = replacements[id] ?? legend ?? id
            keys.append(
                KeyboardKey(
                    id: id, legend: text, cluster: group, x: x, y: y, width: width,
                    height: height, lowProfile: .init(origin: origin, slope: deck.slope, pitchX: px, pitchY: py)))
        }
        let esc = 1.5
        add("Esc", .function, 0, 0, esc, top)
        if variant != .pro13 {
            let span = (14 - esc) / 12
            for i in 0..<12 { add("F\(i+1)", .function, esc + Double(i) * span, 0, span, top) }
        }
        add(variant.touchID ? "TouchID" : "Lock", .function, 14, 0, 1, top)
        for k in KeyboardLayout.standard.keys where k.cluster == .typing && k.y < 5.5 {
            add(k.id, .typing, k.x, k.y - 1.5 + top, k.width, 1, legend: k.legend)
        }
        let bottom = top + 4
        if full {
            let widths: [(String, Double)] = [
                ("ControlLeft", 1.5), ("AltLeft", 1.25), ("MetaLeft", 1.5),
                ("Space", 6.5), ("MetaRight", 1.5), ("AltRight", 1.25), ("ControlRight", 1.5),
            ]
            var x = 0.0
            for (id, w) in widths {
                add(id, .typing, x, bottom, w)
                x += w
            }
            let nav = 15.2
            let pad = 18.4
            for (i, id) in ["PrintScreen", "ScrollLock", "Pause"].enumerated() {
                add(id, .function, nav + Double(i), 0, 1, top)
            }
            for i in 0..<4 { add("F\(16+i)", .function, pad + Double(i), 0, 1, top) }
            for (i, id) in ["Fn", "Home", "PageUp", "Delete", "End", "PageDown"].enumerated() {
                add(id, .navigation, nav + Double(i % 3), top + Double(i / 3))
            }
            add("Up", .arrows, nav + 1, bottom - 1)
            for (i, id) in ["Left", "Down", "Right"].enumerated() { add(id, .arrows, nav + Double(i), bottom) }
            let digits = [
                ["NumLock", "PadEqual", "PadDivide", "PadMultiply"], ["Pad7", "Pad8", "Pad9", "PadSubtract"],
                ["Pad4", "Pad5", "Pad6", "PadAdd"], ["Pad1", "Pad2", "Pad3", "PadEnter"],
            ]
            for (r, row) in digits.enumerated() {
                for (i, id) in row.enumerated() {
                    add(
                        id, .keypad, pad + Double(i), top + Double(r), 1, id == "PadEnter" ? 2 : 1,
                        legend: String(id.suffix(1)))
                }
            }
            add("Pad0", .keypad, pad, bottom, 2, 1, legend: "0")
            add("PadDecimal", .keypad, pad + 2, bottom)
        } else {
            add("Fn", .typing, 0, bottom)
            add("ControlLeft", .typing, 1, bottom)
            add("AltLeft", .typing, 2, bottom)
            add("MetaLeft", .typing, 3, bottom, 1.25)
            add("Space", .typing, 4.25, bottom, 5.5)
            add("MetaRight", .typing, 9.75, bottom, 1.25)
            add("AltRight", .typing, 11, bottom)
            let half = variant.laptop
            add("Left", .arrows, 12, bottom + (half ? 0.5 : 0), 1, half ? 0.5 : 1)
            add("Up", .arrows, 13, bottom, 1, 0.5)
            add("Down", .arrows, 13, bottom + 0.5, 1, 0.5)
            add("Right", .arrows, 14, bottom + (half ? 0.5 : 0), 1, half ? 0.5 : 1)
        }
        return keys
    }
}

extension Shell {
    fileprivate mutating func addAppleKey(_ key: KeyboardKey, touchID: Bool) {
        let start = points.count
        defer { travelRanges[key.id] = [start..<points.count] }
        let origin = key.labelCenter
        let w = key.mmWidth - 1.85
        let h = key.mmHeight - (key.height <= 0.5 ? 1.25 : 1.85)
        func outline(_ width: Double, _ height: Double, _ radius: Double, _ z: Double) -> [Point3] {
            roundedBox(0, 0, width, height, radius).map { x, y in
                origin + Point3(x, y, z + key.pitch * y)
            }
        }
        let radius = min(2.95, h * 0.3)
        loft(
            [
                (outline(w, h, radius, -1.18), .section),
                (outline(w - 0.5, h - 0.5, radius - 0.2, 0), .control),
            ], key: key.id, crown: origin)
        targets[key.id] = origin
        if key.id == "TouchID" && touchID {
            let diameter = min(w, h) * 0.82
            line(outline(diameter, diameter, diameter / 2, 0.06), .control, key.id, loop: true)
            line(outline(diameter - 1.35, diameter - 1.35, (diameter - 1.35) / 2, 0.05), .detail, key.id, loop: true)
        } else if ["F", "J", "Pad5"].contains(key.id) {
            let ridge = origin + Point3(0, 5.8, key.pitch * 5.8 + 0.08)
            line([ridge - Point3(1.7, 0, 0), ridge + Point3(1.7, 0, 0)], .control, key.id)
        } else if key.id == "CapsLock" {
            let bulb = outline(1.35, 1.35, 0.675, 0.08).map { $0 + Point3(4 - w / 2, -4, -4 * key.pitch) }
            line(bulb, .seam, key.id, loop: true)
        }
    }
}
