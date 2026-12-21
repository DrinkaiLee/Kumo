import SwiftUI

extension Color {
    init(_ hex: Int) { self.init(nsColor: NSColor(rgb: hex)) }
    init(light: Int, dark: Int) {
        self.init(
            nsColor: NSColor(name: nil) { appearance in
                NSColor(rgb: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
            })
    }

    static let ink = Color(nsColor: .labelColor)
    static let sub = Color(nsColor: .secondaryLabelColor)
    static let low = Color(light: 0x52647A, dark: 0xA6B6C9)
    static let rule = Color(nsColor: .separatorColor)
    static let paper = Color(light: 0xF1F4F9, dark: 0x171B22)
    static let panel = Color(nsColor: .windowBackgroundColor)
    static let inset = Color.primary.opacity(0.065)
    static let wire = Color(light: 0x0063C6, dark: 0x69C6FF)
    static let warningInk = Color(light: 0x914600, dark: 0xFFCA80)
    static let selectedInk = Color(light: 0xFFFFFF, dark: 0x071B2F)
}

// Offscreen bitmaps have no window-server backdrop for the glass compositor.
private struct StaticRendering: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var staticRendering: Bool {
        get { self[StaticRendering.self] }
        set { self[StaticRendering.self] = newValue }
    }
}

private struct FloatingControls: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.staticRendering) private var snapshot
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if opaque || contrast == .increased {
            content.background(Color.panel, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1))
        } else {
            #if compiler(>=6.2)
                if #available(macOS 26, *), !snapshot {
                    content.glassEffect(.clear.interactive(!reduceMotion), in: Capsule())
                } else {
                    material(content)
                }
            #else
                material(content)
            #endif
        }
    }
    private func material(_ content: Content) -> some View {
        let dark = scheme == .dark
        return content.background {
            Capsule().fill(.thinMaterial)
                .overlay(Capsule().fill(Color(dark ? 0x314462 : 0xF5F9FF).opacity(dark ? 0.39 : 0.18)))
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(dark ? 0.28 : 0.95), Color.rule.opacity(0.36)],
                            startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(dark ? 0.2 : 0.1), radius: 5, y: 2)
        }
    }
}

extension View {
    func floatingControls() -> some View { modifier(FloatingControls()) }

    func primaryAction() -> some View { modifier(PrimaryActionStyle()) }

    func preferenceGroup(radius: CGFloat = 14) -> some View {
        background {
            GroupFill().clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }
}

private struct PrimaryActionStyle: ViewModifier {
    @Environment(\.staticRendering) private var snapshot
    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26, *), !snapshot {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.borderedProminent)
            }
        #else
            content.buttonStyle(.borderedProminent)
        #endif
    }
}

private struct GroupFill: View {
    @AppStorage(WindowGlass.key) private var transmission = WindowGlass.standard
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        if opaque || contrast == .increased {
            Color(nsColor: .controlBackgroundColor)
        } else {
            Color.white.opacity((scheme == .dark ? 0.075 : 0.67) * WindowGlass(transmission).panelStrength)
        }
    }
}

struct PreferenceSection<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).preferenceGroup()
    }
}

/// One native backdrop for the whole window. Controls sample the resulting
/// surface, while model lines, text and pointer targets stay fully opaque.
private struct WindowBackdrop: NSViewRepresentable {
    let strength: Double

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        if view.alphaValue != strength { view.alphaValue = strength }
    }
}

struct WindowGlass {
    static let key = "Kumo.appearance.transmission"
    static let standard = 0.10
    let canvasOpacity: Double
    let backdropOpacity: Double
    let panelStrength: Double

    init(_ value: Double) {
        let amount = value.isFinite ? min(1, max(0, value)) : Self.standard
        // The canvas covers both the material and the desktop. Compensate
        // for that coverage so equal slider steps reveal equal amounts of
        // each, including the first step up from an opaque window.
        let exposure = 0.04 + 0.50 * amount
        canvasOpacity = 1 - exposure
        backdropOpacity = 1 - 0.17 * amount / exposure
        panelStrength = 1.16 - 0.58 * amount
    }
}

enum AppTheme: String, CaseIterable {
    case light, dark, system

    static let key = "Kumo.appearance.theme"

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    var title: String {
        switch self {
        case .light: return "亮色"
        case .dark: return "暗色"
        case .system: return "跟随系统"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        case .system: return nil
        }
    }
}

