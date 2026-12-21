import AtlasCore
import AtlasHardware
import SwiftUI

struct TinyButton: View {
    var icon: String
    var help: String
    var chosen = false
    var action: () -> Void
    @PanelState private var inside = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 30).contentShape(Circle())
                .foregroundColor(chosen ? .wire : .ink)
                .background(inside || chosen ? Color.inset : .clear, in: Circle())
        }.buttonStyle(PanelButtonStyle()).onHover { inside = $0 }.help(help).accessibilityLabel(help)
    }
}

/// A single glass surface shared by a group of related controls.
struct ToolChoice: View {
    let text: String
    var symbol: String? = nil
    var active: Bool
    var action: () -> Void
    @PanelState private var inside = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(text)
            }.font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .lineLimit(1).frame(minWidth: symbol == nil ? 35 : 50).padding(.horizontal, 8).frame(height: 29)
                .foregroundColor(active ? .wire : .ink)
                .background(active ? Color.wire.opacity(0.13) : (inside ? Color.inset : .clear), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(PanelButtonStyle()).onHover { inside = $0 }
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
                }.buttonStyle(PanelButtonStyle()).help("恢复原始缩放")
                TinyButton(icon: "plus", help: "放大") { zoom(1.15) }
                Divider().frame(height: 15).padding(.horizontal, 5)
                TinyButton(icon: "viewfinder", help: "复位视角（双击画布）") { choose(.iso) }
            }.padding(4).floatingControls().fixedSize()
        }.fixedSize()
    }
}

struct ModelHeading<Details: View>: View {
    let title: String
    @ViewBuilder let details: () -> Details
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 23, weight: .semibold))
                .tracking(-0.4).lineLimit(1).minimumScaleFactor(0.7).help(title)
            HStack(spacing: 10) { details() }
                .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundColor(.low)
                .lineLimit(1).minimumScaleFactor(0.8).frame(height: 17)
        }
    }
}

/// Keep model-specific instructions visible. Common gestures are one click away.
struct ModelFooter<Controls: View>: View {
    let hint: String
    @ViewBuilder let controls: () -> Controls
    @PanelState private var showingHelp = false

    var body: some View {
        VStack(spacing: 10) {
            controls()
            Button {
                showingHelp.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "questionmark.circle")
                    Text(hint).lineLimit(1).minimumScaleFactor(0.85)
                }.font(.system(size: 12)).foregroundColor(.low)
            }
            .buttonStyle(PanelButtonStyle()).help("查看视角与操作快捷键")
            .popover(isPresented: $showingHelp, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("模型操作").font(.headline)
                    Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 9) {
                        ForEach(Self.gestures, id: \.0) { label, keys in
                            GridRow {
                                Text(label).foregroundColor(.low)
                                Text(keys).fontWeight(.medium)
                            }
                        }
                    }
                }.padding(18)
            }
        }.padding(.top, 8).padding(.bottom, 18)
    }

    private static var gestures: [(String, String)] {
        [
            ("旋转", "拖动"), ("平移", "⇧ 拖动"), ("缩放", "滚轮或双指捏合"),
            ("切换视角", "⌘ 1 至 5"), ("复位视角", "双击或 ⌘ 0"), ("切换标注", "⌘ L"), ("收起或显示边栏", "⌃ ⌘ S"),
        ]
    }
}
