import Foundation

/// Positions are measured from the top left of the switch field, in key units.
struct KeyboardKey: Codable {
    enum Cluster: String, Codable { case typing, function, navigation, arrows, keypad, media }
    let id: String
    let legend: String
    let cluster: Cluster
    let x, y, width, height: Double

    struct LowProfile: Codable {
        let origin: Point3
        let slope, pitchX, pitchY: Double
    }
    var lowProfile: LowProfile?
    var mmWidth: Double { width * (lowProfile?.pitchX ?? KeyboardLayout.unit) }
    var mmHeight: Double { height * (lowProfile?.pitchY ?? KeyboardLayout.unit) }
    var bounds: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    var row: Int { y == 0 ? 0 : Int(y) }
}

enum KeyboardLayout: Int {
    case ansi104 = 104, extended108 = 108
    static let standard = Self.ansi104
    static let unit = 19.05
    static let columns = 22.5
    static let rows = 6.5
    // Keep the immutable key geometry and legends out of hit tests and row rendering.
    private static let ansiKeys = Self.ansi104.makeKeys()
    private static let extendedKeys = Self.extended108.makeKeys()
    var keys: [KeyboardKey] { self == .ansi104 ? Self.ansiKeys : Self.extendedKeys }

    private func makeKeys() -> [KeyboardKey] {
        var result = [KeyboardKey]()
        // Explicit IDs keep left/right modifiers and keypad digits distinct.
        func row(_ cluster: KeyboardKey.Cluster, _ y: Double, _ items: [String], x: Double = 0,
                 widths: [String: Double] = [:], doubleHeight: Set<String> = []) {
            var next = x
            for token in items {
                let parts = token.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let id = String(parts[0])
                let w = widths[id] ?? 1
                result.append(KeyboardKey(
                    id: id, legend: String(parts.last!), cluster: cluster, x: next, y: y,
                    width: w, height: doubleHeight.contains(id) ? 2 : 1))
                next += w
            }
        }
        row(.function, 0, ["Esc"])
        for group in 0..<3 {
            row(.function, 0, (1...4).map { "F\(group * 4 + $0)" }, x: 2 + 4.5 * Double(group))
        }
        row(.navigation, 0, ["PrintScreen=PrtSc", "ScrollLock=ScrLk", "Pause"], x: 15.25)
        if self == .extended108 {
            row(.media, 0, ["MediaTrackPrevious", "MediaPlayPause", "MediaTrackNext", "Mute"], x: 18.5)
        }

        row(.typing, 1.5, [
            "Backquote=\u{60}~", "Digit1=1!", "Digit2=2@", "Digit3=3#", "Digit4=4$", "Digit5=5%",
            "Digit6=6^", "Digit7=7&", "Digit8=8*", "Digit9=9(", "Digit0=0)", "Minus=-_",
            "Equal==+", "Backspace"
        ], widths: ["Backspace": 2])
        row(.typing, 2.5, [
            "Tab", "Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P",
            "LeftBracket=[{", "RightBracket=]}", "Backslash=\\|"
        ], widths: ["Tab": 1.5, "Backslash": 1.5])
        row(.typing, 3.5, [
            "CapsLock=Caps Lock", "A", "S", "D", "F", "G", "H", "J", "K", "L",
            "Semicolon=;:", "Quote='\"", "Enter"
        ], widths: ["CapsLock": 1.75, "Enter": 2.25])
        row(.typing, 4.5, [
            "ShiftLeft=Shift", "Z", "X", "C", "V", "B", "N", "M", "Comma=,<", "Period=.>",
            "Slash=/?", "ShiftRight=Shift"
        ], widths: ["ShiftLeft": 2.25, "ShiftRight": 2.75])
        row(.typing, 5.5, [
            "ControlLeft=Ctrl", "MetaLeft=Win", "AltLeft=Alt", "Space=", "AltRight=Alt",
            "MetaRight=Win", "Menu", "ControlRight=Ctrl"
        ], widths: [
            "ControlLeft": 1.25, "MetaLeft": 1.25, "AltLeft": 1.25, "Space": 6.25,
            "AltRight": 1.25, "MetaRight": 1.25, "Menu": 1.25, "ControlRight": 1.25
        ])
        row(.navigation, 1.5, ["Insert=Ins", "Home", "PageUp=PgUp"], x: 15.25)
        row(.navigation, 2.5, ["Delete=Del", "End", "PageDown=PgDn"], x: 15.25)
        row(.arrows, 4.5, ["Up"], x: 16.25)
        row(.arrows, 5.5, ["Left", "Down", "Right"], x: 15.25)

        row(.keypad, 1.5, ["NumLock=Num", "PadDivide=/", "PadMultiply=*", "PadSubtract=−"], x: 18.5)
        row(.keypad, 2.5, ["Pad7=7", "Pad8=8", "Pad9=9", "PadAdd=+"], x: 18.5, doubleHeight: ["PadAdd"])
        row(.keypad, 3.5, ["Pad4=4", "Pad5=5", "Pad6=6"], x: 18.5)
        row(.keypad, 4.5, ["Pad1=1", "Pad2=2", "Pad3=3", "PadEnter=Enter"], x: 18.5, doubleHeight: ["PadEnter"])
        row(.keypad, 5.5, ["Pad0=0", "PadDecimal=."], x: 18.5, widths: ["Pad0": 2])
        return result
    }

