import AtlasCore
import SwiftUI

/// Use AppKit's tab behavior where available. The custom track preserves
/// drag support on earlier systems and provides a static snapshot fallback.
struct GlassSegments: View {
    let title: String
    let labels: [String]
    let selected: Int?
    let step: CGFloat
    var revision = 0
    var descriptions: [String]? = nil
    var onPreview: ((Int?) -> Void)? = nil
    var choose: (Int) -> Void

    @Environment(\.staticRendering) private var snapshot
    @ViewBuilder var body: some View {
        #if compiler(>=6.4)
            if #available(macOS 27, *), !snapshot {
                NativeTabs(
                    title: title, labels: labels, descriptions: descriptions,
                    selected: selected, choose: choose
                )
                .frame(width: step * CGFloat(labels.count) + 8, height: 38)
            } else {
                fallback
            }
        #else
            fallback
        #endif
    }

    @StateObject private var tracking = LensTracking()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    private let height: CGFloat = 30
    @ViewBuilder private var fallback: some View {
        let drag = tracking.drag
        let current = drag?.index ?? selected
        let solid = opaque || contrast == .increased
        let pressed = drag != nil
        let lensInk = scheme == .dark ? Color(0xF4FBFF) : Color(0x073B7C)
        let center = drag?.center ?? (CGFloat(current ?? 0) + 0.5) * step
        let spring: Animation? = reduceMotion ? nil : .spring(response: 0.27, dampingFraction: 0.82)
        ZStack(alignment: .leading) {
            if current != nil {
                let extensionWidth = reduceMotion ? 0 : (drag?.stretch ?? 0) * 9
                let width = step + extensionWidth
                SelectionLens(pressed: pressed, light: drag?.light ?? 0.5, solid: solid)
                    .frame(width: width, height: height)
                    .scaleEffect(pressed && !reduceMotion ? 1.055 : 1)
                    .offset(x: center - width / 2)
                    .animation(spring, value: pressed)
                    .animation(pressed ? nil : spring, value: center)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                ForEach(labels.indices, id: \.self) { i in
                    let active = current == i
                    Button {
                        choose(i)
                    } label: {
                        Text(labels[i])
                            .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? (solid ? .selectedInk : lensInk) : .ink)
                            .lineLimit(1).frame(width: step, height: height)
                            .background(
                                !pressed && tracking.hover == i && !active ? Color.inset : .clear, in: Capsule()
                            )
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(descriptions?[i] ?? labels[i])
                        .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            // Separate pointer tracking keeps the original keyboard and VoiceOver
            // buttons, without a second click firing when a drag finishes.
            SegmentPointer(
                track: SegmentTrack(count: labels.count, step: step), tracking: tracking, revision: revision,
                choose: choose
            )
            .frame(width: step * CGFloat(labels.count), height: height)
            .accessibilityHidden(true)
        }
        .padding(4)
        .background {
            Capsule().fill(solid ? Color.panel : Color.primary.opacity(scheme == .dark ? 0.095 : 0.065))
                .overlay(
                    Capsule().strokeBorder(
                        solid ? Color.primary : .white.opacity(scheme == .dark ? 0.15 : 0.66),
                        lineWidth: 0.8))
        }
        .fixedSize()
        .onChange(of: drag?.index) { index in onPreview?(index) }
        .onChange(of: revision) { _ in tracking.drag = nil }
        .onDisappear { onPreview?(nil) }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
        .help("点按或横向拖动以切换" + title + "，上下拖离可取消")
    }
}

private struct SelectionLens: View {
    let pressed: Bool
    let light: Double
    let solid: Bool
    @Environment(\.staticRendering) private var snapshot
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder private var surface: some View {
        if solid {
            Capsule().fill(Color.wire)
        } else {
            #if compiler(>=6.2)
                if #available(macOS 26, *), !snapshot {
                    Color.clear.glassEffect(
                        .clear.tint(Color.wire.opacity(scheme == .dark ? 0.16 : 0.105))
                            .interactive(!reduceMotion), in: Capsule())
                } else {
                    fallback
                }
            #else
                fallback
            #endif
        }
    }

    private var fallback: some View {
        Capsule().fill(.thinMaterial).overlay(Capsule().fill(Color.wire.opacity(0.12)))
    }

    var body: some View {
        surface.overlay {
            if !solid {
                Capsule().fill(Color.white.opacity(scheme == .dark ? 0.045 : 0.34))
                if pressed && !reduceMotion {
                    Capsule().fill(
                        RadialGradient(
                            colors: [.white.opacity(0.19), .clear],
                            center: UnitPoint(x: light, y: -0.08), startRadius: 0, endRadius: 24))
                }
                Capsule().strokeBorder(
                    RadialGradient(
                        colors: [.white.opacity(pressed ? 0.95 : 0.57), .white.opacity(0.08)],
                        center: UnitPoint(x: reduceMotion ? 0.5 : light, y: 0),
                        startRadius: 0, endRadius: 43), lineWidth: pressed ? 1.35 : 0.8)
            }
        }
        .shadow(color: .black.opacity(solid ? 0 : (pressed ? 0.22 : 0.10)), radius: pressed ? 5 : 2, y: pressed ? 3 : 1)
    }
}

