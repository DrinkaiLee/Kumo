import AtlasHardware
import Foundation

/// Exercise the actual importer and cold-start loader without reading the user's
/// catalog or enumerating USB devices. The display name S1 differs from HID G4.
func checkCatalog() {
    let json = #"""
        {
          "version":1, "id":"kumo-fixture", "name":"Fixture", "brand":"Tests",
          "dimensions":[100,60,36],
          "matches":[{"vendorID":4660,"productID":33,"names":["Sample Pointer"]}],
          "groups":[{"name":"Keys","page":"buttons","buttons":[
            {"id":"L","title":"Left","action":"Click","input":"button:1"},
            {"id":"S1","title":"Side","action":"Back","input":"button:4","view":"left"}
          ]}],
          "model":{
            "sections":[[0,0,12,13,2],[50,30,30,36,9],[100,0,0,10,0]],
            "panels":[
              {"key":"L","side":"top","rise":0.5,"outline":[[10,-0.8],[10,-0.1],[38,-0.1],[38,-0.8]]},
              {"key":"S1","side":"left","rise":1,"outline":[[50,0.5],[50,0.8],[64,0.8],[64,0.5]]}
            ]
          }
        }
        """#
    func variant(_ from: String, _ to: String) -> Data {
        Data(json.replacingOccurrences(of: from, with: to).utf8)
    }
    func device(_ name: String, vendor: Int = 4660, product: Int = 33) -> DetectedMouse {
        DeviceDiscovery.identify(
            id: "mock", vendorID: vendor, productID: product,
            product: name, transport: "USB", buttons: 4, pairedName: nil)
    }

    let manager = FileManager.default
    let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    do {
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }
        let original = try ProfileFile(data: Data(json.utf8))
        let id = original.definition.id
        let library = MouseLibrary(directory: directory)
        try library.install(original, replace: false)
        let updated = try ProfileFile(data: variant("Fixture", "Updated"))
        do {
            try library.install(updated, replace: false)
            preconditionFailure("Unconfirmed overwrite")
        } catch is ProfileError {}
        precondition(library.definition(id)?.name == "Fixture")

        let cold = MouseLibrary(directory: directory)
        try Data("{}".utf8).write(to: directory.appendingPathComponent("bad.kumo.json"))
        cold.loadUserModels()
        precondition(cold.failedFiles == ["bad.kumo.json"] && cold.imported.count == 1)
        let loaded = try cold.file(id)
        precondition(loaded.data == original.data && loaded.shell.targets["S1"] != nil)
        let side = loaded.definition.controls.first { $0.eventKey == "G4" }
        precondition(side?.id == "S1" && side?.inputCode == 3 && side?.preferredView == .left)
        let mouse = device("sample pointer")
        precondition(cold.match(mouse)?.id == id)
        precondition(cold.match(device("Sample Pointer Plus")) == nil)
        precondition(cold.match(device("Sample Pointer", vendor: 4661)) == nil)
        precondition(cold.match(device("Sample Pointer", product: 34)) == nil)

        try cold.install(updated, replace: true)
        library.loadUserModels()
        precondition(library.match(mouse)?.name == "Updated")
        let ambiguous = try ProfileFile(data: variant(id, "kumo-fixture-tie"))
        try library.install(ambiguous, replace: false)
        precondition(library.match(mouse) == nil, "An ambiguous match must not select a model")

        for (before, after) in [
            (id, "../unsafe"), ("\"names\"", "\"namez\""), ("button:4", "button:1"), ("button:4", "button:65"),
            ("button:4", "physical:G6"), ("\"key\":\"S1\"", "\"key\":\"other\""),
            ("[50,0.5]", "[50,-0.5]"), ("[50,30,30,36,9]", "[0,30,30,36,9]"),
            ("\"version\":1", "\"version\":2"),
        ] {
            let invalid = variant(before, after)
            precondition(
                invalid != original.data && (try? ProfileFile(data: invalid)) == nil,
                "Unexpected valid profile after replacing \(before) with \(after)")
        }
        print("PASS model import, reload, safe replacement, side-button aliases, matching and malformed profiles")
    } catch { preconditionFailure("Catalog round trip failed: \(error.localizedDescription)") }
}
