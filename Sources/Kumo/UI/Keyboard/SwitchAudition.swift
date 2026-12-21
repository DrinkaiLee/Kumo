import SwiftUI

struct SoundButton: View {
    @Binding var enabled: Bool

    var body: some View {
        TinyButton(
            icon: enabled ? "speaker.wave.2" : "speaker.slash",
            help: enabled ? "关闭试轴声音" : "开启试轴声音"
        ) { enabled.toggle() }
        .accessibilityValue(enabled ? "已开启" : "已关闭")
    }
}

struct SwitchPicker: View {
    @ObservedObject var scene: KeyboardScene
    var body: some View {
        let choices = SwitchKind.allCases
        GlassSegments(
            title: "轴体类型", labels: choices.map(\.title),
            selected: choices.firstIndex(of: scene.kind), step: 72
        ) {
            if scene.kind != choices[$0] { scene.kind = choices[$0] }
        }
    }
}

struct SwitchAudition: View {
    static let soundKey = "Kumo.keyboard.pressSound"
    @AppStorage(Self.soundKey) private var enabled = true
    @ObservedObject var scene: KeyboardScene
    @PanelState private var release: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text("机械轴").font(.system(size: 14, weight: .semibold))
                Spacer()
                SoundButton(enabled: $enabled)
            }
            HStack(spacing: 0) {
                SwitchPicker(scene: scene)
                Spacer(minLength: 6)
                Button {
                    let kind = scene.kind
                    release?.cancel()
                    KeyboardSound.shared.play(kind, key: "A", release: false)
                    release = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 145_000_000)
                        guard !Task.isCancelled, enabled else { return }
                        KeyboardSound.shared.play(kind, key: "A", release: true)
                    }
                } label: {
                    Label("试听", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .medium)).foregroundColor(.wire)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(Color.wire.opacity(0.10), in: Capsule())
                }
                .buttonStyle(PanelButtonStyle()).disabled(!enabled)
                .help(enabled ? "试听字母 A 的按下与回弹" : "请先开启试轴声音")
                .onDisappear { release?.cancel() }
            }
            HStack(spacing: 7) {
                Circle().fill(scene.kind == .linear ? Color.orange : Color.wire).frame(width: 6, height: 6)
                Text(scene.kind == .linear ? "Cherry MX 红轴" : "Cherry MX 茶轴")
                Text("·")
                Text(scene.kind == .linear ? "直上直下" : "有段落感")
            }.font(.system(size: 12)).foregroundColor(.low)
        }
    }
}