    func validate() {
        let keys = self.keys
        let counts = Dictionary(grouping: keys, by: \.cluster).mapValues(\.count)
        var expected: [KeyboardKey.Cluster: Int] = [.typing: 61, .function: 13, .navigation: 9, .arrows: 4, .keypad: 17]
        if self == .extended108 { expected[.media] = 4 }
        precondition(counts == expected)
        precondition(keys.count == rawValue && Set(keys.map(\.id)).count == rawValue)
        let field = CGRect(x: 0, y: 0, width: Self.columns, height: Self.rows)
        for (i, key) in keys.enumerated() {
            precondition(field.contains(key.bounds))
            for other in keys.dropFirst(i + 1) {
                let overlap = key.bounds.intersection(other.bounds)
                precondition(overlap.isEmpty, "Overlapping caps: \(key.id), \(other.id)")
            }
        }
        precondition(indicators.count == 3 && Set(indicators.map(\.key)) == ["NumLock", "CapsLock", "ScrollLock"])
        for lamp in indicators {
            precondition(keys.contains { $0.id == lamp.key })
            precondition(!keys.contains { $0.bounds.contains(lamp.position) })
            if self == .ansi104 {
                precondition(CGRect(x: 18.5, y: 0, width: 4, height: 1).contains(lamp.position))
            }
        }
    }

    /// These lenses are part of the case, independent from the lock switches.
    struct Indicator {
        let key: String
        let label: String
        let position: CGPoint
        let width, height: Double
        var center: SIMD2<Double> {
            SIMD2(position.x - KeyboardLayout.columns / 2, position.y - KeyboardLayout.rows / 2) * KeyboardLayout.unit
        }
    }

    var indicators: [Indicator] {
        let names = [("NumLock", "Num Lock"), ("CapsLock", "Caps Lock"), ("ScrollLock", "Scroll Lock")]
        return names.enumerated().map { i, name in
            let offset = Double(i - 1)
            if self == .ansi104 {
                return Indicator(key: name.0, label: name.1, position: CGPoint(x: 20.5 + 1.28 * offset, y: 0.29),
                                 width: 6.1, height: 2.55)
            }
            return Indicator(key: name.0, label: "", position: CGPoint(x: 16.75 + offset * 11 / Self.unit, y: 3.86),
                             width: 5.6, height: 1.9)
        }
    }
}