private final class LensTracking: ObservableObject {
    @Published var drag: SegmentTrack.Sample?
    @Published var hover: Int?
}

// The device picker occupies a full-size titlebar. Consume the complete mouse
// sequence here so AppKit never starts moving the window on a short click.
private struct SegmentPointer: NSViewRepresentable {
    let track: SegmentTrack
    let tracking: LensTracking
    let revision: Int
    let choose: (Int) -> Void

    func makeNSView(context: Context) -> PointerView { PointerView(self) }
    func updateNSView(_ view: PointerView, context: Context) { view.control = self }

    final class PointerView: NSView {
        var control: SegmentPointer {
            didSet { if control.revision != oldValue.revision { start = nil } }
        }
        private var start: CGFloat?
        private var area: NSTrackingArea?
        init(_ control: SegmentPointer) {
            self.control = control
            super.init(frame: .zero)
            setAccessibilityElement(false)
        }
        required init?(coder: NSCoder) { nil }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            if let window {
                center.addObserver(
                    self, selector: #selector(cancelTracking(_:)),
                    name: NSWindow.didResignKeyNotification, object: window)
            }
        }
        @objc private func cancelTracking(_ notification: Notification) {
            start = nil
            if control.tracking.drag != nil { control.tracking.drag = nil }
            if control.tracking.hover != nil { control.tracking.hover = nil }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
                owner: self, userInfo: nil)
            addTrackingArea(area)
            self.area = area
        }
        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseExited(with event: NSEvent) { control.tracking.hover = nil }
        override func mouseMoved(with event: NSEvent) {
            let x = convert(event.locationInWindow, from: nil).x
            let index = min(control.track.count - 1, max(0, Int(x / control.track.step)))
            if index != control.tracking.hover { control.tracking.hover = index }
        }
        private func sample(_ event: NSEvent) -> SegmentTrack.Sample? {
            guard let start else { return nil }
            let point = convert(event.locationInWindow, from: nil)
            return control.track.sample(start: start, x: point.x, y: point.y, height: bounds.height)
        }
        override func mouseDown(with event: NSEvent) {
            start = convert(event.locationInWindow, from: nil).x
            control.tracking.hover = nil
            control.tracking.drag = sample(event)
        }
        override func mouseDragged(with event: NSEvent) {
            guard start != nil else { return }
            control.tracking.drag = sample(event)
        }
        override func mouseUp(with event: NSEvent) {
            guard start != nil else { return }
            let result = sample(event)
            start = nil
            control.tracking.drag = nil
            if let result { control.choose(result.index) }
        }
    }
}

#if compiler(>=6.4)
    /// No gesture recognizer, overlaid button or spring is layered over the
    /// system control. The native action is the sole source of navigation.
    @available(macOS 27, *)
    struct NativeTabs: NSViewRepresentable {
        let title: String
        let labels: [String]
        let descriptions: [String]?
        let selected: Int?
        let choose: (Int) -> Void

        final class Coordinator: NSObject {
            var owner: NativeTabs
            init(_ owner: NativeTabs) { self.owner = owner }
            @objc func commit(_ control: NSSegmentedControl) {
                let index = control.selectedSegment
                guard owner.labels.indices.contains(index) else { return }
                owner.choose(index)
            }
        }

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeNSView(context: Context) -> NSSegmentedControl {
            let control = NSSegmentedControl(
                labels: labels, trackingMode: .selectOne,
                target: context.coordinator, action: #selector(Coordinator.commit(_:)))
            control.role = .tabs
            control.controlSize = .large
            control.segmentStyle = .automatic
            control.borderShape = .capsule
            control.segmentDistribution = .fillEqually
            control.isContinuous = false
            control.setAccessibilityLabel(title)
            control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            control.selectedSegment = selected ?? -1
            for index in labels.indices { control.setToolTip(descriptions?[index], forSegment: index) }
            return control
        }

        func updateNSView(_ control: NSSegmentedControl, context: Context) {
            let previous = context.coordinator.owner
            context.coordinator.owner = self
            if labels != previous.labels || descriptions != previous.descriptions {
                control.segmentCount = labels.count
                for index in labels.indices {
                    control.setLabel(labels[index], forSegment: index)
                    control.setToolTip(descriptions?[index], forSegment: index)
                }
            }
            // DPI and hover notifications must not reset an in-flight gesture.
            if previous.selected != selected || previous.labels != labels {
                control.selectedSegment = selected ?? -1
            }
        }
    }
#endif
