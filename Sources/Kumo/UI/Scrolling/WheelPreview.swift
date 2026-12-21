import SwiftUI

/// A local ruler approximates the step length and easing time with no
/// permission, posted events or observations of the actual mouse.
struct PreviewValues: Equatable {
    let pixels: Double
    let smooth: Bool
    let seconds: Double
    init(_ target: OPTIONS_SCROLL_DEFAULT) {
        smooth = target.smooth && target.smoothVertical
        let flip = target.reverse && target.reverseVertical
        pixels = (flip ? -1 : 1) * (smooth ? max(10, target.step) * target.speed : 10)
        seconds = 0.045 + target.duration * 0.060
    }
}

private final class PreviewMotion: ObservableObject {
    @Published var position = 0.0
    private var motion = WheelMotion()
    private var clock: Timer?
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    func step(_ settings: PreviewValues, _ direction: Double) {
        guard settings.smooth else {
            stop()
            position += settings.pixels * direction
            return
        }
        motion.add(x: 0, y: settings.pixels * direction, at: now, duration: settings.seconds)
        guard clock == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            guard let self else { return }
            let y = self.motion.advance(to: self.now).y
            if y != 0 { self.position += Double(y) }
            if !self.motion.isActive {
                self.clock?.invalidate()
                self.clock = nil
            }
        }
        clock = t
        RunLoop.main.add(t, forMode: .common)
    }
    func stop() {
        clock?.invalidate()
        clock = nil
        motion.reset()
    }
    deinit { stop() }
}

struct WheelPreview: View {
    let settings: PreviewValues
    @StateObject private var drive = PreviewMotion()
    var body: some View {
        HStack(spacing: 10) {
            let position = drive.position
            Canvas { ctx, size in
                let shift = position.truncatingRemainder(dividingBy: 60)
                for n in -16...16 {
                    let major = n % 5 == 0
                    let y = size.height / 2 + shift + Double(n) * 6
                    let width = major ? 34.0 : (n % 2 == 0 ? 21 : 14)
                    ctx.fill(
                        Path(roundedRect: CGRect(x: 3, y: y - 0.8, width: width, height: 1.6), cornerRadius: 0.8),
                        with: .color(major ? .wire : Color.low.opacity(0.68)))
                }
            }.frame(width: 40, height: 50).clipped()
            VStack(alignment: .leading, spacing: 4) {
                Text("试滚一格").font(.system(size: 13, weight: .medium))
                Text(String(format: "≈ %.0f px", abs(settings.pixels)))
                    .font(.system(size: 11.5, design: .monospaced)).foregroundColor(.sub)
            }
            Spacer()
            ForEach([1, -1], id: \.self) { direction in
                let label = direction == 1 ? "向上试滚一格" : "向下试滚一格"
                Button {
                    drive.step(settings, Double(direction))
                } label: {
                    Image(systemName: direction == 1 ? "arrow.up" : "arrow.down")
                        .font(.system(size: 14, weight: .medium)).frame(width: 32, height: 30)
                        .background(Color.inset, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }.buttonStyle(PanelButtonStyle()).help(label).accessibilityLabel(label)
            }
        }.padding(.horizontal, 12).frame(height: 58)
            .background(Color.inset, in: RoundedRectangle(cornerRadius: 12))
            .onDisappear { drive.stop() }.onChange(of: settings) { _ in drive.stop() }
    }
}
