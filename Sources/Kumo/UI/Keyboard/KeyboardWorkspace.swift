import SwiftUI

/// Only the destination is published. Intermediate frames belong to the viewport.
final class KeyboardScene: ObservableObject {
    static let views = Pose.allCases
    @Published var orbit = Orbit.keyboard(.iso)
    @Published var scrubPose: Pose?
    @Published var labels = true
    @Published private(set) var layer = KeyboardLayer.assembled
    @Published var kind = SwitchKind.linear
    @Published private(set) var expanded = false
    private var closedOrbit = Orbit.keyboard(.iso)
    @Published var notes = true
    private var boardOrbit = Orbit.keyboard(.iso)
    private var switchOrbit = KeyboardLayer.exploded.orbit(.iso)
    @Published private(set) var lights: Set<String> = ["NumLock"]
    @Published private(set) var ready = false
    private var preparing = false

    var pose: Pose? { scrubPose ?? orbit.pose }
    var model: Shell { layer.model(for: kind) }
    private func preset(_ pose: Pose) -> Orbit {
        expanded && pose == .iso ? KeyboardStack.presentation : layer.orbit(pose)
    }
    var camera: Orbit {
        guard let scrubPose, scrubPose != orbit.pose else { return orbit }
        return preset(scrubPose)
    }

    func toggleExpansion() {
        guard layer == .assembled else { return }
        scrubPose = nil
        if expanded {
            orbit = closedOrbit
        } else {
            closedOrbit = orbit
            orbit = KeyboardStack.presentation
        }
        expanded.toggle()
    }

    func show(_ next: KeyboardLayer) {
        guard next != layer else { return }
        if expanded { toggleExpansion() }
        scrubPose = nil
        if next == .exploded {
            boardOrbit = orbit
            orbit = switchOrbit
        } else if layer == .exploded {
            switchOrbit = orbit
            orbit = boardOrbit
        }
        layer = next
    }

    func prepare(synchronously: Bool = false) {
        guard !preparing else { return }
        preparing = true
        let initial = kind
        if synchronously {
            _ = KeyboardStack.shared(initial)
            ready = true
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            _ = KeyboardStack.shared(initial)
            DispatchQueue.main.async { [weak self] in self?.ready = true }
        }
    }

    func choose(_ pose: Pose) {
        guard Self.views.contains(pose) else { return }
        scrubPose = nil
        orbit = preset(pose)
    }

    func zoom(_ factor: Double) {
        orbit.zoom = clamp(orbit.zoom * factor, 0.45, 3.5)
    }

    func toggleLight(for id: String) {
        guard KeyboardLayout.standard.indicators.contains(where: { $0.key == id }) else { return }
        if !lights.insert(id).inserted { lights.remove(id) }
    }
}

struct KeyboardOptions: View {
    @ObservedObject var mode: KeyboardMode
    let preview: Bool
    @PanelState private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "command").foregroundColor(mode.enabled ? .wire : .low)
                Text("Mac 模式")
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.low)
            }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 38)
        }
        .buttonStyle(PanelButtonStyle()).floatingControls()
        .accessibilityValue(mode.enabled ? "已开启" : "已关闭")
        .help("查看外接键盘与修饰键设置")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            ViewThatFits(in: .vertical) {
                KeyboardPreference(mode: mode, preview: preview).fixedSize(horizontal: false, vertical: true)
                ScrollView { KeyboardPreference(mode: mode, preview: preview) }.enhancedWheelRegion()
            }.frame(width: 340).frame(maxHeight: 450).padding(12)
        }
        .onAppear { if preview { mode.update() } }
    }
}