struct AppearancePreferences: View {
    @AppStorage(AppTheme.key) private var theme: AppTheme = .system
    @AppStorage(WindowGlass.key) private var transmission = WindowGlass.standard
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        PreferenceSection {
            HStack {
                Text("主题").font(.system(size: 13.5, weight: .medium))
                Spacer()
                let themes = AppTheme.allCases
                GlassSegments(
                    title: "主题", labels: themes.map(\.title),
                    selected: themes.firstIndex(of: theme), step: 76
                ) { theme = themes[$0] }
                .onChange(of: theme) { selection in NSApp.appearance = selection.appearance }
            }
            Divider()
            HStack {
                Text("玻璃透光度").font(.system(size: 13.5, weight: .medium))
                Spacer()
                if opaque || contrast == .increased {
                    Text("跟随辅助功能").font(.caption).foregroundColor(.sub)
                } else {
                    Text(transmission, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundColor(.sub)
                    Button("恢复默认") { transmission = WindowGlass.standard }
                        .buttonStyle(PanelButtonStyle()).foregroundColor(.wire).font(.system(size: 12))
                        .disabled(abs(transmission - WindowGlass.standard) < 0.001)
                }
            }
            if opaque || contrast == .increased {
                Text("系统已开启降低透明度或增强对比度，窗口使用实色背景。")
                    .font(.system(size: 12)).foregroundColor(.sub).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 10) {
                    Text("柔雾")
                    Slider(value: $transmission, in: 0...1, step: 0.05)
                        .controlSize(.small).accessibilityLabel("玻璃透光度")
                    Text("通透")
                }.font(.system(size: 12)).foregroundColor(.sub)
            }
        }
    }
}

extension View {
    /// The inset belongs to the sidebar's existing column. Changing its
    /// material must never resize the camera or shift the model's hit map.
    func floatingSidebar(width: CGFloat) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(InspectorBackground.shape)
            .background(InspectorBackground())
            .padding(.horizontal, 12)
            .frame(width: width)
    }
}

/// Reuse the window's blur. Only the panel outline casts a shadow, so
/// scrolling rows and changing selection don't need another compositing pass.
private struct InspectorBackground: View {
    static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    @AppStorage(WindowGlass.key) private var transmission = WindowGlass.standard
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        if opaque || contrast == .increased {
            Self.shape.fill(Color.panel)
                .overlay(Self.shape.strokeBorder(Color.primary.opacity(0.48), lineWidth: 1))
        } else {
            let dark = scheme == .dark
            let tint = Color(light: 0xE2EAF5, dark: 0x273140)
            Self.shape.fill(tint.opacity(0.52 * WindowGlass(transmission).panelStrength))
                .shadow(color: .black.opacity(dark ? 0.30 : 0.14), radius: 7, y: 3)
                .overlay(
                    Self.shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(dark ? 0.18 : 0.68), Color.rule.opacity(0.30)],
                            startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
        }
    }
}

extension NSColor {
    static func workspaceBase(dark: Bool) -> NSColor {
        NSColor(rgb: dark ? 0x10151D : 0xFAFCFF)
    }
}

/// Anchor the canvas texture to the window so it stays still when the
/// sidebar collapses or the device views animate between workspaces.
struct WorkspaceBackground: View {
    @AppStorage(WindowGlass.key) private var transmission = WindowGlass.standard
    @Environment(\.staticRendering) private var snapshot
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let base = Color(nsColor: .workspaceBase(dark: dark))
        ZStack {
            if opaque || contrast == .increased {
                base
            } else {
                let glass = WindowGlass(transmission)
                if snapshot {
                    Color.paper
                } else {
                    WindowBackdrop(strength: glass.backdropOpacity)
                }
                base.opacity(glass.canvasOpacity)
                LinearGradient(
                    colors: [Color.wire.opacity(0.025), .clear, Color.wire.opacity(0.045)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    var dots = Path()
                    for x in stride(from: size.width / 2 - floor(size.width / 48) * 24, to: size.width, by: 24) {
                        for y in stride(from: CGFloat(12), to: size.height, by: 24) {
                            dots.addEllipse(in: CGRect(x: x, y: y, width: 1.3, height: 1.3))
                        }
                    }
                    context.fill(dots, with: .color(Color.low.opacity(dark ? 0.15 : 0.16)))
                }
                .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
