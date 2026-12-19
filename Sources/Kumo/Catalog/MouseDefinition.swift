import AtlasHardware
import Foundation

/// This document describes a device, never a user's shortcuts or executable actions.
struct MouseDefinition: Decodable, Identifiable {
    struct Match: Codable {
        let vendorID: Int
        let productID: Int?
        let names: [String]?

        func score(_ mouse: DetectedMouse) -> Int {
            guard mouse.vendorID == vendorID, !mouse.isUnresolvedReceiver else { return 0 }
            if let productID, productID != mouse.productID { return 0 }
            if let names {
                guard names.contains(where: { $0.caseInsensitiveCompare(mouse.name) == .orderedSame }) else { return 0 }
            }
            return (names == nil ? 0 : 2) + (productID == nil ? 0 : 1)
        }
    }
    let version: Int
    let id: String
    let name: String
    let brand: String
    let dimensions: [Double]
    let matches: [Match]
    let groups: [SectionGroup]
    var controls: [Control] { groups.flatMap(\.rows) }
    var targets: Set<String> { Set(controls.map(\.target)) }
    var formattedSize: String {
        dimensions.map { $0.formatted(.number.precision(.fractionLength(0...3))) }.joined(separator: " × ") + " mm"
    }
    func score(_ mouse: DetectedMouse) -> Int { matches.map { $0.score(mouse) }.max() ?? 0 }
    func groups(_ extra: Bool) -> [SectionGroup] { groups.filter { $0.page == (extra ? "wheel" : "buttons") } }
    func validate(builtin: Bool) throws {
        func text(_ s: String, _ limit: Int) -> Bool {
            !s.isEmpty && s.count <= limit && s.utf8.count <= limit * 8
                && s.trimmingCharacters(in: .whitespacesAndNewlines) == s
                && s.rangeOfCharacter(from: .controlCharacters) == nil
        }
        func usb(_ n: Int) -> Bool { (1...65535).contains(n) }
        guard version == 1 else { throw ProfileError("暂只支持 version 为 1 的配置。") }
        guard id.range(of: "^[a-z][a-z0-9-]{0,47}$", options: .regularExpression) != nil, text(id, 48),
            text(name, 60), text(brand, 22)
        else { throw ProfileError("请检查机型 id、名称或品牌。id 需用小写字母开头，只含小写字母、数字及连字符。") }
        guard dimensions.count == 3, (30...300).contains(dimensions[0]), (20...200).contains(dimensions[1]),
            (8...150).contains(dimensions[2])
        else {
            throw ProfileError("dimensions 需按长、宽、高填写毫米尺寸。")
        }
        guard matches.count <= 32 else { throw ProfileError("设备匹配规则超过 32 项。") }
        for m in matches {
            guard usb(m.vendorID), m.productID.map(usb) ?? true, m.names != nil || m.productID != nil else {
                throw ProfileError("每条匹配规则需要 vendorID 以及 productID 或 names。")
            }
            if let names = m.names {
                guard (1...16).contains(names.count), names.allSatisfy({ text($0, 128) }) else {
                    throw ProfileError("匹配名称为空或超限。")
                }
            }
            if m.vendorID == 0x046d, let pid = m.productID, DeviceDiscovery.receivers.contains(pid), m.names == nil {
                throw ProfileError("共享接收器还需提供实际配对鼠标的 names。")
            }
        }
        guard (1...16).contains(groups.count), !groups(false).isEmpty,
            Set(groups.map(\.name)).count == groups.count, controls.count <= 72,
            groups.allSatisfy({
                ["buttons", "wheel"].contains($0.page) && text($0.name, 24) && (1...64).contains($0.rows.count)
            })
        else { throw ProfileError("需要至少一个 buttons 按键组，组名不可重复或为空。") }
        var ids = Set<String>()
        var inputs = Set<UInt16>()
        for b in controls {
            guard b.id.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,15}$", options: .regularExpression) != nil,
                text(b.id, 16), ids.insert(b.id).inserted, text(b.label, 5), text(b.title, 32), text(b.action, 48),
                b.view == nil || b.preferredView != nil
            else { throw ProfileError("按键 \(b.id.prefix(16)) 的编号重复、文字超长或视角不受支持。") }
            if b.input != "none" {
                guard let code = b.inputCode, inputs.insert(code).inserted else {
                    throw ProfileError("按键 \(b.id) 的 input 不受支持或重复。")
                }
                if code > 103 && (!builtin || b.eventKey != b.id) {
                    throw ProfileError("physical 仅供内置专用驱动使用。外接设备请指定标准 HID 键号。")
                }
            }
        }
        let owners = Set(controls.filter { $0.target == $0.id }.map(\.id))
        guard targets == owners, !targets.isEmpty else { throw ProfileError("每个 target 必须有同名按键和几何面板。") }
    }
}

struct ProfileFile {
    private struct Payload: Decodable {
        let model: Body
        struct Body: Decodable {
            let mesh: MeshData?
            let loft: LoftModel?
            private enum Key: String, CodingKey { case mesh, sections, panels }
            init(from decoder: Decoder) throws {
                let box = try decoder.container(keyedBy: Key.self)
                if box.contains(.mesh) {
                    guard !box.contains(.sections), !box.contains(.panels) else {
                        throw ProfileError("model 只能采用一种建模格式。")
                    }
                    mesh = try box.decode(MeshData.self, forKey: .mesh)
                    loft = nil
                } else {
                    loft = try LoftModel(from: decoder)
                    mesh = nil
                }
            }
        }
    }
    let definition: MouseDefinition
    let shell: Shell
    let data: Data
    static let byteLimit = 12 * 1024 * 1024

    static func read(_ url: URL) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize, size <= byteLimit
        else {
            throw ProfileError("请选择不超过 12 MB 的本地 JSON 文件。")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: byteLimit + 1), data.count == size else {
            throw ProfileError("未能完整读取配置，请检查文件。")
        }
        return data
    }

    init(data: Data, builtin: Bool = false) throws {
        self.data = data
        do {
            guard data.count <= Self.byteLimit else { throw ProfileError("文件不能超过 12 MB。") }
            let decoder = JSONDecoder()
            let item = try decoder.decode(MouseDefinition.self, from: data)
            try item.validate(builtin: builtin)
            _ = try decoder.decode(FieldAudit.self, from: data)
            let model = try decoder.decode(Payload.self, from: data).model
            var body: Shell
            if let mesh = model.mesh {
                body = try mesh.build(dimensions: item.dimensions, targets: item.targets)
            } else if let loft = model.loft {
                body = try loft.build(dimensions: item.dimensions, targets: item.targets)
            } else {
                throw ProfileError("缺少三维模型。")
            }
            for c in item.controls where c.id == c.target { body.badges[c.id] = c.label }
            definition = item
            shell = body
        } catch let error as DecodingError {
            switch error {
            case .keyNotFound(let key, let context):
                throw ProfileError("缺少字段 " + (context.codingPath + [key]).map(\.stringValue).joined(separator: "."))
            case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c):
                let path = c.codingPath.map(\.stringValue).joined(separator: ".")
                throw ProfileError(path.isEmpty ? "JSON 格式不正确。" : "请检查字段 \(path) 的类型或数值。")
            @unknown default: throw ProfileError("无法解析机型配置。")
            }
        }
    }
}
