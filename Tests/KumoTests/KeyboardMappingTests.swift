@testable import AtlasHardware
import Foundation
import IOKit.hid
import IOKit.hidsystem
import Testing

struct KeyboardMappingTests {
    private func keyboard(_ vendor: Int, _ maker: String, product: Int = 1, name: String = "Keyboard",
                          link: String = "USB", builtIn: Bool = false, virtual: Bool = false) -> KeyboardIdentity {
        KeyboardIdentity(vendor: vendor, product: product, name: name, maker: maker, transport: link,
                         builtIn: builtIn, virtual: virtual)
    }

    @Test func skipsBuiltInAppleAndMouseReceivers() {
        #expect(!keyboard(0, "Apple", link: "FIFO", builtIn: true).eligible)
        #expect(!keyboard(123, "Test", builtIn: true).eligible)
        #expect(!keyboard(123, "Test", virtual: true).eligible)
        #expect(!keyboard(0x05ac, "Apple Inc.").eligible)
        #expect(!keyboard(0x05ac, "").eligible)
        #expect(!keyboard(0x004c, "", link: "Bluetooth").eligible)
        #expect(!keyboard(0, "", name: "Magic Keyboard").eligible)
        #expect(!keyboard(0x05ac, "OEM", name: "Apple Wireless Keyboard").eligible)
        for product in DeviceDiscovery.receivers {
            #expect(!keyboard(0x046d, "Logitech", product: product).eligible)
        }
        #expect(keyboard(0x046d, "Logitech", link: "Bluetooth Low Energy").eligible)
        #expect(keyboard(0x05ac, "OEM", product: 0x024f, name: "Wireless Keyboard").eligible)
    }

    @Test func identifiesAppleEnclosuresWithoutSwappingTheirKeys() {
        let models: [Int:MagicKeyboardModel] = [
            0x0267:.compact, 0x026c:.numeric, 0x029c:.compact, 0x029a:.compactTouch,
            0x029f:.numericTouch, 0x0320:.compact, 0x0321:.compactTouch, 0x0322:.numericTouch,
        ]
        for (pid, model) in models {
            let device = keyboard(0x05ac,"Apple Inc.",product:pid)
            #expect(device.magicModel == model)
            #expect(!device.eligible)
        }
        #expect(keyboard(0x004c,"",product:0x0322,name:"Magic Keyboard",link:"Bluetooth").magicModel == .numericTouch)
        #expect(keyboard(0x05ac,"Apple",product:0x0321,builtIn:true).magicModel == nil)
        #expect(keyboard(0x05ac,"Apple",product:0x0321,virtual:true).magicModel == nil)
        #expect(keyboard(0x05ac,"OEM",product:0x0321,name:"Wireless Keyboard").magicModel == nil)
        #expect(keyboard(0x05ac,"Apple",product:1).magicModel == nil)
    }

    private final class Port: KeyboardMappingPort {
        typealias Entry = KeyboardMapping.Entry
        let id: UInt64 = 123
        var user: [Entry] = []
        var system: [Entry] = []
        var denied = false
        var attempts = 0
        func entries(_ key: String) -> [Entry]? { key == kIOHIDUserKeyUsageMapKey ? user : system }
        func replace(_ value: [Entry]) -> Bool {
            attempts += 1
            guard !denied else { return false }
            user = value
            return true
        }
    }
    private func entry(_ from: UInt64, _ to: UInt64) -> KeyboardMapping.Entry {
        [KeyboardMapping.source: 0x700000000 | from, KeyboardMapping.destination: 0x700000000 | to]
    }
    private func reconcile(_ mapper: KeyboardMapper, _ port: Port, enabled: Bool = true,
                           held: Bool = false, preview: Bool = false, token: String = "device") -> KeyboardResult.Status {
        mapper.reconcile(port, token: token, selected: enabled, preview: preview, held: held)
    }

    @Test func swapsBothSidesOnceAndPreservesOtherChanges() {
        let mapper = KeyboardMapper(defaults: .standard)
        let port = Port()
        let first = entry(4, 5), other = entry(7, 8)
        port.user = [first]
        #expect(reconcile(mapper, port, preview: true) == .preview)
        #expect(reconcile(mapper, port, held: true) == .waiting)
        #expect(port.attempts == 0)
        #expect(reconcile(mapper, port) == .applied)
        #expect(port.user == [first, entry(226, 227), entry(227, 226), entry(230, 231), entry(231, 230)])
        #expect(reconcile(mapper, port) == .applied)
        #expect(port.attempts == 1)
        port.user.append(other)
        #expect(reconcile(mapper, port, enabled: false) == .skipped)
        #expect(port.user == [first, other])
        #expect(reconcile(mapper, port, token: "reconnected") == .applied)
        #expect(port.user.count == 6)
    }

    @Test func neverClaimsExistingUserOrSystemMappings() {
        let mapper = KeyboardMapper(defaults: .standard)
        let port = Port()
        port.user = KeyboardMapping.swap
        #expect(reconcile(mapper, port) == .conflict)
        #expect(reconcile(mapper, port, enabled: false) == .skipped)
        #expect(port.user == KeyboardMapping.swap)
        port.user = [entry(226, 224)]
        #expect(reconcile(mapper, port) == .conflict)
        port.user = []
        port.system = [entry(224, 227)]
        #expect(reconcile(mapper, port) == .conflict)
        #expect(port.attempts == 0)
    }

    @Test func deniedWritesDoNotLoopOrReportSuccess() {
        let mapper = KeyboardMapper(defaults: .standard)
        let port = Port()
        port.denied = true
        #expect(reconcile(mapper, port) == .failed)
        #expect(reconcile(mapper, port) == .failed)
        #expect(port.user.isEmpty && port.attempts == 1)
    }

    @Test func restoresOnlyOwnedPairsAfterAConcurrentChange() {
        let mapper = KeyboardMapper(defaults: .standard)
        let port = Port()
        #expect(reconcile(mapper, port) == .applied)
        port.user[0] = entry(226, 225)
        port.denied = true
        #expect(reconcile(mapper, port, enabled: false) == .restoreFailed)
        port.denied = false
        #expect(reconcile(mapper, port, enabled: false) == .skipped)
        #expect(port.user == [entry(226, 225)])
    }
}
