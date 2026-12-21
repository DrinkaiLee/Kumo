import AtlasCore
import AtlasHardware
import SwiftUI

private final class HoverState: ObservableObject {
    @Published var inside = false
}

struct TinyButton: View {
    var icon: String
    var help: String
    var chosen = false
    var action: () -> Void
    @StateObject private var mouse = HoverState()
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 30).contentShape(Circle())
                .foregroundColor(chosen ? .wire : .ink)
                .background(mouse.inside || chosen ? Color.inset : .clear, in: Circle())
        }.buttonStyle(.plain).onHover { mouse.inside = $0 }.help(help).accessibilityLabel(help)
    }
}

/// A single glass surface shared by a group of related controls.
struct ToolChoice: View {
    let text: String
    var symbol: String? = nil
    var active: Bool
    var action: () -> Void
    @StateObject private var mouse = HoverState()
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(text)
            }.font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .lineLimit(1).frame(minWidth: symbol == nil ? 35 : 50).padding(.horizontal, 8).frame(height: 29)
                .foregroundColor(active ? .wire : .ink)
                .background(active ? Color.wire.opacity(0.13) : (mouse.inside ? Color.inset : .clear), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).onHover { mouse.inside = $0 }
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// A common camera strip keeps view and scale controls together, outside
/// both the draggable title bar and the interactive model's hit area.
struct CameraBar: View {
    let views: [Pose]
    @Binding var orbit: Orbit
    var revision = 0
    let preview: (Pose?) -> Void
    let choose: (Pose) -> Void
    let zoom: (Double) -> Void

    var body: some View {
        HStack(spacing: 12) {
            GlassSegments(
                title: "观察视角", labels: views.map(\.rawValue),
                selected: orbit.pose.flatMap { views.firstIndex(of: $0) }, step: 56, revision: revision,
                onPreview: { preview($0.map { views[$0] }) }
            ) { choose(views[$0]) }
            HStack(spacing: 1) {
                TinyButton(icon: "minus", help: "缩小") { zoom(1 / 1.15) }
                Button {
                    orbit.zoom = 1
                    orbit.pan = .zero
                } label: {
                    Text("\(Int((orbit.zoom*100).rounded()))%").frame(width: 46, height: 29)
                        .font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundColor(.ink)
                }.buttonStyle(.plain).help("恢复原始缩放")
                TinyButton(icon: "plus", help: "放大") { zoom(1.15) }
                Divider().frame(height: 15).padding(.horizontal, 5)
                TinyButton(icon: "viewfinder", help: "复位视角（双击画布）") { choose(.iso) }
            }.padding(4).floatingControls().fixedSize()
        }.fixedSize()
    }
}

struct AtlasWindow: View {
    let s: AtlasState
    @ObservedObject private var navigation: WorkspaceNavigation

    init(s: AtlasState) {
        self.s = s
        navigation = s.workspaceNavigation
    }
    private static let appIcon = Bundle.main.url(forResource: "Kumo", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }
    @Environment(\.staticRendering) private var snapshot
    var body: some View {
        ZStack(alignment: .top) {
            if snapshot {
                if navigation.current == .keyboard { KeyboardWorkspace(scene: s.keyboardView, input: s.input) }
                else { MouseWorkspace(s: s) }
            } else {
                WorkspaceDeck(state: s, selection: navigation.current)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            header
        }.frame(minWidth: 990, minHeight: 674)
            .background(WorkspaceBackground()).foregroundColor(.ink)
            .ignoresSafeArea()
            .modifier(KeyEditorPresentation(input: s.input))
            .modifier(KeyboardBindingPresentation(bindings: s.input.keyboardBindings))
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 8) {
                if let appIcon = Self.appIcon {
                    Image(nsImage: appIcon).resizable().interpolation(.high)
                        .frame(width: 28, height: 28).accessibilityHidden(true)
                } else {
                    Image(systemName: "computermouse.fill").font(.system(size: 19)).foregroundColor(.wire)
                }
                Text(s.input.editingPreview ? "Kumo · 编辑预览" : "Kumo").font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 12)
            }.padding(.leading, 91).padding(.trailing, 16)
            let workspaces = DeviceWorkspace.allCases
            GlassSegments(
                title: "设备类型", labels: workspaces.map(\.rawValue),
                selected: workspaces.firstIndex(of: navigation.current), step: 88
            ) { s.selectWorkspace(workspaces[$0]) }
        }.frame(height: 62)
    }
}