struct KeyboardWorkspace: View {
    @ObservedObject var scene: KeyboardScene
    @AppStorage("Kumo.keyboard.pressSound") private var pressSound = true
    let input: InputController
    private var description: String {
        switch scene.layer {
        case .assembled: return scene.expanded ? "整机分层" : "全尺寸机械键盘"
        case .switches: return "机械轴与定位板"
        case .pcb: return "双面电路板"
        case .exploded: return scene.kind.title + "拆解"
        }
    }
    private var hint: String {
        switch scene.layer {
        case .assembled: return scene.expanded ? "点按键帽或轴体试轴 · 收起后可自定义" : "点按键帽自定义 · ⌥ 点按试轴或预览指示灯"
        case .switches: return "点按轴体查看拆解 · ⌥ 点按试轴"
        case .pcb: return "矩阵示意 · 正面看行走线，底面看列走线"
        case .exploded: return "立体视角可查看轴芯触脚的" + scene.kind.feature
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                KeyboardAssignments(bindings: input.keyboardBindings)
                KeyboardOptions(mode: input.keyboard, preview: input.editingPreview)
            }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 16).frame(height: 62)
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(scene.layer == .exploded ? "MX" : "ANSI").tracking(1.1).foregroundColor(.wire)
                        Text("·").foregroundColor(.sub)
                        Text(scene.layer == .exploded ? "十字轴示意" : "\(KeyboardLayout.standard.rawValue) 键")
                            .foregroundColor(.low)
                    }.font(.system(size: 11.5, weight: .semibold))
                    Text(description).font(.system(size: 27, weight: .semibold))
                }
                Spacer()
                if scene.layer != .pcb {
                    GlassSegments(
                        title: "轴体类型", labels: SwitchKind.allCases.map(\.title),
                        selected: SwitchKind.allCases.firstIndex(of: scene.kind), step: 65
                    ) {
                        scene.kind = SwitchKind.allCases[$0]
                    }
                }
                if scene.layer == .assembled {
                    HStack(spacing: 2) {
                        ToolChoice(text: "键帽字符", symbol: "keyboard", active: scene.labels) {
                            scene.labels.toggle()
                        }.help("显示键帽字符与指示灯名称")
                        ToolChoice(
                            text: scene.expanded ? "收起" : "展开", symbol: "square.3.layers.3d",
                            active: scene.expanded
                        ) { scene.toggleExpansion() }
                        .help(scene.expanded ? "合拢七层并恢复原视角" : "沿装配轴展开键盘")
                    }.padding(4).floatingControls()
                } else if scene.layer == .exploded {
                    ToolChoice(text: "部件标注", symbol: "tag", active: scene.notes) {
                        scene.notes.toggle()
                    }.padding(4).floatingControls().help("在立体视角显示轴体部件名称")
                }
                GlassSegments(
                    title: "键盘结构", labels: KeyboardLayer.allCases.map(\.title),
                    selected: KeyboardLayer.allCases.firstIndex(of: scene.layer), step: 77
                ) {
                    scene.show(KeyboardLayer.allCases[$0])
                }
            }.padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 8)

            ZStack {
                if scene.ready || scene.layer != .assembled {
                    KeyboardCanvas(scene: scene, bindings: input.keyboardBindings, soundEnabled: pressSound)
                        .accessibilityLabel(description + "线框预览")
                } else {
                    ProgressView().controlSize(.small)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()

            VStack(spacing: 9) {
                HStack(spacing: 12) {
                    CameraBar(
                        views: KeyboardScene.views, orbit: $scene.orbit,
                        preview: { if scene.scrubPose != $0 { scene.scrubPose = $0 } },
                        choose: scene.choose, zoom: scene.zoom)
                    TinyButton(icon: pressSound ? "speaker.wave.2" : "speaker.slash",
                               help: pressSound ? "关闭试轴声音" : "开启试轴声音") {
                        pressSound.toggle()
                    }.padding(4).floatingControls()
                }
                HStack(spacing: 14) {
                    Label("拖动旋转", systemImage: "rotate.3d")
                    Label("Shift + 拖动平移", systemImage: "move.3d")
                    Label("滚轮缩放", systemImage: "computermouse")
                    Label(hint, systemImage: scene.layer == .assembled ? "keyboard" : "info.circle")
                }.font(.system(size: 12)).foregroundColor(.low).frame(height: 16)
            }.padding(.top, 8).padding(.bottom, 16)
        }.onAppear { scene.prepare() }
    }
}
