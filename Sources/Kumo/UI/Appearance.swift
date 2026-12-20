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
                    content.glassEffect(.regular, in: Capsule())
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
                .overlay(Capsule().fill(Color(dark ? 0x314462 : 0xF5F9FF).opacity(dark ? 0.77 : 0.4)))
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
    @Environment(\.colorScheme) private var scheme
    var body: some View { Color.white.opacity(scheme == .dark ? 0.065 : 0.68) }
}

struct PreferenceSection<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).preferenceGroup()
    }
}

struct WorkspaceBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geo in
            let dark = scheme == .dark
            let radius = max(geo.size.width, geo.size.height)
            ZStack {
                Color(dark ? 0x101A2B : 0xF2F7FD)
                if contrast != .increased {
                    RadialGradient(
                        colors: [Color(dark ? 0x123950 : 0xC7E8FA), .clear],
                        center: UnitPoint(x: 0.0, y: 0.92), startRadius: 0, endRadius: radius * 0.58)
                    RadialGradient(
                        colors: [Color(dark ? 0x25395D : 0xC0D9FF), .clear],
                        center: UnitPoint(x: 0.74, y: -0.12), startRadius: 0, endRadius: radius * 0.64)
                    RadialGradient(
                        colors: [Color(dark ? 0x17202E : 0xFFFFFF), .clear],
                        center: UnitPoint(x: 0.35, y: 0.53), startRadius: 0, endRadius: radius * 0.4)
                    Canvas { ctx, size in
                        var path = Path()
                        for x in stride(from: 14, to: size.width, by: 24) {
                            for y in stride(from: 14, to: size.height, by: 24) {
                                path.addEllipse(in: CGRect(x: x, y: y, width: 1.35, height: 1.35))
                            }
                        }
                        ctx.fill(path, with: .color(Color(dark ? 0xD8EEFF : 0x315C80).opacity(dark ? 0.115 : 0.14)))
                    }.mask(
                        LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct InspectorBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let dark = scheme == .dark
        Group {
            if opaque || contrast == .increased {
                shape.fill(Color.panel)
            } else {
                shape.fill(.regularMaterial)
                    .overlay(shape.fill(Color(dark ? 0x18222F : 0xF4F7FA).opacity(dark ? 0.42 : 0.52)))
            }
        }.overlay(
            shape.strokeBorder(
                contrast == .increased ? Color.primary : .white.opacity(dark ? 0.15 : 0.9),
                lineWidth: contrast == .increased ? 1 : 0.8)
        )
        .shadow(color: Color.black.opacity(dark ? 0.14 : 0.07), radius: 15, y: 5)
        .allowsHitTesting(false)
    }
}
