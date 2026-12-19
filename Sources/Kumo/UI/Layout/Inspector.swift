import AtlasCore
import AtlasHardware
import SwiftUI

struct Inspector: View {
    @ObservedObject var s: AtlasState
    @ObservedObject var input: InputController
    @StateObject private var mouse = HoverState()
    private final class Dialog: ObservableObject { @Published var showing = false }
    @StateObject private var reset = Dialog()
    private var editable: Bool { s.canTest && !s.testing && !input.bypass }
    private var allControls: [Control] { s.allControls }
    private var assigned: [Control] { allControls.filter { input.binding($0) != nil } }
    private func edit(_ key: Control) {
        guard editable, key.programmable else { return }
        s.hover = nil
        if s.selected != key.id { s.select(key.id, fromList: true) }
        input.customize(key)
    }
    private func board(_ key: Control) -> String {
        guard s.canTest else { return key.action }
        return key.defaultLabel(input.hardware)
    }
    private var detectable: [Control] { allControls.filter(\.programmable) }
    private var identified: Int { detectable.filter { s.seen.contains($0.id) }.count }
    private var inspectorHeader: some View {
        HStack(spacing: 8) {
            if s.testing {
                Text("已识别 \(identified) / \(detectable.count)")
                    .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundColor(.mintWire)
                    .help("跨分组统计按键和滚轮方向，不计机械开关及位置未知的输入。")
                Spacer(minLength: 1)
                Button("清空记录") { s.clearTestResults() }
                    .font(.system(size: 12, weight: .medium)).buttonStyle(.plain)
                    .foregroundColor(.sub).disabled(s.seen.isEmpty && s.feedback == nil && s.lastEvent == nil)
                    .help("仅清除这次测试的检测结果，保留按键配置和位置标注")
            } else {
                Text("按键布局").font(.system(size: 16.5, weight: .semibold))
                Spacer(minLength: 1)
                if editable && !assigned.isEmpty {
                    Button {
                        reset.showing = true
                    } label: {
                        Label("全部重置", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .medium)).foregroundColor(.sub)
                    }.buttonStyle(.plain).help("仅重置当前范围的按键功能")
                }
            }
            Button {
                if s.testing { s.stopTesting() } else if s.canTest { s.startTesting() } else { s.showModel(nil) }
            } label: {
                HStack(spacing: 5) {
                    Image(
                        systemName: s.testing
                            ? "stop.circle" : (s.canTest ? "cursorarrow.click.2" : "arrow.uturn.backward"))
                    Text(s.testing ? "结束测试" : (s.canTest ? "测试按键" : "返回当前设备"))
                }.font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    .foregroundColor(s.testing ? .mintWire : Color(0x0C2422))
                    .padding(.horizontal, 10).frame(height: 27)
                    .background(
                        RoundedRectangle(cornerRadius: 7).fill(
                            s.testing ? Color.mintWire.opacity(0.13) : Color.mintWire.opacity(mouse.inside ? 0.83 : 1))
                    )
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).fixedSize().onHover { mouse.inside = $0 }
        }.padding(.horizontal, 19).frame(height: 43)
    }
    private func rowHeight(_ height: CGFloat, groups: [SectionGroup]) -> CGFloat {
        let count = min(9, max(6, groups.reduce(0) { $0 + $1.rows.count }))
        let headers = CGFloat(groups.count * 23 + max(0, groups.count - 1) * 4)
        return clamp((height - headers - 2) / CGFloat(count), 28, 45)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            inspectorHeader
            if s.canTest && !s.testing {
                ApplicationScope(input: input, buttons: true).padding(.horizontal, 19).padding(.bottom, 8)
            }
            if s.hasWheelGroup {
                HStack(spacing: 2) {
                    tab(false, s.isBuiltin ? "G 键" : "按键", s.count(extra: false))
                    tab(true, s.isBuiltin ? "滚轮与开关" : "滚轮与其他", s.count(extra: true))
                }.padding(3).background(Color(0x0F1419), in: RoundedRectangle(cornerRadius: 9)).padding(.horizontal, 19)
            }
            GeometryReader { g in
                let groups = s.groups
                let rowHeight = self.rowHeight(g.size.height, groups: groups)
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groups, id: \.name) { group in
                            HStack {
                                Text(group.name)
                                Spacer()
                                Text(s.testing ? "检测状态" : (s.showingPreview ? "默认功能" : "当前功能"))
                            }.font(.system(size: 11.5, weight: .medium)).foregroundColor(.low)
                                .padding(.horizontal, 24).frame(height: 21, alignment: .bottom).padding(.bottom, 2)
                            ForEach(group.rows) { control in
                                controlRow(control).frame(height: rowHeight)
                            }
                            if group.name != groups.last?.name {
                                Rectangle().fill(Color.rule).frame(height: 1).padding(.horizontal, 21).padding(.top, 3)
                            }
                        }
                        if s.isBuiltin && s.more {
                            Text("滚轮方向可分别设置。机械开关没有按键事件，功能由鼠标控制。")
                                .font(.system(size: 12)).foregroundColor(.sub).lineSpacing(4).padding(.horizontal, 24)
                                .padding(.top, 18)
                        }
                    }
                }.enhancedWheelRegion()
            }
            Rectangle().fill(Color.rule).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Text(status).font(.system(size: 12)).foregroundColor(s.testing ? .mintWire : .sub)
                        .lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading).fixedSize(
                            horizontal: false, vertical: true)
                    if editable, let id = s.selected, let key = s.control(id), key.programmable {
                        Button {
                            edit(key)
                        } label: {
                            Label("自定义", systemImage: "pencil").font(.system(size: 12, weight: .medium))
                                .foregroundColor(.mintWire)
                        }.buttonStyle(.plain)
                    }
                }
                if s.supportsReceiverStatus && (s.lastResolution != nil || s.lastProfile != nil) {
                    HStack(spacing: 10) {
                        Image(systemName: "memorychip").foregroundColor(.mintWire)
                        if let dpi = s.lastResolution { Text("\(String(dpi)) DPI") }
                        if let slot = s.lastProfile { Text("板载配置 \(slot)") }
                        Spacer()
                        if s.testing && s.feedback != nil { Text("已变化").foregroundColor(.mintWire) }
                    }.font(.system(size: 12, weight: .medium)).foregroundColor(.sub)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(Color.inset, in: RoundedRectangle(cornerRadius: 6))
                        .help("显示设备实际返回的状态。DPI 变化可能来自按键、配置或其他软件。")
                }
                if s.testing && s.isBuiltin && (s.unknown != nil || s.hasAliases) {
                    Menu {
                        if s.unknown != nil {
                            ForEach(s.isCompact ? ["G6"] : ["G6", "G7", "G8", "G9"], id: \.self) { key in
                                Button(key + " · " + (s.control(key)?.title ?? "")) { s.mark(key) }
                            }
                        }
                        if s.hasAliases { Button("清除本机型的测试标注") { s.forgetLabels() } }
                    } label: {
                        Text(s.unknown.map { "标注 " + $0 + " 的位置" } ?? "测试标注")
                    }
                    .menuStyle(.borderlessButton).fixedSize().help("仅用于测试高亮，不更改按键行为")
                }
                if s.testing && !input.hasPhysicalStream && !s.direct && !input.inputMonitoring {
                    HStack(spacing: 6) {
                        Text("可在画布内测试，部分按键可能无反馈。")
                            .foregroundColor(.sub).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("允许输入监控") { s.allowDirectInput() }
                            .buttonStyle(.plain).foregroundColor(.mintWire).fixedSize()
                    }.font(.system(size: 12))
                }
            }.padding(.horizontal, 20).padding(.vertical, 11)
        }.background(Color.panel)
            .sheet(item: $input.editor) { selection in
                AtlasKeyEditor(
                    title: selection.control.label + "  " + selection.control.title,
                    scope: input.scopeTitle, trigger: selection.trigger, existing: selection.saved,
                    onSave: { input.commit($0, for: selection) }, onCancel: { input.closeEditor() }
                )
                .preferredColorScheme(.dark).tint(.mintWire)
            }
            .alert("重置当前按键布局？", isPresented: $reset.showing) {
                Button("取消", role: .cancel) {}
                Button("重置", role: .destructive) { input.restore(assigned) }
            } message: {
                Text("仅移除 \(s.heading) 在「\(input.scopeTitle)」中的 \(assigned.count) 项按键自定义。滚动参数、其他应用的独立设置和鼠标板载配置都将保留。")
            }
            .onChange(of: s.device?.id) { _ in reset.showing = false }
            .onChange(of: input.scope) { _ in reset.showing = false }
    }
    private var status: String {
        if s.scanning && s.device == nil && s.preview == nil { return "正在读取设备型号…" }
        if !s.canTest && s.preview != nil { return "机型预览 · 仅显示默认功能" }
        if s.device == nil { return "离线预览 · 连接鼠标后可测试" }
        if s.testing {
            if let feedback = s.feedback { return "设备反馈 · " + feedback }
            let source = input.hasPhysicalStream ? "硬件直读" : (s.direct ? "设备与窗口" : "窗口事件")
            if let last = s.lastEvent {
                if s.unknown == last { return source + " · 已收到按键 " + last.dropFirst() + "，位置待确认" }
                let action = s.control(last)
                let name = (action?.label ?? last) + "  " + (action?.title ?? "按键")
                return source + "  ·  " + name + (s.pressed.contains(last) ? " 按下" : " 已松开")
            }
            return input.driverNotice ?? (source + " · 请在画布内点按或滚动。")
        }
        if input.bypass { return "已排除此应用。选择「继承」或「自定」后可编辑。" }
        if let id = s.selected, let control = s.control(id) {
            if !control.programmable { return control.title + " · 机械开关" }
            return control.label + "  " + control.title + "  ·  "
                + (input.hardware?.button(for: id) == nil ? "默认 " : "板载 ") + board(control)
        }
        if let notice = input.driverNotice { return notice }
        if input.selectedRule?.buttons == nil && input.scope != nil { return "继承全局按键，保存后将为此应用单独设置。" }
        return "点按键名称定位，点右侧功能自定义。"
    }
    private func tab(_ extra: Bool, _ label: String, _ count: String) -> some View {
        let active = (extra == s.more)
        return Button {
            s.more = extra
            s.selected = nil
            s.hover = nil
            if !extra && s.orbit.pose == .bottom { s.setView(.iso) }
        } label: {
            HStack(spacing: 6) {
                Text(label).font(.system(size: 12.5, weight: .medium))
                Text(count).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundColor(
                    active ? .mintWire : .low)
            }.frame(maxWidth: .infinity).frame(height: 26)
                .foregroundColor(active ? .ink : .sub)
                .background(active ? Color(0x29333C) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func actionLabel(_ key: Control, _ text: String, _ custom: Bool) -> some View {
        let label = "自定义 \(key.label) \(key.title)，当前为\(text)"
        let fill: Color = custom ? Color.mintWire.opacity(0.08) : Color.inset.opacity(0.75)
        return Button {
            self.edit(key)
        } label: {
            HStack(spacing: 5) {
                Spacer(minLength: 0)
                Text(text).font(.system(size: 12.4, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundColor(.low)
            }.padding(.horizontal, 8).frame(width: 125, height: 24)
                .foregroundColor(custom ? Color.mintWire : Color.sub)
                .background(fill, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).help(label)
    }
    private func detection(_ key: Control, live: Bool) -> some View {
        let seen = s.seen.contains(key.id)
        let label = !key.programmable ? "机械开关" : (live ? "按下" : (seen ? "已识别" : "待测"))
        let symbol =
            !key.programmable ? "lock" : (live ? "circle.inset.filled" : (seen ? "checkmark.circle.fill" : "circle"))
        return HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
            Text(label).font(.system(size: 12, weight: live ? .semibold : .medium))
        }.foregroundColor((seen || live) && key.programmable ? .mintWire : .low)
            .accessibilityElement(children: .ignore).accessibilityLabel(key.title + "，" + label)
    }
    private func controlRow(_ c: Control) -> some View {
        let live = s.testing && s.pressed.contains(c.id)
        let active = live || (!s.testing && (s.hover ?? s.selected) == c.id)
        return HStack(spacing: 6) {
            Button {
                if !s.testing { s.select(c.id, fromList: true) }
            } label: {
                HStack(spacing: 10) {
                    Text(c.label).font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(active ? Color(0x0C2422) : .mintWire)
                        .frame(width: 34, height: 22)
                        .background(active ? Color.mintWire : Color(0x1B3034), in: RoundedRectangle(cornerRadius: 5))
                    Text(c.title).font(.system(size: 13.2, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).allowsHitTesting(!s.testing).help("在模型中定位 " + c.title)
            if s.testing {
                detection(c, live: live)
            } else if editable && c.programmable {
                let bound = input.binding(c)
                let text = bound.map { $0.isEnabled ? AtlasBindingLabel.action($0) : "已停用" } ?? board(c)
                actionLabel(c, text, bound != nil)
                if bound != nil {
                    Button {
                        input.restore([c])
                    } label: {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 12, weight: .semibold))
                            .frame(width: 21, height: 25).contentShape(Rectangle()).foregroundColor(.sub)
                    }.buttonStyle(.plain).accessibilityLabel("重置 " + c.label)
                        .help("重置 " + c.title + "，恢复" + board(c))
                } else {
                    Color.clear.frame(width: 21, height: 1)
                }
            } else {
                Text(board(c)).font(.system(size: 12)).foregroundColor(.sub)
                if !c.programmable { Image(systemName: "lock").font(.system(size: 10)).foregroundColor(.low) }
            }
        }.padding(.horizontal, 9).frame(maxHeight: .infinity)
            .background(active ? Color.mintWire.opacity(0.085) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 12).onHover { inside in
                if !s.testing {
                    if inside { s.hover = c.id } else if s.hover == c.id { s.hover = nil }
                }
            }
    }
}
