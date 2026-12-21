import SwiftUI

// Use the property wrapper on SDKs where the command-line toolchain ships
// SwiftUI.State but lacks the corresponding State macro plug-in.
typealias PanelState<Value> = SwiftUI.State<Value>

/// Let the content acknowledge the press without outlining the hit area.
struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.64 : 1)
    }
}

extension View {
    func panelMenu() -> some View {
        menuStyle(.button).menuIndicator(.hidden).buttonStyle(PanelButtonStyle())
    }
}

/// Keep the visible caption outside the native switch's hit area. The hidden
/// label still gives the switch a name for VoiceOver and keyboard navigation.
struct PanelSwitch: View {
    let title: String
    let isOn: Binding<Bool>

    var body: some View {
        Toggle(title, isOn: isOn)
            .labelsHidden().toggleStyle(.switch).controlSize(.small).fixedSize()
    }
}
