import AtlasHardware
import Foundation

/// Models and user bindings have separate storage. Only validated JSON is copied
/// into this directory. File paths are derived from restricted profile IDs.
final class MouseLibrary {
    static let resources: URL = {
        let app = Bundle.main.resourceURL?.appendingPathComponent("Mice")
        if let app, FileManager.default.fileExists(atPath: app.path) { return app }
        #if SWIFT_PACKAGE
            return (Bundle.module.resourceURL ?? Bundle.module.bundleURL).appendingPathComponent("Mice")
        #else
            return Bundle.main.bundleURL.appendingPathComponent("Mice")
        #endif
    }()
    static let builtins: [MouseDefinition] = {
        let items = (try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? []
        return items.filter { $0.lastPathComponent.hasSuffix(".kumo.json") }.sorted {
            $0.lastPathComponent > $1.lastPathComponent
        }.compactMap {
            do {
                let details = try JSONDecoder().decode(MouseDefinition.self, from: ProfileFile.read($0))
                try details.validate(builtin: true)
                guard $0.lastPathComponent == details.id + ".kumo.json" else { return nil }
                return details
            } catch {
                NSLog("Kumo model %@: %@", $0.lastPathComponent, error.localizedDescription)
                return nil
            }
        }
    }()
    static let fallback: Shell = {
        do {
            let bytes = try ProfileFile.read(resources.appendingPathComponent("generic.mesh.json"))
            return try JSONDecoder().decode(MeshData.self, from: bytes).build(
                dimensions: [131.4, 64, 45.1528], targets: ["G1", "G2", "G3"])
        } catch {
            NSLog("Kumo generic: %@", error.localizedDescription)
            return Shell()
        }
    }()
    private final class Cached: NSObject {
        let file: ProfileFile
        init(_ file: ProfileFile) { self.file = file }
    }
    private let cache = NSCache<NSString, Cached>()
    // Retain only the last two immutable models. NSCache can evict even the
    // active pair between clicks, forcing a synchronous JSON decode.
    private var recent = [ProfileFile]()
    private func retainBuiltin(_ file: ProfileFile) {
        recent.removeAll { $0.definition.id == file.definition.id }
        if recent.count == 2 { recent.removeFirst() }
        recent.append(file)
    }

    private let directory: URL
    private(set) var models = MouseLibrary.builtins
    var imported: [MouseDefinition] { models.filter { !isBuiltin($0.id) } }
    private(set) var failedFiles = [String]()
    static func userDirectory(preview: Bool) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(preview ? "KumoEditPreview/Mice" : "Kumo/Mice", isDirectory: true)
    }
    init(directory: URL = MouseLibrary.userDirectory(preview: false)) {
        self.directory = directory
        cache.countLimit = 3
    }
    func isBuiltin(_ id: String) -> Bool { Self.builtins.contains { $0.id == id } }
    func definition(_ id: String) -> MouseDefinition? { models.first { $0.id == id } }
    func match(_ mouse: DetectedMouse) -> MouseDefinition? {
        // A known firmware layout owns its dedicated inputs. For other devices
        // a product plus exact name outranks either alone. Reject ambiguous ties.
        let builtin = Self.builtins.first { $0.score(mouse) > 0 }
        if let builtin { return builtin }
        let scores = imported.map { ($0, $0.score(mouse)) }.filter { $0.1 > 0 }
        guard let best = scores.map(\.1).max() else { return nil }
        let winners = scores.filter { $0.1 == best }
        return winners.count == 1 ? winners.first?.0 : nil
    }
    private func location(_ id: String) -> URL {
        (isBuiltin(id) ? Self.resources : directory).appendingPathComponent(id + ".kumo.json")
    }
    func loadUserModels() {
        failedFiles = []
        models = Self.builtins
        cache.removeAllObjects()
        recent.removeAll()
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do {
            let paths = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            for url in paths.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where url.lastPathComponent.hasSuffix(".kumo.json") {
                do {
                    let file = try ProfileFile(data: ProfileFile.read(url))
                    let id = file.definition.id
                    guard definition(id) == nil, id != "generic", url.lastPathComponent == id + ".kumo.json" else {
                        throw ProfileError("文件名与机型不匹配。")
                    }
                    remember(file)
                } catch { failedFiles.append(url.lastPathComponent) }
            }
        } catch { failedFiles.append("Mice") }
    }
    // Only bundled files are immutable. Imports can be replaced while a
    // window is open, so never read them speculatively or key them by ID.
    func prepareBuiltin(_ id: String, completion: @escaping (Shell?) -> Void) {
        guard isBuiltin(id) else { completion(nil); return }
        if let cached = recent.first(where: { $0.definition.id == id }) {
            completion(cached.shell)
            return
        }
        let url = location(id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let file = try? ProfileFile(data: ProfileFile.read(url), builtin: true)
            DispatchQueue.main.async { [weak self] in
                guard let file, file.definition.id == id else { completion(nil); return }
                self?.retainBuiltin(file)
                completion(file.shell)
            }
        }
    }
    private func cachedFile(_ id: String) -> ProfileFile? {
        cache.object(forKey: id as NSString)?.file ?? recent.first { $0.definition.id == id }
    }

    /// A thumbnail request can outlive its row. Capture the immutable file
    /// location on the main thread and never put an outdated import back in the cache.
    @MainActor func previewShell(_ id: String) async -> Shell? {
        guard definition(id) != nil else { return nil }
        if let file = cachedFile(id) { return file.shell }
        let url = location(id)
        let builtin = isBuiltin(id)
        let file = await Task.detached(priority: .utility) {
            try? ProfileFile(data: ProfileFile.read(url), builtin: builtin)
        }.value
        guard let file, file.definition.id == id, !Task.isCancelled else { return nil }
        if builtin { retainBuiltin(file) }
        return file.shell
    }

    func file(_ id: String) throws -> ProfileFile {
        guard definition(id) != nil else { throw ProfileError("未找到指定机型。") }
        if let file = cachedFile(id) { return file }
        let file = try ProfileFile(data: ProfileFile.read(location(id)), builtin: isBuiltin(id))
        guard file.definition.id == id else { throw ProfileError("配置文件与机型不匹配。") }
        if isBuiltin(id) { retainBuiltin(file) }
        else { cache.setObject(Cached(file), forKey: id as NSString) }
        return file
    }
    func remember(_ file: ProfileFile) {
        let id = file.definition.id
        models.removeAll { $0.id == id }
        models.append(file.definition)
        cache.setObject(Cached(file), forKey: id as NSString)
    }
    func install(_ file: ProfileFile, replace: Bool) throws {
        let id = file.definition.id
        guard !isBuiltin(id), id != "generic" else { throw ProfileError("机型编号与内置模型相同，请改用独立的 id。") }
        try file.definition.validate(builtin: false)
        let path = location(id)
        guard replace || !FileManager.default.fileExists(atPath: path.path) else { throw ProfileError("已有同名配置。") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try file.data.write(to: path, options: .atomic)
        remember(file)
    }
    func remove(_ id: String) throws {
        guard definition(id) != nil, !isBuiltin(id) else { throw ProfileError("内置模型不能移除。") }
        let path = location(id)
        if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.trashItem(at: path, resultingItemURL: nil)
        }
        models.removeAll { $0.id == id }
        cache.removeObject(forKey: id as NSString)
    }
}
