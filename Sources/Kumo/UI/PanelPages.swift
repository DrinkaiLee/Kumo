import Combine
import SwiftUI

/// A hidden panel can miss many device or preference updates. Coalesce
/// them into a single refresh when it is next shown.
final class PanelUpdates: ObservableObject {
    private var subscriptions = Set<AnyCancellable>()
    private var dirty = false
    private var visible = true {
        didSet {
            if visible && dirty {
                dirty = false
                objectWillChange.send()
            }
        }
    }

    init(_ state: AtlasState, tab: WorkspaceTab) {
        state.navigation.$current.sink { [weak self] selected in
            self?.visible = selected == tab
        }.store(in: &subscriptions)
        state.objectWillChange.merge(with: state.input.objectWillChange).sink { [weak self] in
            guard let self else { return }
            if self.visible { self.objectWillChange.send() } else { self.dirty = true }
        }.store(in: &subscriptions)
    }
    let objectWillChange = ObservableObjectPublisher()
}

/// Keep native switches, text fields and scrollers attached when changing
/// pages. Hiding at the AppKit boundary also excludes inactive pages from
/// hit testing, keyboard navigation and the app's enhanced scroll regions.
struct PanelPages: NSViewRepresentable {
    let state: AtlasState
    let tab: WorkspaceTab

    func makeNSView(context: Context) -> Deck { Deck(frame: .zero) }
    func updateNSView(_ deck: Deck, context: Context) { deck.show(tab, state: state) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Deck, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    final class Deck: NSView {
        private var pages = [WorkspaceTab: NSView]()
        private var current: WorkspaceTab?
        private func mount(_ tab: WorkspaceTab, state: AtlasState) {
            guard pages[tab] == nil else { return }
            let updates = PanelUpdates(state, tab: tab)
            let page = PanelPage(s: state, input: state.input, tab: tab, updates: updates)
            let host = NSHostingView(rootView: page.foregroundColor(.ink))
            host.sizingOptions = []
            host.frame = bounds
            host.autoresizingMask = [.width, .height]
            addSubview(host)
            pages[tab] = host
            if current != tab {
                host.layoutSubtreeIfNeeded()
                host.isHidden = true
            }
        }
        func show(_ tab: WorkspaceTab, state: AtlasState) {
            guard current != tab else { return }
            if let current, let old = pages[current] {
                if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: old) {
                    window?.makeFirstResponder(nil)
                }
                if current == .scroll { AtlasBindingsRecorder.Coordinator.cancelActive() }
                old.isHidden = true
            }
            current = tab
            mount(tab, state: state)
            pages[tab]?.isHidden = false
            if pages.count == 1 {
                // Defer cold creation until the first visible page is on screen.
                for (index, other) in WorkspaceTab.allCases.filter({ $0 != tab }).enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.20 * Double(index + 1)) {
                        [weak self, weak state] in
                        guard let self, let state, self.window != nil else { return }
                        self.mount(other, state: state)
                    }
                }
            }
        }
    }
}
