import AppKit
import AtlasHardware

struct LaunchOptions {
    let arguments: [String]

    // A launch argument must never turn a production install into a writable
    // fixture session. Only the separately signed preview has this identity.
    static let editablePreview = Bundle.main.bundleIdentifier == "local.kumo.KumoEditPreview"

    static func sampleDevices(_ fixture: String = "both") -> [DetectedMouse] {
        let models = [("g304", 0xc53f, "G304 LIGHTSPEED"), ("g502", 0xc547, "G502 X LIGHTSPEED")]
        return models.filter { fixture == "both" || $0.0 == fixture }.map { m in
            DeviceDiscovery.identify(
                id: m.0, vendorID: 0x046d, productID: m.1, product: "USB Receiver", transport: "USB",
                buttons: 16, pairedName: m.2)
        }
    }

    func value(_ key: String) -> String? {
        guard let i = arguments.firstIndex(of: key), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }
    var output: String? { value("--snapshot") }
    func selectKeyboard(in state: AtlasState) {
        guard value("--workspace") == "keyboard" else { return }
        state.selectWorkspace(.keyboard)
        if let raw = value("--keyboard"), let model = KeyboardVariant(rawValue: raw) { state.keyboardView.select(model) }
        if arguments.contains("--keys-only") { state.keyboardView.togglePalmRest() }
        if let raw = value("--layer"), let layer = KeyboardLayer(rawValue: raw) {
            state.keyboardView.show(layer)
        }
        if let raw = value("--switch"), let kind = SwitchKind(rawValue:raw) { state.keyboardView.kind = kind }
        if arguments.contains("--expand") { state.keyboardView.toggleExpansion() }
    }
    func render(in window: NSWindow, state: AtlasState) {
        if let output {
            if let file = value("--profile") {
                do {
                    let profile = try Diagnostics.loadProfile(file)
                    state.apply([])
                    state.library.remember(profile)
                    state.showModel(profile.definition.id)
                } catch {
                    print(error.localizedDescription)
                    exit(2)
                }
            } else if arguments.contains("--offline") || value("--workspace") == "keyboard" {
                state.apply([])
            } else if let fixture = value("--fixture"), ["g304", "g502", "both"].contains(fixture) {
                state.apply(Self.sampleDevices(fixture))
            } else if arguments.contains("--generic") {
                state.apply([
                    DeviceDiscovery.identify(
                        id: "fixture", vendorID: 0, productID: 0, product: "HID Mouse", transport: "USB", buttons: 5,
                        pairedName: nil)
                ])
            } else {
                state.apply(DeviceDiscovery.scan())
                if let key = value("--device") {
                    guard
                        let d = state.devices.first(where: {
                            (key == "g304" && $0.isG304) || (key == "g502" && $0.isG502X)
                        })
                    else {
                        print("Requested mouse is not connected")
                        exit(2)
                    }
                    state.switchDevice(d)
                }
                if !arguments.contains("--model") {
                    if let device = state.device, let caps = HardwareCapabilities.read(device) {
                        state.input.seedHardware(caps)
                    }
                    state.observeStatus()
                }
            }
            if let model = value("--model") {
                guard state.library.definition(model) != nil else {
                    print("Unknown model")
                    exit(2)
                }
                state.showModel(model)
            }
            if value("--workspace") == "keyboard" {
                selectKeyboard(in: state)
                state.keyboardView.prepare(synchronously: true)
            }
            if let pose = value("--pose"), let preset = Pose.allCases.first(where: { String(describing: $0) == pose }) {
                state.selectCamera(preset)
            }
            if arguments.contains("--panel"), let tab = value("--panel") {
                if tab == "settings" {
                    state.openSettings(value("--section").flatMap(SettingsSection.init(rawValue:)) ?? .general)
                } else if tab == "scroll" { state.tab = .scroll }
            }
            if arguments.contains("--hide-sidebar") { state.toggleSidebar() }
            if let id = value("--key") {
                state.locate(id, fromList: true)
                state.hover = id
            }
            if value("--fixture") != nil && arguments.contains("--sample-status") && state.supportsReceiverStatus {
                state.sample(1600, 1)
            }
            if arguments.contains("--test-preview") {
                state.testing = true
                state.direct = true
                state.sample(800, 1)
                state.event("G4", true)
                state.event("G4", false)
                state.sample(1200, 1)
            }
            if arguments.contains("--no-labels") { state.toggleLabels() }
            if arguments.contains("--no-grid") { state.grid = false }
            if arguments.contains("--no-xray") { state.hidden = false }
            if arguments.contains("--wheel") { state.more = true }
            window.contentView?.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                guard let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else { exit(2) }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                guard let data = bitmap.representation(using: .png, properties: [:]) else { exit(2) }
                do {
                    try data.write(to: URL(fileURLWithPath: output))
                    print(state.workspace == .keyboard ? state.keyboardView.variant.title : state.heading, view.bounds.size)
                } catch {
                    print(error)
                    exit(2)
                }
                exit(0)
            }
            return
        }

    }
}
