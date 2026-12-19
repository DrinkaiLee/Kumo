import AppKit
import UniformTypeIdentifiers

/// Only explicit menu actions can mutate the library. Preview and CLI validation
/// use in-memory profiles and never change user bindings or receiver state.
extension AtlasState {
    func importMouse() {
        let panel = NSOpenPanel()
        panel.title = "导入鼠标机型"
        panel.message = "选择 .kumo.json 文件。模型和按键布局会保存在本机。"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.prompt = "导入"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try ProfileFile(data: ProfileFile.read(url))
            let model = file.definition
            let duplicate = library.definition(model.id)
            if library.isBuiltin(model.id) || model.id == "generic" { throw ProfileError("此编号由内置机型使用。请为新机型指定独立 id。") }
            if let duplicate {
                let alert = NSAlert()
                alert.messageText = "替换已有机型「\(duplicate.name)」？"
                alert.informativeText = "导入的「\(model.name)」使用相同编号 \(model.id)。仅替换三维模型和按键定义，保留你的映射和应用规则。"
                alert.addButton(withTitle: "替换机型")
                alert.addButton(withTitle: "取消")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try library.install(file, replace: duplicate != nil)
            activateImported(model.id)
        } catch { showIssue(error) }
    }
    func exportMouse(_ id: String) {
        guard let model = library.definition(id) else { return }
        let panel = NSSavePanel()
        panel.title = "导出 " + model.name
        panel.nameFieldStringValue = model.id + ".kumo.json"
        panel.allowedContentTypes = [.json]
        panel.message = "只包含机型、三维模型与按键说明。个人映射、快捷键和应用规则不会导出。"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do { try library.file(id).data.write(to: destination, options: .atomic) } catch { showIssue(error) }
    }
    func removeMouse(_ id: String) {
        guard let item = library.definition(id), !library.isBuiltin(id) else { return }
        let alert = NSAlert()
        alert.messageText = "移除「\(item.name)」？"
        alert.informativeText = "将机型库里的副本移至废纸篓。保留原文件和个人设置。"
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try library.remove(id)
            showModel(preview == id ? nil : preview)
            onCatalogChange?()
        } catch { showIssue(error) }
    }
    private func showIssue(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "机型操作未完成"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
