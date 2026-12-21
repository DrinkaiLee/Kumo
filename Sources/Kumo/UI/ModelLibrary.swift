import SwiftUI

struct ModelLibrary: View, PreferenceRows {
    @ObservedObject var s: AtlasState
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                title("可用机型")
                Spacer()
                Button("导入机型…") { s.importMouse() }.controlSize(.small)
            }
            LazyVStack(spacing: 0) {
                ForEach(s.library.models) { model in
                    HStack(spacing: 8) {
                        Button {
                            s.showModel(model.id)
                        } label: {
                            HStack(spacing: 10) {
                                MouseThumbnail(library: s.library, id: model.id)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(model.name).font(.system(size: 13, weight: .semibold))
                                        .lineLimit(2).truncationMode(.middle)
                                    Text(model.formattedSize).font(.system(size: 11.5)).foregroundColor(.low)
                                    Text(source(model)).font(.system(size: 11.5, weight: .medium)).foregroundColor(
                                        .wire)
                                }
                                Spacer(minLength: 0)
                            }.frame(minHeight: 84).contentShape(Rectangle())
                        }.buttonStyle(PanelButtonStyle()).help("查看 " + model.name)
                        Menu {
                            Button("预览机型") { s.showModel(model.id) }
                            Button("导出机型…") { s.exportMouse(model.id) }
                            if !s.library.isBuiltin(model.id) {
                                Divider()
                                Button("移除机型…", role: .destructive) { s.removeMouse(model.id) }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle").foregroundColor(.wire).frame(width: 24, height: 24)
                        }
                        .panelMenu().fixedSize()
                        .accessibilityLabel(model.name + " 选项")
                    }.padding(.horizontal, 12)
                    if model.id != s.library.models.last?.id { Divider().padding(.leading, 90) }
                }
            }.preferenceGroup()
            if s.input.editingPreview { note("导入的机型仅保存在编辑预览中。") }
            if !s.library.failedFiles.isEmpty { note("未能加载 " + s.library.failedFiles.joined(separator: "、")) }
        }
    }

    private func source(_ model: MouseDefinition) -> String {
        if s.preview == model.id { return "正在预览" }
        if s.definition?.id == model.id && s.device != nil { return "当前机型" }
        if s.library.isBuiltin(model.id) { return "内置" }
        return model.matches.isEmpty ? "仅预览" : "已导入"
    }
}

/// Render the same validated mesh as the canvas, once per visible row and theme.
private struct MouseThumbnail: View {
    let library: MouseLibrary
    let id: String
    @Environment(\.colorScheme) private var scheme
    @PanelState private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "computermouse").foregroundColor(.low)
            }
        }.frame(width: 68, height: 62).accessibilityHidden(true)
            .task(id: scheme) {
                guard let shell = await library.previewShell(id), !Task.isCancelled else { return }
                let dark = scheme == .dark
                let result = await Task.detached(priority: .utility) {
                    let style = WireStyle(
                        size: CGSize(width: 160, height: 146), scale: 2, dark: dark,
                        contrast: true, labels: false, grid: false, hidden: false)
                    var camera = Orbit()
                    camera.zoom = 1.29
                    return WirePlate(style: style, frame: style.project(shell, view: camera))?.image
                }.value
                if !Task.isCancelled { image = result }
            }
    }
}
