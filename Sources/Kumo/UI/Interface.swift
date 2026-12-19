import AtlasCore
import AtlasHardware
import SwiftUI

extension Color {
    init(_ hex: Int) { self.init(nsColor: NSColor(rgb: hex)) }
    static let mintWire = Color(0x61E2D0)
    static let paper = Color(0x101419)
    static let chrome = Color(0x191E25)
    static let panel = Color(0x171C22)
    static let rule = Color(0x2A323C)
    static let ink = Color(0xE9EEF3)
    static let sub = Color(0x9DAAB9)
    static let low = Color(0x8694A5)
    static let inset = Color(0x222A33)
}
final class HoverState: ObservableObject {
    @Published var over: Pose?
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
                .frame(width: 31, height: 30).contentShape(Rectangle())
                .foregroundColor(chosen ? .mintWire : (mouse.inside ? .white : .sub))
                .background(RoundedRectangle(cornerRadius: 7).fill(mouse.inside ? Color.white.opacity(0.09) : .clear))
        }.buttonStyle(.plain).onHover { mouse.inside = $0 }.help(help).accessibilityLabel(help)
    }
}

struct BackgroundGrid: View {
    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            for x in stride(from: 12, to: size.width, by: 22 as CGFloat) {
                for y in stride(from: 12, to: size.height, by: 22 as CGFloat) {
                    path.addEllipse(in: CGRect(x: x, y: y, width: 1.25, height: 1.25))
                }
            }
            ctx.fill(path, with: .color(Color(0x8DA8BD).opacity(0.17)))
        }.allowsHitTesting(false)
    }
}

struct ViewPicker: View {
    @ObservedObject var s: AtlasState
    @StateObject private var mouse = HoverState()
    var body: some View {
        HStack(spacing: 1) {
            ForEach(Pose.allCases, id: \.self) { pose in
                let active = s.orbit.pose == pose
                Button {
                    s.setView(pose)
                } label: {
                    Text(pose.rawValue).font(.system(size: 12, weight: active ? .semibold : .regular))
                        .frame(width: 52, height: 25)
                        .foregroundColor(active ? .ink : .sub)
                        .background(
                            RoundedRectangle(cornerRadius: 5).fill(
                                active ? Color(0x35424D) : mouse.over == pose ? .white.opacity(0.06) : .clear)
                        )
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).onHover { mouse.over = $0 ? pose : nil }
            }
        }.padding(3).background(Color(0x10151B), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.075), lineWidth: 1))
    }
}

