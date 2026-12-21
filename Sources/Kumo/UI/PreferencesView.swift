import AtlasHardware
import SwiftUI

extension PanelPage {
    private func systemHeading(_ text: String) -> some View {
        HStack {
            title(text)
            if input.editingPreview {
                Spacer()
                Label("仅正式版", systemImage: "lock").font(.caption).foregroundColor(.sub)
            }
        }
    }
    private var loginHint: String? {
        if input.editingPreview { return nil }
        switch input.login.state {
        case .otherCopy: return "当前为测试副本。请打开「应用程序」中的 Kumo 设置登录启动。"
        case .approval: return "需要在系统登录项里允许 Kumo 启动。"
        case .unavailable: return "暂时无法读取状态，请在系统登录项中核对 Kumo。"
        case .missing: return "系统找不到当前副本。如果「登录时打开」里有旧的 Kumo，请只移除旧条目，回到这里重新开启。"
        case .enabled: return input.login.failed ? "关闭未生效，请在系统登录项中核对 Kumo。" : nil
        case .off: return input.login.failed ? "开启未生效。请检查「登录时打开」，若有旧的 Kumo，请移除旧条目后重试。" : nil
        }
    }

    @ViewBuilder var modelLibrary: some View {
        HStack {
            title("机型库")
            Spacer()
            Button("导入机型…") { s.importMouse() }.controlSize(.small)
        }
        PreferenceSection {
            ForEach(s.library.models) { model in
                HStack(spacing: 8) {
                    Image(systemName: "computermouse").foregroundColor(.wire)
                    Button(model.name) { s.showModel(model.id) }
                        .font(.system(size: 12.5, weight: .medium)).lineLimit(1).buttonStyle(PanelButtonStyle())
                        .help("查看 " + model.name)
                    Spacer()
                    Text(s.library.isBuiltin(model.id) ? "内置" : (model.matches.isEmpty ? "仅预览" : "已导入"))
                        .font(.system(size: 11)).foregroundColor(.sub)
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
                }
            }
            if input.editingPreview { note("导入的机型仅保存在编辑预览中。") }
            if !s.library.failedFiles.isEmpty { note("未能加载 " + s.library.failedFiles.joined(separator: "、")) }
        }
    }

    @ViewBuilder var preferences: some View {
        if let device = s.device {
            title(device.name)
            if s.preview != nil {
                PreferenceSection {
                    note("正在预览其他机型，返回当前鼠标后可调整它的配置。")
                    Button("返回当前设备") {
                        s.showModel(nil)
                        s.tab = .preferences
                    }
                }
            } else {
                PreferenceSection {
                    option("启用此鼠标的配置", input.value(\.enabled))
                    if !input.editingPreview {
                        note(input.preset.enabled ? "跟随顶部的「\(InputController.featureName)」开关。关闭此项只暂停当前鼠标。" : "此鼠标使用系统默认行为，已保存的配置将保留。")
                    }
                    Divider()
                    option("仅对列表内的应用生效", input.value(\.allowlist))
                    if input.preset.allowlist { note("在布局或滚动页点 + 添加应用。未列出的应用使用系统默认行为。") }
                }
            }
        }
        KeyboardPreference(mode: input.keyboard, preview: input.editingPreview)
        modelLibrary
        systemHeading("通用")
        PreferenceSection {
            option("登录时启动", Binding(get: { input.login.enabled }, set: { input.setLogin($0) }))
                .disabled(input.login.state == .otherCopy || input.login.state == .unavailable)
                .onAppear { input.refreshLogin() }
            if let hint = loginHint {
                VStack(alignment: .leading, spacing: 7) {
                    note(hint)
                    if input.login.state != .otherCopy {
                        Button("打开登录项…") { input.openLoginSettings() }.controlSize(.small)
                    }
                }
            }
            Divider()
            option("主窗口打开时隐藏菜单栏图标", Binding(get: { input.hiddenIcon }, set: { input.hideItem($0) }))
            Divider()
            HStack {
                Text("滚动监视器").font(.system(size: 13.5, weight: .medium))
                Spacer()
                Button("打开监视器") { input.showMonitor() }.disabled(!input.active)
            }
            if !input.active && !input.editingPreview { note("启用\(InputController.featureName)后可以查看实时滚动曲线。") }
        }.disabled(input.editingPreview)
        systemHeading("隐私与安全")
        PreferenceSection {
            HStack {
                Text(PermissionHelper.Permission.accessibility.name).font(.system(size: 13.5, weight: .medium))
                Spacer()
                if input.editingPreview {
                    note("在正式版中授权")
                } else if input.authorized {
                    Text("已授权").font(.system(size: 12)).foregroundColor(.wire)
                } else {
                    Button("去授权…") { input.openAccessibility() }
                }
            }
            if !input.authorized && !input.editingPreview { note("授权后才能使用全局按键映射和平滑滚动。未授权时仍可编辑配置、在画布内测试按键。") }
            Divider()
            HStack {
                Text("输入监控").font(.system(size: 13.5, weight: .medium))
                Spacer()
                if input.editingPreview {
                    note("在正式版中授权")
                } else if !input.inputMonitoring {
                    Button("去授权…") { s.allowDirectInput() }
                } else {
                    Text(input.monitoringFallback ? "多鼠标识别已开启" : "已授权").font(.system(size: 12)).foregroundColor(.wire)
                }
            }
            if !input.editingPreview {
                note(s.devices.count > 1 ? "同时连接多只鼠标时，建议开启。无法区分来源的输入会保留原行为。" : "可选权限，用于直接检测物理按键和辅助区分多只鼠标。")
            }
        }
        if s.device != nil && s.preview == nil {
            HStack {
                Button("重新导入配置") { input.reset(fromExisting: true) }
                    .disabled(input.editingPreview).help(input.editingPreview ? "请在正式版中导入已有配置" : "从原工具重新导入配置")
                Spacer()
                Button("恢复此鼠标默认值") { input.reset(fromExisting: false) }
            }.controlSize(.small)
        }
    }
}
