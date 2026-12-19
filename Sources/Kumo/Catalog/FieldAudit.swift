import Foundation

/// Catch misspelled keys before decoding optional fields. In particular,
/// misspelling "names" must never broaden a receiver rule to every device.
struct FieldAudit: Decodable {
    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
        init(_ name: String) { self.stringValue = name }
    }
    private typealias Box = KeyedDecodingContainer<Key>

    init(from decoder: Decoder) throws {
        func verify(_ box: Box, _ keys: Set<String>) throws {
            for key in box.allKeys {
                if try !keys.contains(key.stringValue) || box.decodeNil(forKey: key) {
                    let path = (box.codingPath + [key]).map(\.stringValue).joined(separator: ".")
                    throw ProfileError("未知字段或空值 " + String(path.prefix(100)))
                }
            }
        }
        func each(_ parent: Box, _ key: String, _ visit: (Box) throws -> Void) throws {
            var list = try parent.nestedUnkeyedContainer(forKey: Key(key))
            while !list.isAtEnd { try visit(list.nestedContainer(keyedBy: Key.self)) }
        }
        let root = try decoder.container(keyedBy: Key.self)
        try verify(root, ["version", "id", "name", "brand", "dimensions", "matches", "groups", "model"])
        try each(root, "matches") { try verify($0, ["vendorID", "productID", "names"]) }
        try each(root, "groups") { group in
            try verify(group, ["page", "name", "buttons"])
            try each(group, "buttons") {
                try verify($0, ["id", "title", "action", "input", "target", "label", "view"])
            }
        }
        let model = try root.nestedContainer(keyedBy: Key.self, forKey: Key("model"))
        if model.contains(Key("mesh")) {
            try verify(model, ["mesh"])
            try verify(
                model.nestedContainer(keyedBy: Key.self, forKey: Key("mesh")),
                ["points", "faces", "edges", "keys", "anchors"])
        } else {
            try verify(model, ["sections", "panels"])
            try each(model, "panels") { try verify($0, ["key", "side", "outline", "rise"]) }
        }
    }
}
