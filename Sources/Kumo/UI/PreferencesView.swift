import SwiftUI

extension SettingsSection {
    var label: String {
        switch self {
        case .general: return "通用"
        case .mouse: return "鼠标配置"
        case .keyboard: return "键盘"
        case .library: return "机型库"
        case .permissions: return "隐私与安全"
        }
    }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .mouse: return "computermouse"
        case .keyboard: return "keyboard"
        case .library: return "square.stack.3d.up"
        case .permissions: return "hand.raised"
        }
    }
}

struct PreferencesView: View, PreferenceRows {
    let s: AtlasState
    @ObservedObject var nav: WorkspaceNavigation
    @ObservedObject var input: InputController

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(SettingsSection.allCases, id: \.self) { section in
                    let active = nav.section == section
                    Button {
                        s.openSettings(section)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.icon).frame(width: 22).foregroundColor(.wire)
                            Text(section.label).fontWeight(active ? .semibold : .regular)
                            Spacer()
                        }.padding(.horizontal, 12).frame(height: 39)
                            .background(
                                active ? Color.wire.opacity(0.13) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )
                            .contentShape(Rectangle())
                    }.buttonStyle(PanelButtonStyle()).accessibilityAddTraits(active ? .isSelected : [])
                }
                Spacer()
                SettingsDeviceStatus(s: s)
                Text("Kumo " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                    .font(.caption).foregroundColor(.sub).padding(.leading, 14)
            }.padding(12).floatingSidebar(width: 222)
            ScrollView {
                if let section = nav.section {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(section.label).font(.system(size: 24, weight: .semibold)).padding(.bottom, 8)
                        switch section {
                        case .general:
                            title("外观")
                            AppearancePreferences()
                            general
                            title("软件更新")
                            SoftwareUpdatePreferences()
                        case .mouse: MousePreferences(s: s, input: input)
                        case .keyboard:
                            title("修饰键")
                            KeyboardPreference(mode: input.keyboard, preview: input.editingPreview)
                            title("按键映射")
                            PreferenceSection {
                                note("自定义功能对内置和外接键盘同时生效。可在键盘页面搜索键位或点按键帽。")
                                Button("编辑按键…") {
                                    s.selectWorkspace(.keyboard)
                                    if !nav.sidebarVisible { s.toggleSidebar() }
                                }
                            }
                        case .library: ModelLibrary(s: s)
                        case .permissions: permissions
                        }
                    }.frame(maxWidth: 610, alignment: .leading)
                        .padding(.horizontal, 36).padding(.vertical, 30)
                        .frame(maxWidth: .infinity)
                }
            }.enhancedWheelRegion().id(nav.section)
        }.padding(.trailing, 12).padding(.bottom, 12)
    }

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

    @ViewBuilder private var general: some View {
        systemHeading("启动与菜单栏")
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
        }.disabled(input.editingPreview)
    }
    @ViewBuilder private var permissions: some View {
        systemHeading("系统权限")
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
                note("用于键盘映射、检测物理按键和区分多只鼠标。")
            }
        }
    }
}

private struct SettingsDeviceStatus: View {
    @ObservedObject var s: AtlasState

    var body: some View {
        if s.canTest {
            VStack(alignment: .leading, spacing: 6) {
                Text(s.heading).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 10) {
                    if let battery = s.lastBattery { BatteryLabel(reading: battery) }
                    if let dpi = s.lastResolution { Text("\(String(dpi)) DPI") }
                }.font(.caption).monospacedDigit().foregroundColor(.low)
            }.padding(.horizontal, 14).padding(.bottom, 12)
        }
    }
}

private struct MousePreferences: View, PreferenceRows {
    @ObservedObject var s: AtlasState
    @ObservedObject var input: InputController

    var body: some View {
        if let device = s.canEdit ? input.device : s.device {
            title(s.preview != nil && s.canEdit ? s.heading + " · 预览" : device.name)
            if s.preview != nil && !s.canEdit {
                PreferenceSection {
                    note("正在预览其他机型，返回当前鼠标后可调整它的配置。")
                    Button("返回当前设备") {
                        s.showModel(nil)
                        s.openSettings(.mouse)
                    }
                }
            } else {
                PreferenceSection {
                    option("启用此鼠标的配置", input.value(\.enabled))
                    if !input.editingPreview {
                        note(
                            input.preset.enabled
                                ? "跟随顶部的「\(InputController.featureName)」开关。关闭此项只暂停当前鼠标。" : "此鼠标使用系统默认行为，已保存的配置将保留。")
                    }
                    Divider()
                    option("仅对列表内的应用生效", input.value(\.allowlist))
                    if input.preset.allowlist { note("在按键布局或滚动调节中点 + 添加应用。未列出的应用使用系统默认行为。") }
                }
            }
        } else {
            note("连接鼠标后，可以单独启用配置或限定生效的应用。")
            Button("浏览机型库") { s.openSettings(.library) }
        }
        title("诊断")
        PreferenceSection {
            HStack {
                Text("滚动监视器").font(.system(size: 13.5, weight: .medium))
                Spacer()
                Button("打开监视器") { input.showMonitor() }.disabled(!input.active)
            }
            if !input.active && !input.editingPreview { note("启用\(InputController.featureName)后可以查看实时滚动曲线。") }
        }
        if !input.message.isEmpty { note(input.message) }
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
