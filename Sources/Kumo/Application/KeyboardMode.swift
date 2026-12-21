import AppKit
import AtlasHardware
import Combine

/// Separate from the mouse driver: the keyboard can be attached first, or
/// remain connected while the mouse is asleep or its enhancement is paused.
final class KeyboardMode: ObservableObject {
    @Published private(set) var enabled = true
    @Published private(set) var exceptions = Set<String>()
    @Published private(set) var devices = [KeyboardResult]()
    @Published private(set) var magicKeyboards = Set<MagicKeyboardModel>()
    @Published private(set) var scanFailed = false
    private let enabledKey = "Kumo.keyboard.macMode"
    private let exceptionsKey = "Kumo.keyboard.exceptions"
    private let worker = DispatchQueue(label: "Kumo.keyboard", qos: .utility)
    private var defaults: UserDefaults?
    private var mapper: KeyboardMapper?
    private var preview = false
    private var asleep = false
    private var generation = 0
    private var nextCheck = 0.0
    private var pending = false

    func start(preview: Bool, defaults: UserDefaults = .standard) {
        guard mapper == nil else { return }
        self.preview = preview
        self.defaults = defaults
        enabled = defaults.object(forKey: enabledKey) as? Bool ?? true
        exceptions = Set(defaults.stringArray(forKey: exceptionsKey) ?? [])
        mapper = KeyboardMapper(defaults: defaults)
        update(retry: true)
    }

    func setEnabled(_ value: Bool) {
        guard let defaults else { return }
        enabled = value
        defaults.set(value, forKey: enabledKey)
        update(retry: true)
    }

    func include(_ model: String, _ include: Bool) {
        guard let defaults else { return }
        if include { exceptions.remove(model) } else { exceptions.insert(model) }
        defaults.set(exceptions.sorted(), forKey: exceptionsKey)
        update(retry: true)
    }

    func update(retry: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let mapper, !asleep, retry || (!pending && now >= nextCheck) else { return }
        nextCheck = now + 2
        generation &+= 1
        let token = generation
        pending = true
        worker.async { [weak self, enabled, exceptions, preview] in
            let held = !preview && !CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskAlternate]).isEmpty
            let rows = mapper.refresh(enabled: enabled, exceptions: exceptions, preview: preview,
                                      retry: retry, modifiersHeld: held)
            let magic = mapper.magicKeyboards
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                self.pending = false
                if self.magicKeyboards != magic { self.magicKeyboards = magic }
                if self.scanFailed != (rows == nil) { self.scanFailed = rows == nil }
                // Identical keyboards share one user preference. Display any
                // write failure even when another copy of the same model works.
                let byModel = Dictionary(grouping: rows ?? [], by: \.modelID)
                let unique = byModel.keys.sorted().compactMap { id -> KeyboardResult? in
                    let group = byModel[id] ?? []
                    return group.first { $0.status != .applied } ?? group.first
                }
                if self.devices != unique { self.devices = unique }
            }
        }
    }

    func suspend() {
        guard let mapper, !preview else { return }
        generation &+= 1
        asleep = true
        pending = false
        // Finish restoring before termination or a fast user switch. No
        // keyboard interception is installed and no key events are posted.
        worker.sync { _ = mapper.refresh(enabled: false, exceptions: [], preview: false) }
    }

    func resume() {
        asleep = false
        update(retry: true)
    }

    func stop() {
        suspend()
        generation &+= 1
        mapper = nil
        defaults = nil
    }
}
