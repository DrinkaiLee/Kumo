import AppKit

/// A read-only snapshot of the global mouse settings supported by Kumo.
struct PreferenceBridge {
    let smooth, smoothVertical, smoothHorizontal: Bool
    let reverse, reverseVertical, reverseHorizontal: Bool
    let step, speed, duration: Double
    let dash, toggle, block: String
    let middle, back, forward: String

    // Compatibility domains identify the standard and locally built helpers.
    // Do not rely on display names, executable names or the OS language.
    private static let domains = ["com.caldis.Mos", "local.mos.wps.shiftwheel.trial1"]
    static var runningTool: NSRunningApplication? {
        // The session heartbeat runs on the event tap thread. Query only
        // known conflicts instead of fetching every process's dynamic state.
        for id in domains {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
                $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated
            }) { return app }
        }
        return nil
    }
    static var running: Bool { runningTool != nil }
    private static var installedID: String? {
        if let id = runningTool?.bundleIdentifier { return id }
        return domains.reversed().first { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
            return url.deletingLastPathComponent().path == "/Applications"
        }
    }

    static func values() -> [String: Any]? {
        let keys = [
            "smooth", "smoothVertical", "smoothHorizontal", "reverse", "reverseVertical",
            "reverseHorizontal", "step", "speed", "duration", "dash", "toggle", "block",
            "buttonBindings", "optionsExist", "applications", "allowlist", "deadZone", "smoothSimTrackpad",
            "scrollFrameSync", "scrollTimeNormalization", "scrollScreenFrameClock",
        ]
        guard let id = installedID, id != Bundle.main.bundleIdentifier,
            let values = CFPreferencesCopyMultiple(
                keys as CFArray, id as CFString,
                kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any],
            values.keys.contains(where: { $0 != "optionsExist" })
        else { return nil }
        return values
    }
    static func read() -> PreferenceBridge? {
        values().map(PreferenceBridge.init)
    }

    private init(_ values: [String: Any]) {
        smooth = values["smooth"] as? Bool ?? true
        smoothVertical = values["smoothVertical"] as? Bool ?? true
        smoothHorizontal = values["smoothHorizontal"] as? Bool ?? true
        reverse = values["reverse"] as? Bool ?? true
        reverseVertical = values["reverseVertical"] as? Bool ?? true
        reverseHorizontal = values["reverseHorizontal"] as? Bool ?? true
        step = values["step"] as? Double ?? 33.6
        speed = values["speed"] as? Double ?? 2.7
        duration = values["duration"] as? Double ?? 4.35

        func modifier(_ key: String, default fallback: String) -> String {
            // A saved profile omits the key when the user clears a binding.
            guard let value = values[key] else { return values["optionsExist"] == nil ? fallback : "off" }
            var code = value as? Int
            if let data = value as? Data,
                let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                event["type"] as? String == "keyboard"
            {
                code = event["code"] as? Int
            }
            switch code {
            case 54, 55: return "command"
            case 56, 60: return "shift"
            case 58, 61: return "option"
            case 59, 62: return "control"
            default: return "off"
            }
        }
        dash = modifier("dash", default: "option")
        toggle = modifier("toggle", default: "shift")
        block = modifier("block", default: "command")

        var buttons = [Int: String]()
        if let data = values["buttonBindings"] as? Data,
            let bindings = try? JSONSerialization.jsonObject(with: data) as? [Any]
        {
            for case let binding as [String: Any] in bindings {
                guard binding["isEnabled"] as? Bool == true,
                    let event = binding["triggerEvent"] as? [String: Any],
                    event["type"] as? String == "mouse",
                    let code = event["code"] as? Int, (2...4).contains(code),
                    event["modifiers"] == nil || event["modifiers"] as? Int == 0,
                    let name = binding["systemShortcutName"] as? String
                else { continue }
                buttons[code] = Self.action(name)
            }
        }
        middle = buttons[2] ?? "native"
        back = buttons[3] ?? "native"
        forward = buttons[4] ?? "native"
    }

    static func migratable(_ name: String) -> Bool { action(name) != "native" }
    static func action(_ name: String) -> String {
        switch name {
        case "navigateBack": return "back"
        case "navigateForward": return "forward"
        case "switchTabLeft": return "previousTab"
        case "switchTabRight": return "nextTab"
        case "newTab", "closeTab", "reopenTab", "copy", "paste", "undo", "redo", "selectAll",
            "find", "reload", "resetZoom", "previousTab", "nextTab":
            return name
        default: break
        }
        // Do not turn system accessibility zoom into application zoom.
        // Native mouse clicks (including mouseBackClick) are not keyboard navigation.
        guard name.hasPrefix("custom::") else { return "native" }
        var parts = name.dropFirst("custom::".count).split(separator: ":", omittingEmptySubsequences: false)
        if parts.first == "keyboard" { parts.removeFirst() }
        guard parts.count == 2, let code = Int(parts[0]), let flags = UInt(parts[1]) else { return "native" }
        let relevant: NSEvent.ModifierFlags = [.command, .shift, .option, .control, .function]
        switch NSEvent.ModifierFlags(rawValue: flags).intersection(relevant) {
        case .command:
            return [
                33: "back", 30: "forward", 123: "back", 124: "forward", 17: "newTab",
                13: "closeTab", 8: "copy", 9: "paste", 6: "undo", 0: "selectAll", 3: "find",
                15: "reload", 24: "zoomIn", 27: "zoomOut", 29: "resetZoom",
            ][code] ?? "native"
        case [.command, .shift]:
            return [
                17: "reopenTab", 6: "redo", 33: "previousTab", 30: "nextTab",
                123: "previousTab", 124: "nextTab", 24: "zoomIn",
            ][code] ?? "native"
        case [.command, .option]:
            return [123: "previousTab", 124: "nextTab"][code] ?? "native"
        case .control where code == 48: return "nextTab"
        case [.control, .shift] where code == 48: return "previousTab"
        default: return "native"
        }
    }

    static func selfCheck() {
        let bindings = """
            [
              {"triggerEvent":{"type":"mouse","code":2,"modifiers":1},"isEnabled":true,"systemShortcutName":"copy"},
              {"triggerEvent":{"type":"mouse","code":2},"isEnabled":false,"systemShortcutName":"paste"},
              {"triggerEvent":{"type":"mouse","code":3,"modifiers":0},"isEnabled":true,"systemShortcutName":"custom::33:1048576"},
              {"triggerEvent":{"type":"mouse","code":4},"isEnabled":true,"systemShortcutName":"custom::30:1048576"}
            ]
            """
        let sample = PreferenceBridge([
            "optionsExist": "optionsExist", "reverse": false, "speed": 3.1,
            "dash": 61, "toggle": Data(#"{"type":"keyboard","code":56}"#.utf8),
            "buttonBindings": Data(bindings.utf8),
        ])
        precondition(!sample.reverse && sample.speed == 3.1 && sample.step == 33.6 && sample.duration == 4.35)
        precondition(sample.dash == "option" && sample.toggle == "shift" && sample.block == "off")
        precondition(sample.middle == "native" && sample.back == "back" && sample.forward == "forward")
        precondition(action("mouseBackClick") == "native" && action("navigateBack") == "back")
        precondition(action("custom::keyboard:17:1179648") == "reopenTab")
        precondition(action("custom::mouse:33:1048576") == "native")
        precondition(action("zoomIn") == "native" && action("custom::24:1048576") == "zoomIn")
    }
}
