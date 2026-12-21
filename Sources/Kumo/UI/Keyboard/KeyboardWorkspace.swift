import SwiftUI

struct KeyboardWorkspace: View {
    @ObservedObject var scene: KeyboardScene
    @AppStorage(SwitchAudition.soundKey) private var pressSound = true
    let bindings: KeyboardBindings
    @ObservedObject var nav: WorkspaceNavigation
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
            HStack(spacing: 8) {
                ModelHeading(title: description) {
                    Text(scene.layer == .exploded ? "MX" : "ANSI").foregroundColor(.wire).fontWeight(.semibold)
                    Text(scene.layer == .exploded ? "十字轴示意" : "\(KeyboardLayout.standard.rawValue) 键")
                }
                Spacer(minLength: 6)
                let layers = KeyboardLayer.allCases
                GlassSegments(
                    title: "键盘结构", labels: layers.map(\.title),
                    selected: layers.firstIndex(of: scene.layer), step: 72
                ) {
                    scene.show(layers[$0])
                }
            }.padding(.horizontal, 24).padding(.top, 21)
            layerTools.frame(height: 50)
            ZStack {
                if scene.ready || scene.layer != .assembled {
                    KeyboardCanvas(scene: scene, bindings: bindings, soundEnabled: pressSound)
                        .accessibilityLabel(description + "线框预览")
                } else {
                    ProgressView().controlSize(.small)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()

            ModelFooter(hint: hint) {
                CameraBar(
                    views: KeyboardScene.views, orbit: $scene.orbit,
                    preview: { if scene.scrubPose != $0 { scene.scrubPose = $0 } },
                    choose: scene.choose, zoom: scene.zoom)
            }
        }
        .onAppear { scene.prepare() }
    }
    @ViewBuilder private var layerTools: some View {
        HStack(spacing: 10) {
            if nav.collapsed.contains(.keyboard), scene.layer != .pcb {
                SwitchPicker(scene: scene)
            }
            HStack(spacing: 3) {
                switch scene.layer {
                case .assembled:
                    ToolChoice(text: "键帽字符", symbol: "keyboard", active: scene.labels) {
                        scene.labels.toggle()
                    }.help("切换键帽字符和指示灯名称")
                    ToolChoice(
                        text: scene.expanded ? "收起" : "展开", symbol: "square.3.layers.3d",
                        active: scene.expanded
                    ) { scene.toggleExpansion() }
                    .help(scene.expanded ? "合拢七层并恢复原视角" : "展开键盘的七层结构")
                case .exploded:
                    ToolChoice(text: "部件标注", symbol: "tag", active: scene.notes) {
                        scene.notes.toggle()
                    }.help("在立体视角显示轴体部件名称")
                case .switches:
                    ToolChoice(text: "查看单轴", symbol: "magnifyingglass", active: false) {
                        scene.show(.exploded)
                    }
                case .pcb:
                    ToolChoice(text: "正面行线", symbol: "arrow.left.and.right", active: scene.pose == .top) {
                        scene.choose(.top)
                    }
                    ToolChoice(text: "背面列线", symbol: "arrow.up.and.down", active: scene.pose == .bottom) {
                        scene.choose(.bottom)
                    }
                }
                if nav.collapsed.contains(.keyboard) && (scene.layer == .assembled || scene.layer == .switches) {
                    SoundButton(enabled: $pressSound)
                }
            }.padding(4).floatingControls()
        }
    }
}
