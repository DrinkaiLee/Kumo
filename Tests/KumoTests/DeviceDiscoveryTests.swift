import AtlasHardware
import Testing

struct DeviceDiscoveryTests {
    private func identify(
        _ product: String = "USB Receiver", vendor: Int = 0x046D,
        pid: Int = 0xC547, buttons: Int? = 16, radio: String? = nil
    ) -> DetectedMouse {
        DeviceDiscovery.identify(
            id: "test-1", vendorID: vendor, productID: pid, product: product,
            transport: "USB", buttons: buttons, pairedName: radio)
    }

    @Test func receiverAloneDoesNotIdentifyPairedMouse() {
        for name in [nil, "G PRO X SUPERLIGHT", "G502 LIGHTSPEED", "G502 HERO", "G502 XL"] as [String?] {
            #expect(!identify(radio: name).isG502X)
        }
        #expect(identify().name == "USB Receiver")
        #expect(identify().nameSource == "HID")
    }

    @Test func receiverNameOverridesGenericLabelWithoutInventingButtonCount() {
        let mouse = identify(radio: "G502 X LIGHTSPEED")
        #expect(mouse.isG502X)
        #expect(mouse.name == "G502 X LIGHTSPEED")
        #expect(mouse.nameSource == "HID++")
        #expect(mouse.reportedButtons == 16)
        #expect(mouse.productID == 0xC547)
    }

    @Test func compactProfileRequiresAMouseIdentity() {
        #expect(!identify(pid: 0xC53F).isG304)
        #expect(!identify("G304", vendor: 0x4321).isG304)
        #expect(!identify(pid: 0xC53F, radio: "G3040").isG304)
        for name in ["G304", "G305"] {
            let mouse = identify(pid: 0xC53F, radio: name + " LIGHTSPEED Wireless Gaming Mouse")
            #expect(mouse.isG304)
            #expect(!mouse.isG502X)
            #expect(mouse.name == name + " LIGHTSPEED")
            #expect(mouse.nameSource == "HID++")
        }
    }

    @Test func wiredAndNamedVariants() {
        let wired = identify("USB Gaming Mouse", pid: 0xC098, buttons: nil)
        #expect(wired.isG502X)
        #expect(wired.name == "G502 X LIGHTSPEED")
        #expect(wired.reportedButtons == nil)
        #expect(identify("Logitech G502 X Gaming Mouse", pid: 1).name == "G502 X")
        #expect(identify(radio: "Logitech g502x plus gaming mouse").name == "G502 X PLUS")
        #expect(identify(radio: "G502-X LIGHTSPEED Gaming Mouse").name == "G502 X LIGHTSPEED")
    }

    @Test func unknownMousePreservesItsIdentity() {
        let other = identify("Travel Mouse", vendor: 0x1234, pid: 0xC098, buttons: 5)
        #expect(!other.isG502X)
        #expect(other.name == "Travel Mouse")
        #expect(other.reportedButtons == 5)
        #expect(!identify("G502 X", vendor: 0x1234, pid: 42).isG502X)
        #expect(identify("", vendor: 2, pid: 42, buttons: 0).reportedButtons == nil)
    }

    @Test func pointerSelectionExcludesBuiltInTouchpadsAndVirtualDevices() {
        func matches(_ product: String, _ transport: String, builtIn: Bool = false, digitizer: Bool = false) -> Bool {
            DeviceDiscovery.isExternalMouse(
                product: product, transport: transport, builtIn: builtIn,
                usages: digitizer ? [["DeviceUsagePage": 0x0D, "DeviceUsage": 5]] : [])
        }
        #expect(matches("USB Receiver", "USB"))
        #expect(matches("Magic Mouse", "Bluetooth"))
        #expect(!matches("Pointer", "FIFO", builtIn: true))
        #expect(!matches("Magic Trackpad", "Bluetooth"))
        #expect(!matches("USB Touch Pad", "USB"))
        #expect(!matches("Composite", "USB", digitizer: true))
        #expect(!matches("Virtual Mouse", "USB"))
        #expect(!matches("Pointer", "Virtual"))
    }
}