struct MouseWorkspace: View {
    @ObservedObject var s: AtlasState
    private var hasModel: Bool { s.device != nil || s.preview != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                devices
                HStack(spacing: 2) {
                    if !s.input.editingPreview {
                        TinyButton(icon: "arrow.clockwise", help: "重新检测鼠标") { s.refresh() }.disabled(s.scanning)
                    }
                    TinyButton(icon: "info.circle", help: "设备详情", chosen: s.info) { s.info.toggle() }
                        .popover(isPresented: $s.info, arrowEdge: .bottom) { DeviceDetails(s: s) }
                }.padding(4).floatingControls()
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 16).frame(height: 62)
            content
        }
    }

    @ViewBuilder private var devices: some View {
        if s.preview != nil {
            Button {
                s.showModel(nil)
            } label: {
                Label(s.device == nil ? "结束预览" : "返回当前设备", systemImage: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .medium)).padding(.horizontal, 13).frame(height: 36)
            }.buttonStyle(.plain).floatingControls()
        } else if s.devices.count == 2 && Set(s.devices.map(\.profile)) == [.g502, .g304] {
            let devices = s.devices
            GlassSegments(
                title: "鼠标机型",
                labels: devices.map { $0.isG502X ? "G502 X" : ($0.name.hasPrefix("G305") ? "G305" : "G304") },
                selected: devices.firstIndex { $0.id == s.device?.id }, step: 64,
                descriptions: devices.map(\.name)
            ) { index in
                let target = devices[index]
                if target.id != s.device?.id, s.devices.contains(target) { s.switchDevice(target) }
            }.id(devices.map(\.id))
        } else if s.devices.count > 1 {
            Menu("已连接 \(s.devices.count) 只") {
                ForEach(s.devices) { d in Button(d.name) { s.switchDevice(d) } }
            }.fixedSize().menuStyle(.borderlessButton).padding(.horizontal, 12).frame(height: 36).floatingControls()
        } else {
            HStack(spacing: 6) {
                Circle().fill(s.scanning ? .orange : (s.device != nil ? .green : Color.low)).frame(width: 7, height: 7)
                Text(s.scanning ? "正在识别" : (s.device != nil ? "设备已连接" : "未检测到鼠标"))
            }.font(.system(size: 12, weight: .medium)).foregroundColor(.low).padding(.trailing, 6)
        }
    }

    private var content: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if hasModel {
                    modelHeader
                    CanvasBridge(state: s).frame(maxWidth: .infinity, maxHeight: .infinity)
                    footer
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "computermouse").font(.system(size: 48, weight: .light))
                            .foregroundColor(.wire).accessibilityHidden(true)
                        Text(s.scanning ? "正在识别鼠标" : (s.sleepingReceivers > 0 ? "接收器已连接" : "连接鼠标"))
                            .font(.title2.weight(.semibold))
                        if s.scanning {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(s.sleepingReceivers > 0 ? "轻轻移动鼠标以唤醒设备。" : "连接外接鼠标后，Kumo 会自动载入对应配置。")
                                .foregroundColor(.low)
                            Button("重新检测") { s.refresh() }.primaryAction().controlSize(.large).padding(.top, 4)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.frame(maxWidth: .infinity)
            SidePanel(s: s, navigation: s.navigation).frame(width: 366)
                .background(InspectorBackground()).padding(.trailing, 12).padding(.bottom, 12)
        }
    }

    private var modelHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(s.definition?.brand ?? "HID").tracking(1.1).foregroundColor(.wire)
                    Text("·").foregroundColor(.sub)
                    Text(s.linkName).foregroundColor(.low)
                    if !s.input.editingPreview {
                        Menu {
                            Button((s.preview == nil ? "✓  " : "") + "跟随当前设备") { s.showModel(nil) }
                            Divider()
                            ForEach(s.library.models) { model in
                                Button((s.preview == model.id ? "✓  " : "") + model.name) { s.showModel(model.id) }
                            }
                            Divider()
                            Button("导入机型…") { s.importMouse() }
                            if let id = s.definition?.id { Button("导出当前机型…") { s.exportMouse(id) } }
                        } label: {
                            Text(s.preview == nil ? "模型预览" : "切换机型")
                        }
                        .menuStyle(.borderlessButton).fixedSize().font(.system(size: 12, weight: .medium))
                        .help("查看其他机型或返回自动识别")
                    }
                }.font(.system(size: 11.5, weight: .semibold))
                Text(s.heading).font(.system(size: 27, weight: .semibold)).tracking(-0.6)
                    .lineLimit(1).minimumScaleFactor(0.60).help(s.heading)
                HStack(spacing: 9) {
                    if s.supportsReceiverStatus && (s.lastResolution != nil || s.lastProfile != nil || s.lastBattery != nil) {
                        if let battery = s.lastBattery { BatteryLabel(reading: battery) }
                        if let dpi = s.lastResolution { Label("\(String(dpi)) DPI", systemImage: "scope") }
                        if let slot = s.lastProfile { Label("板载配置 \(slot)", systemImage: "memorychip") }
                        if s.testing && s.feedback != nil { Text("已变化").foregroundColor(.wire) }
                    } else {
                        Text(s.definition?.formattedSize ?? s.details)
                    }
                }.font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundColor(.low)
                    // The first sensor reply must not move the canvas during the reveal.
                    .lineLimit(1).minimumScaleFactor(0.84).frame(height: 18)
                    .help(s.definition?.formattedSize ?? s.details)
            }
            Spacer(minLength: 1)
            if hasModel {
                HStack(spacing: 2) {
                    ToolChoice(text: "标注", symbol: "tag", active: s.labels) { s.labels.toggle() }.help("显示按键编号与引线")
                    ToolChoice(text: "网格", symbol: "square.grid.3x3", active: s.grid) { s.grid.toggle() }.help(
                        "显示曲面结构线")
                    ToolChoice(text: "透视", symbol: "cube.transparent", active: s.hidden) { s.hidden.toggle() }.help(
                        "显示被遮挡的边")
                }.padding(4).floatingControls().fixedSize()
            }
        }.padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 8)
    }

    private var footer: some View {
        VStack(spacing: 9) {
            CameraBar(
                views: Pose.allCases, orbit: $s.orbit, revision: s.modelRevision,
                preview: { if s.scrubPose != $0 { s.scrubPose = $0 } },
                choose: { s.setView($0) }, zoom: s.zoom)
            HStack(spacing: 14) {
                if s.testing {
                    Label("在画布内点按或滚动，查看右侧检测状态", systemImage: "dot.radiowaves.left.and.right")
                        .foregroundColor(.wire)
                } else {
                    Label("拖动旋转", systemImage: "rotate.3d")
                    Label("滚轮缩放", systemImage: "computermouse")
                    Label("Shift + 拖动平移", systemImage: "move.3d")
                }
            }.font(.system(size: 12)).foregroundColor(.low).frame(height: 16)
        }.padding(.top, 8).padding(.bottom, 16)
    }
}
struct DeviceDetails: View {
    @ObservedObject var s: AtlasState
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("设备详情").font(.headline)
            if let device = s.device {
                detail("设备名称", device.name)
                detail("接口", device.transport + "  /  " + device.nameSource)
                detail("VID / PID", String(format: "%04X : %04X", device.vendorID, device.productID))
                detail("HID 按键容量", device.reportedButtons.map { String($0) } ?? "未报告")
                if !s.showingPreview, let dpi = s.lastResolution { detail("当前分辨率", "\(dpi) DPI") }
                if !s.showingPreview, let battery = s.lastBattery { detail("鼠标电量", battery.descriptionText) }
                if !s.showingPreview, let bank = s.lastProfile { detail("板载配置", "\(bank)") }
                if device.isG502X { detail("实体布局", "9 个 G 键 + 2 个滚轮侧倾键") }
                if device.isG304 { detail("实体布局", "6 个按键，含滚轮按压") }
                if !s.isBuiltin, let model = s.definition { detail("机型配置", model.name) }
                if s.preview != nil { detail("预览机型", s.heading) }
            } else {
                Text(s.preview == nil ? "未检测到外接鼠标。连接后可查看设备详情。" : "未检测到外接鼠标，当前展示预览模型。")
            }
            if s.device != nil {
                detail("输入监控", s.canRequestInput ? "未授权 · 可使用窗口测试" : "已授权")
            }
            Divider()
            Text("HID 容量来自设备或接收器，可能大于实体按键数。线框按机型匹配，尺寸为参考值。功能栏优先显示自定义动作，再显示读到的板载设置或参考默认值。")
            Text("测试只在本应用位于前台时工作。窗口事件可能来自其他指针设备。接收器支持时会显示 DPI 和配置变化，设备状态不能唯一确定实体键。机械开关可能没有系统事件。")
        }.font(.system(size: 13)).foregroundColor(.ink).lineSpacing(3).frame(width: 300).padding(21)
    }
    func detail(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Color.sub)
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium, design: .monospaced))
        }
    }
}
