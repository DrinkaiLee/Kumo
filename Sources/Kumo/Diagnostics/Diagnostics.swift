import AppKit
import AtlasHardware

enum Diagnostics {
    static func loadProfile(_ path: String) throws -> ProfileFile {
        let bytes = try ProfileFile.read(URL(fileURLWithPath: path))
        let builtin = MouseLibrary.builtins.contains { item in
            let url = MouseLibrary.resources.appendingPathComponent(item.id + ".kumo.json")
            return (try? ProfileFile.read(url)) == bytes
        }
        let file = try ProfileFile(data: bytes, builtin: builtin)
        guard
            builtin
                || (file.definition.id != "generic" && !MouseLibrary.builtins.contains { $0.id == file.definition.id })
        else {
            throw ProfileError("请为外部机型选择独立编号。")
        }
        return file
    }
    static func runIfRequested(_ arguments: [String]) {
        if arguments.contains("--keyboard-status") {
            print("Keyboard mode:", LaunchOptions.editablePreview ? "preview" : "live")
            print("Accessibility:", AXIsProcessTrusted(), "Input monitoring:", ButtonProbe.inputMonitoringGranted)
            exit(0)
        }
        if let i = arguments.firstIndex(of: "--validate-profile") {
            guard arguments.indices.contains(i + 1) else {
                print("Missing .kumo.json path")
                exit(2)
            }
            do {
                let file = try loadProfile(arguments[i + 1])
                let d = file.definition
                print(
                    "OK", d.id, d.name, d.formattedSize, "actions", d.controls.filter(\.programmable).count, "targets",
                    file.shell.targets.count, "matches", d.matches.count)
                exit(0)
            } catch {
                print(error.localizedDescription)
                exit(2)
            }
        }
        if arguments.contains("--check-receivers") { exit(checkReceivers() ? 0 : 2) }
        if arguments.contains("--scan") || arguments.contains("--diagnose") {
            let mice = DeviceDiscovery.scan()
            let library = MouseLibrary()
            library.loadUserModels()
            for d in mice {
                if d.isUnresolvedReceiver {
                    print(
                        String(format: "%04X:%04X", d.vendorID, d.productID),
                        "receiver did not report a mouse, no profile selected")
                    continue
                }
                print(
                    String(format: "%04X:%04X", d.vendorID, d.productID), d.name, d.transport, d.nameSource,
                    "HID slots", d.reportedButtons ?? 0, "layout",
                    library.match(d).map { "\($0.name) / \($0.controls.filter(\.programmable).count) actions" } ?? "generic")
            }
            if arguments.contains("--diagnose") {
                for device in mice where !device.isUnresolvedReceiver {
                    print("Device", device.name, "profile", device.profileID)
                    let profile = ProfileShelf().get(device, persist: false)
                    print(
                        "Profile", profile.enabled ? "enabled" : "paused", "step", profile.scroll.step, "speed",
                        profile.scroll.speed, "duration", profile.scroll.duration, "bindings", profile.bindings.count,
                        "app rules", profile.rules.count)
                    for row in ButtonProbe.report(
                        vendorID: device.vendorID, productID: device.productID, registryID: device.id)
                    {
                        print(row)
                    }
                    guard device.isG502X || device.isG304 else { continue }
                    if let caps = HardwareCapabilities.read(device) {
                        print("Physical keys", caps.buttonCount, "notification index", caps.spyIndex ?? 0)
                        print(caps.buttons.map { "\($0.controlID) \($0.description)" }.joined(separator: ", "))
                    }
                    let sensor = HardwareStatus()
                    var value: (Int?, Int?) = (nil, nil)
                    sensor.onSample = { value = ($0, $1) }
                    sensor.start(registryID: device.id, vendorID: device.vendorID, productID: device.productID)
                    let end = ProcessInfo.processInfo.systemUptime + 3.5
                    while (value.0 == nil || value.1 == nil) && ProcessInfo.processInfo.systemUptime < end {
                        RunLoop.main.run(until: Date().addingTimeInterval(0.025))
                    }
                    sensor.stop()
                    if value == (nil, nil) {
                        print("Receiver status unavailable")
                    } else {
                        print("Receiver status", value.0.map(String.init) ?? "–", "DPI, profile", value.1.map(String.init) ?? "–")
                    }
                }
            }
            exit(mice.allSatisfy(\.isUnresolvedReceiver) ? 2 : 0)
        }
        if arguments.contains("--check-interface") {
            checkHostedInterface()
            exit(0)
        }
        if arguments.contains("--check") {
            runChecks()
            exit(0)
        }

    }
    /// Open the optional notification channel and immediately close it.
    /// No event listener, tap, remapping, or persistent hardware write.
    private static func checkReceivers() -> Bool {
        let mice = DeviceDiscovery.scan().filter { $0.isG502X || $0.isG304 }
        var success = !mice.isEmpty
        for mouse in mice {
            guard let snapshot = HardwareCapabilities.read(mouse), snapshot.supportsButtonReports else {
                print(mouse.name, "capability query unavailable")
                success = false
                continue
            }
            let session = LightspeedSession(mouse: mouse, hardware: snapshot)
            var ack: Bool?
            session.onState = { ready in ack = ready }
            session.start()
            wait { ack != nil }
            session.onState = nil
            session.stop()
            var stopped = false
            LightspeedSession.afterStops { stopped = true }
            wait { stopped }
            let same = stopped && snapshot == HardwareCapabilities.read(mouse)
            print(
                mouse.name, "slots", snapshot.buttonCount, "ACK", ack == true, "stop drained", stopped,
                "snapshot unchanged", same)
            success = success && ack == true && same
        }
        return success
    }
    private static func wait(for done: () -> Bool) {
        let limit = ProcessInfo.processInfo.systemUptime + 5
        while !done() && ProcessInfo.processInfo.systemUptime < limit {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }
}