struct AtlasWindow: View {
    @ObservedObject var s: AtlasState
    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.rule).frame(height: 1)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    ZStack {
                        Color.paper
                        BackgroundGrid()
                        VStack(spacing: 0) {
                            modelHeader
                            if s.device == nil && s.preview == nil {
                                VStack(spacing: 14) {
                                    Image(systemName: "computermouse").font(.system(size: 44, weight: .light))
                                        .foregroundColor(.mintWire)
                                    Text(
                                        s.scanning
                                            ? "正在查询设备…" : (s.sleepingReceivers > 0 ? "接收器在线，移动鼠标以唤醒" : "接入鼠标，自动载入对应配置")
                                    ).foregroundColor(.sub)
                                    if !s.scanning { Button("重新检测") { s.refresh() }.buttonStyle(.borderless) }
                                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                CanvasBridge(state: s).frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            if s.device != nil || s.preview != nil { footer }
                        }
                    }
                }.frame(maxWidth: .infinity)
                Rectangle().fill(Color.rule).frame(width: 1)
                SidePanel(s: s, input: s.input).frame(width: 348)
            }
        }.frame(minWidth: 990, minHeight: 674)
            .background(Color.paper).foregroundColor(.ink)
            .preferredColorScheme(.dark).tint(.mintWire)
            .ignoresSafeArea()
    }
    var header: some View {
        ZStack {
            HStack(spacing: 9) {
                Image(systemName: "cube.transparent").font(.system(size: 20, weight: .medium)).foregroundColor(
                    .mintWire)
                Text("Kumo").font(.system(size: 16, weight: .semibold))
                Spacer()
                Circle().fill(s.scanning ? .orange : (s.device != nil ? Color.mintWire : .low)).frame(
                    width: 7, height: 7)
                if s.preview != nil {
                    Button {
                        s.showModel(nil)
                    } label: {
                        Label("返回当前设备", systemImage: "arrow.uturn.backward").font(.system(size: 12, weight: .medium))
                    }.buttonStyle(.plain).foregroundColor(.mintWire)
                } else if s.devices.count == 2 && Set(s.devices.map(\.profile)) == [.g502, .g304] {
                    HStack(spacing: 3) {
                        ForEach(s.devices) { d in
                            let current = d.id == s.device?.id
                            Button {
                                if !current { s.switchDevice(d) }
                            } label: {
                                Text(d.isG502X ? "G502 X" : (d.name.hasPrefix("G305") ? "G305" : "G304"))
                                    .font(.system(size: 12, weight: .semibold)).foregroundColor(
                                        current ? .mintWire : .sub
                                    )
                                    .frame(width: 64, height: 26)
                                    .background(
                                        current ? Color.mintWire.opacity(0.12) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).help("查看 " + d.name + " 的配置")
                                .accessibilityLabel(d.name).accessibilityAddTraits(current ? .isSelected : [])
                        }
                    }.padding(3).background(Color.paper, in: RoundedRectangle(cornerRadius: 8))
                } else if s.devices.count > 1 {
                    Menu("已连接 \(s.devices.count) 只") {
                        ForEach(s.devices) { d in Button(d.name) { s.switchDevice(d) } }
                    }.fixedSize().menuStyle(.borderlessButton)
                } else {
                    Text(s.scanning ? "正在识别" : (s.device != nil ? "设备已连接" : "未检测到鼠标"))
                        .font(.system(size: 12, weight: .medium)).foregroundColor(.sub)
                }
                Rectangle().fill(Color.rule).frame(width: 1, height: 17).padding(.horizontal, 5)
                TinyButton(icon: "arrow.clockwise", help: "重新检测鼠标") { s.refresh() }.disabled(s.scanning)
                TinyButton(icon: "info.circle", help: "设备详情", chosen: s.info) { s.info.toggle() }
                    .popover(isPresented: $s.info, arrowEdge: .bottom) { DeviceDetails(s: s) }
            }.padding(.leading, 89).padding(.trailing, 16)
            ViewPicker(s: s)
        }.frame(height: 55).background(Color.chrome)
    }
    var modelHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 9) {
                    Text(s.definition?.brand ?? "HID").tracking(1.5).foregroundColor(.mintWire)
                    Text("/").foregroundColor(Color(0x586775))
                    Text(s.linkName).foregroundColor(.sub)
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
                        Text("模型预览")
                    }
                    .menuStyle(.borderlessButton).fixedSize().font(.system(size: 12, weight: .medium))
                    .help("查看其他机型或返回自动识别")
                }.font(.system(size: 11, weight: .semibold, design: .monospaced))
                Text(s.heading).font(.system(size: 26, weight: .semibold, design: .default)).tracking(-0.5).lineLimit(1)
                    .minimumScaleFactor(0.60)
                Text(s.tab == .layout ? s.definition?.formattedSize ?? s.details : s.details)
                    .foregroundColor(.low).font(.system(size: 12, weight: .regular, design: .monospaced))
            }
            Spacer()
            if s.device != nil || s.preview != nil {
                HStack(spacing: 4) {
                    mode("tag", "标注", s.labels, "显示按键编号与引线") { s.labels.toggle() }
                    mode("square.grid.3x3", "网格", s.grid, "显示曲面结构线") { s.grid.toggle() }
                    mode("cube.transparent", "透视", s.hidden, "显示被遮挡的边") { s.hidden.toggle() }
                }.padding(4).background(Color(0x191F26), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.rule, lineWidth: 1))
            }
        }.padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 8)
    }
    func mode(_ image: String, _ label: String, _ selected: Bool, _ tip: String, _ act: @escaping () -> Void)
        -> some View
    {
        Button(action: act) {
            HStack(spacing: 5) {
                Image(systemName: image).font(.system(size: 12))
                Text(label).font(.system(size: 12, weight: .medium))
            }.padding(.horizontal, 9).frame(height: 28)
                .foregroundColor(selected ? Color.mintWire : .sub)
                .background(selected ? Color.mintWire.opacity(0.105) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(tip)
    }
    var footer: some View {
        HStack(spacing: 14) {
            if s.testing {
                Image(systemName: "dot.radiowaves.left.and.right").foregroundColor(.mintWire)
                Text("在画布内点按或滚动，查看右侧检测状态")
            } else {
                Label("拖动旋转", systemImage: "rotate.3d")
                Label("滚轮缩放", systemImage: "computermouse")
                Label("Shift + 拖动平移", systemImage: "move.3d")
            }
            Spacer(minLength: 6)
            HStack(spacing: 1) {
                TinyButton(icon: "minus", help: "缩小") { s.zoom(1 / 1.15) }
                Button {
                    s.orbit.zoom = 1
                    s.orbit.pan = .zero
                } label: {
                    Text("\(Int((s.orbit.zoom*100).rounded()))%").frame(width: 51)
                        .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(.ink)
                }.buttonStyle(.plain).help("恢复原始缩放")
                TinyButton(icon: "plus", help: "放大") { s.zoom(1.15) }
                Rectangle().fill(Color.rule).frame(width: 1, height: 16).padding(.horizontal, 6)
                TinyButton(icon: "viewfinder", help: "复位视角（双击画布）") { s.setView(.iso) }
            }.padding(.horizontal, 4).padding(.vertical, 2)
                .background(Color(0x191F26), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.rule, lineWidth: 1))
        }.font(.system(size: 12)).foregroundStyle(Color.low).padding(.horizontal, 27).padding(.vertical, 18)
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
