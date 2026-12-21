import Foundation
import IOKit.hid
import IOKit.hidsystem

/// An external keyboard can report Apple's USB ID in either firmware layout.
/// Inspect the physical device's manufacturer as well as the service identity.
struct KeyboardIdentity {
    let vendor: Int
    let product: Int
    let name: String
    let maker: String
    let transport: String
    let builtIn: Bool
    let virtual: Bool

    var eligible: Bool {
        let link = transport.lowercased().filter { $0.isLetter }
        guard !builtIn, !virtual, ["usb", "bluetooth", "bluetoothlowenergy", "ble"].contains(link) else { return false }
        let brand = maker.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let title = name.lowercased()
        guard !brand.contains("apple"), !title.contains("apple "), !title.contains("magic keyboard"),
            !title.contains("妙控键盘"), !title.contains("virtual"), !title.contains("internal keyboard")
        else { return false }
        // Gaming receivers also expose a full keyboard descriptor for macros.
        if vendor == 0x046d && DeviceDiscovery.receivers.contains(product) { return false }
        if vendor == 0x004c && link != "usb" { return false }
        if vendor == 0x05ac || vendor == 0 {
            // Unknown or generic labels cannot disambiguate an Apple VID.
            return !["", "unknown", "generic", "keyboard", "usb", "usb keyboard", "manufacturer"].contains(brand)
        }
        return true
    }

    // Some third-party keyboards spoof the Apple VID. Require a known PID
    // and corroborating branding. Never use the chosen preview as HID input.
    var magicModel: MagicKeyboardModel? {
        guard !builtIn, !virtual, !eligible, [0x05ac, 0x004c].contains(vendor),
            maker.localizedCaseInsensitiveContains("Apple") || name.localizedCaseInsensitiveContains("Magic Keyboard")
                || name.contains("妙控键盘") else { return nil }
        switch product {
        case 0x0267, 0x029c, 0x0320: return .compact
        case 0x029a, 0x0321: return .compactTouch
        case 0x026c: return .numeric
        case 0x029f, 0x0322: return .numericTouch
        default: return nil
        }
    }

    var modelID: String { "\(vendor):\(product):\(maker.lowercased()):\(name.lowercased())" }
    var label: String {
        if maker.isEmpty || name.localizedCaseInsensitiveContains(maker) { return name }
        return maker + " · " + name
    }
}

enum KeyboardMapping {
    typealias Entry = [String: UInt64]
    static let source = kIOHIDKeyboardModifierMappingSrcKey
    static let destination = kIOHIDKeyboardModifierMappingDstKey
    // USB keyboard page 0x07, left Alt/GUI, right Alt/GUI.
    static let swap: [Entry] = [0xE2, 0xE3, 0xE6, 0xE7].map { (usage: UInt64) in
        [source: 0x700000000 | usage, destination: 0x700000000 | (usage ^ 1)]
    }
    private static let keys = Set(swap.compactMap { $0[source] })

    static func conflicts(_ entries: [Entry]) -> Bool {
        entries.contains { entry in
            guard let from = entry[source], let to = entry[destination] else { return true }
            return from != to && (keys.contains(from) || keys.contains(to))
        }
    }

    // Re-read before restoring. Never restore a snapshot on top of a new
    // mapping written by another utility. Remove just the pairs we installed.
    static func removingSwap(from entries: [Entry]) -> [Entry] {
        entries.filter { !swap.contains($0) }
    }

    static func containsSwap(_ entries: [Entry]) -> Bool {
        swap.allSatisfy(entries.contains)
    }
}

package enum MagicKeyboardModel: Hashable {
    case compact, compactTouch, numeric, numericTouch
}

package struct KeyboardResult: Equatable {
    package enum Status: Equatable {
        case applied, preview, skipped, conflict, failed, restoreFailed, waiting
    }
    package let modelID: String
    package let name: String
    package let status: Status
}

