import SwiftUI

struct KeyboardWorkspace: View {
    @ObservedObject var scene: KeyboardScene
    @AppStorage(SwitchAudition.soundKey) private var pressSound = true
    let bindings: KeyboardBindings
    @ObservedObject var nav: WorkspaceNavigation
    @PanelState private var choosingModel = false
    @ObservedObject var mode: KeyboardMode
    @Environment(\.staticRendering) private var snapshot
    private var detected: [KeyboardVariant] {
        KeyboardVariant.allCases.filter { model in
            model.magicModel.map(mode.magicKeyboards.contains) == true
        }
    }
    private var model: KeyboardVariant { scene.variant }
    private var description: String {
        if scene.apple != nil { return model.title }
        switch scene.layer {
        case .assembled: return scene.expanded ? "整机分层" : "全尺寸机械键盘"
        case .switches: return "机械轴与定位板"
        case .pcb: return "双面电路板"
        case .exploded: return scene.kind.title + "拆解"
        }
    }
    private var hint: String {
        if scene.apple != nil { return "点按键帽自定义 · 拖动旋转 · 滚轮缩放" }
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
                heading
                Spacer(minLength: 6)
                GlassSegments(
                    title: "键盘类型", labels: ["MacBook 内置键盘", "外接键盘"],
                    selected: model.laptop ? 0 : 1, step: 132
                ) { scene.switchFamily(laptop: $0 == 0, detected: detected) }
            }.padding(.horizontal, 24).padding(.top, 21)
            if scene.apple != nil {
                appleTools.frame(height: 50)
            } else {
                layerTools.frame(height: 50)
            }
            ZStack {
                if scene.apple != nil || scene.ready || scene.layer != .assembled {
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
        .onAppear {
            scene.prepare()
            if !snapshot { scene.followExternal(detected) }
        }
        .onChange(of: detected) { keyboards in
            if !snapshot && bindings.selection == nil { scene.followExternal(keyboards) }
        }
    }
    private func status(_ model: KeyboardVariant) -> String {
        if !snapshot && model == KeyboardVariant.local { return "本机" }
        if detected.contains(model) { return "已连接" }
        return model == .mechanical ? "通用" : "预览"
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                choosingModel.toggle()
            } label: {
                HStack(spacing: 7) {
                    Text(model.title).font(.system(size: 22, weight: .semibold)).tracking(-0.4)
                        .lineLimit(1).minimumScaleFactor(0.72)
                    Image(systemName: "chevron.down.circle").font(.system(size: 16)).foregroundColor(.sub)
                }.contentShape(Rectangle())
            }
            .buttonStyle(PanelButtonStyle()).help("切换键盘机型").accessibilityLabel("切换机型，" + model.title)
            .popover(isPresented: $choosingModel, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(KeyboardVariant.allCases.filter { $0.laptop == model.laptop }, id: \.self) { choice in
                        Button {
                            choosingModel = false
                            scene.select(choice)
                        } label: {
                            HStack(spacing: 9) {
                                Image(
                                    systemName: choice == model
                                        ? "checkmark" : (choice.laptop ? "laptopcomputer" : "keyboard")
                                )
                                .frame(width: 20).foregroundColor(choice == model ? .wire : .sub)
                                Text(choice.menuTitle).lineLimit(1)
                                Spacer(minLength: 0)
                                let state = status(choice)
                                if state == "本机" || state == "已连接" { Text(state).font(.caption).foregroundColor(.wire) }
                            }
                            .padding(.horizontal, 10).frame(height: 34)
                            .background(
                                Color.wire.opacity(choice == model ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(PanelButtonStyle())
                    }
                }.padding(8).frame(width: 305)
            }
            HStack(spacing: 9) {
                Text(status(model)).foregroundColor(.wire).fontWeight(.semibold)
                Text("ANSI · " + String(scene.apple?.keys.count ?? 104) + " 键")
                if model == .pro13 {
                    Text("Touch Bar")
                } else if model.touchID {
                    Text("触控 ID")
                } else if model.magicModel != nil {
                    Text("锁定键")
                } else if model == .mechanical && (scene.layer != .assembled || scene.expanded) {
                    Text(description)
                }
            }.font(.system(size: 12, weight: .medium)).foregroundColor(.low)
                .lineLimit(1).minimumScaleFactor(0.8).frame(height: 17)
        }
    }

    private var appleTools: some View {
        HStack(spacing: 3) {
            ToolChoice(text: "键帽字符", symbol: "keyboard", active: scene.labels) { scene.labels.toggle() }
            if model.laptop {
                ToolChoice(text: "掌托", symbol: "rectangle.bottomthird.inset.filled", active: scene.palmRest) {
                    scene.togglePalmRest()
                }.help("显示掌托和触控板，或只查看键区")
            }
        }.padding(4).floatingControls()
    }

    @ViewBuilder private var layerTools: some View {
        HStack(spacing: 6) {
            let layers = KeyboardLayer.allCases
            GlassSegments(
                title: "键盘结构", labels: layers.map(\.title),
                selected: layers.firstIndex(of: scene.layer), step: 63
            ) {
                scene.show(layers[$0])
            }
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