/// All reads and writes go to a specific keyboard service, never the
/// system-wide client. The mapper is confined to a single serial queue.
package final class KeyboardMapper {
    private let defaults: UserDefaults
    private let journalKey = "Kumo.keyboard.owned.v1"
    private let boot: String
    private var owned: Set<String>
    package private(set) var magicKeyboards = Set<MagicKeyboardModel>()
    private var denied = Set<UInt64>()

    package init(defaults: UserDefaults) {
        self.defaults = defaults
        var bytes = [CChar](repeating: 0, count: 64)
        var length = bytes.count
        let ok = sysctlbyname("kern.bootsessionuuid", &bytes, &length, nil, 0) == 0
        boot = (ok ? String(cString: bytes) : UUID().uuidString) + "/"
        // Recover our own pairs after a crash, but never claim mappings on
        // a different boot or on a device that merely shares a product ID.
        let prefix = boot
        owned = Set((defaults.stringArray(forKey: journalKey) ?? []).filter { $0.hasPrefix(prefix) })
    }

    package func refresh(enabled: Bool, exceptions: Set<String>, preview: Bool,
                         retry: Bool = false, modifiersHeld: Bool = false) -> [KeyboardResult]? {
        if retry { denied.removeAll() }
        magicKeyboards.removeAll(keepingCapacity: true)
        let system = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        guard let services = IOHIDEventSystemClientCopyServices(system) as? [IOHIDServiceClient] else { return nil }
        let before = owned
        var present = Set<String>()
        var results = [KeyboardResult]()
        for service in services where IOHIDServiceClientConformsTo(service, 1, 6) != 0 {
            guard let port = KeyboardPort(service) else { continue }
            if let magic = port.identity.magicModel {
                magicKeyboards.insert(magic)
                continue
            }
            guard port.identity.eligible, enabled || !owned.isEmpty else { continue }
            let token = boot + String(port.id)
            present.insert(token)
            let selected = enabled && !exceptions.contains(port.identity.modelID)
            let status = reconcile(port, token: token, selected: selected, preview: preview, held: modifiersHeld)
            results.append(KeyboardResult(modelID: port.identity.modelID, name: port.identity.label, status: status))
        }
        if !preview {
            owned.formIntersection(present)
            if before != owned { defaults.set(owned.sorted(), forKey: journalKey) }
        }
        return results.sorted { $0.modelID < $1.modelID }
    }

    func reconcile(_ port: KeyboardMappingPort, token: String, selected: Bool,
                   preview: Bool, held: Bool) -> KeyboardResult.Status {
        if preview { return selected ? .preview : .skipped }
        if !selected && !owned.contains(token) { return .skipped }
        guard let current = port.entries(kIOHIDUserKeyUsageMapKey) else {
            return owned.contains(token) ? .restoreFailed : .failed
        }
        let original = KeyboardMapping.removingSwap(from: current)
        let system = port.entries(kIOHIDKeyboardModifierMappingPairsKey)
        let conflict = system.map(KeyboardMapping.conflicts) ?? true
        if owned.contains(token) {
            if selected && !conflict && KeyboardMapping.containsSwap(current) { return .applied }
            if current != original {
                if held { return .waiting }
                guard port.replace(original) else { return .restoreFailed }
            }
            owned.remove(token)
            if !selected { return .skipped }
        }
        guard !conflict, !KeyboardMapping.conflicts(original), current == original else { return .conflict }
        if held { return .waiting }
        guard !denied.contains(port.id) else { return .failed }
        guard port.replace(original + KeyboardMapping.swap) else {
            denied.insert(port.id)
            return .failed
        }
        owned.insert(token)
        return .applied
    }
}

protocol KeyboardMappingPort {
    var id: UInt64 { get }
    func entries(_ key: String) -> [KeyboardMapping.Entry]?
    func replace(_ value: [KeyboardMapping.Entry]) -> Bool
}

private struct KeyboardPort: KeyboardMappingPort {
    let service: IOHIDServiceClient
    let id: UInt64
    let identity: KeyboardIdentity

    init?(_ service: IOHIDServiceClient) {
        func get(_ key: String) -> Any? { IOHIDServiceClientCopyProperty(service, key as CFString) }
        guard get(kIOHIDPrimaryUsagePageKey) as? Int == 1, get(kIOHIDPrimaryUsageKey) as? Int == 6,
              let registry = IOHIDServiceClientGetRegistryID(service) as? NSNumber,
              let transport = get(kIOHIDTransportKey) as? String else { return nil }
        self.service = service
        id = registry.uint64Value
        let node = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
        guard node != 0 else { return nil }
        defer { IOObjectRelease(node) }
        func parent(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(node, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }
        func marked(_ key: String) -> Bool {
            (get(key) as? NSNumber)?.boolValue == true || (parent(key) as? NSNumber)?.boolValue == true
        }
        identity = KeyboardIdentity(
            vendor: get(kIOHIDVendorIDKey) as? Int ?? 0, product: get(kIOHIDProductIDKey) as? Int ?? 0,
            name: get(kIOHIDProductKey) as? String ?? "外接键盘",
            maker: parent("USB Vendor Name") as? String ?? parent(kIOHIDManufacturerKey) as? String ?? "",
            transport: transport, builtIn: marked(kIOHIDBuiltInKey),
            virtual: marked("VirtualHIDevice") || marked("IsVirtualDevice"))
    }

    func entries(_ key: String) -> [KeyboardMapping.Entry]? {
        guard let raw = IOHIDServiceClientCopyProperty(service, key as CFString) else { return [] }
        return raw as? [KeyboardMapping.Entry]
    }

    func replace(_ value: [KeyboardMapping.Entry]) -> Bool {
        guard IOHIDServiceClientSetProperty(service, kIOHIDUserKeyUsageMapKey as CFString, value as CFArray),
              let readback = entries(kIOHIDUserKeyUsageMapKey) else { return false }
        return value.count == readback.count && value.allSatisfy(readback.contains)
    }
}
