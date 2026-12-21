import QuartzCore
import SwiftUI

/// The outgoing page remains visible for part of a second, but stops
/// receiving clicks, key focus and enhanced scrolling at once.
final class WorkspacePane: NSView {
    var active = false
    private var generation = 0
    override func hitTest(_ point: NSPoint) -> NSView? {
        active ? super.hitTest(point) : nil
    }

    func reveal(_ show: Bool, direction: CGFloat, animate: Bool) {
        generation &+= 1
        let token = generation
        active = show
        let distance = 16 * direction
        let startAlpha = isHidden ? 0 : (layer?.presentation()?.opacity ?? 1)
        let startX = isHidden ? distance : (layer?.presentation()?.transform.m41 ?? 0)
        layer?.removeAnimation(forKey: "page")
        guard animate, let layer else { isHidden = !show; return }
        isHidden = false
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = startAlpha
        fade.toValue = show ? 1 : 0
        let shift = CABasicAnimation(keyPath: "transform.translation.x")
        shift.fromValue = startX
        shift.toValue = show ? 0 : -distance
        let group = CAAnimationGroup()
        group.duration = show ? 0.22 : 0.15
        group.animations = [fade, shift]
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.72, 0.18, 1)
        if !show {
            group.fillMode = .forwards
            group.isRemovedOnCompletion = false
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.generation == token, !self.active else { return }
            self.isHidden = true
            self.layer?.removeAnimation(forKey: "page")
        }
        layer.add(group, forKey: "page")
        CATransaction.commit()
    }
}

/// Keep both native view trees, their backing layers and their hit maps alive.
/// A hidden NSView also drops out of AppKit hit testing and wheel routing.
struct WorkspaceDeck: NSViewRepresentable {
    let state: AtlasState
    let selection: DeviceWorkspace

    func makeNSView(context: Context) -> Deck {
        let deck = Deck(frame: .zero)
        deck.show(selection, state: state)
        WireRenderer.warm()
        state.keyboardView.prepare()
        // Let the first mouse frame and the opening animation start first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak deck, weak state] in
            guard let deck, deck.window != nil, let state else { return }
            deck.mount(.keyboard, state: state)
        }
        return deck
    }

    func updateNSView(_ deck: Deck, context: Context) {
        deck.show(selection, state: state, motion: !context.environment.accessibilityReduceMotion)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Deck, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    final class Deck: NSView {
        private var pages = [DeviceWorkspace: WorkspacePane]()
        private var current: DeviceWorkspace?

        fileprivate func mount(_ page: DeviceWorkspace, state: AtlasState) {
            guard pages[page] == nil else { return }
            func host<Content: View>(_ content: Content) -> WorkspacePane {
                let pane = WorkspacePane(frame: bounds)
                pane.wantsLayer = true
                pane.autoresizingMask = [.width, .height]
                pane.isHidden = true
                let view = NSHostingView(rootView: content.foregroundColor(.ink).ignoresSafeArea())
                view.sizingOptions = []
                view.frame = pane.bounds
                view.autoresizingMask = [.width, .height]
                pane.addSubview(view)
                addSubview(pane)
                return pane
            }
            switch page {
            case .mouse: pages[page] = host(MouseWorkspace(s: state))
            case .keyboard: pages[page] = host(KeyboardWorkspace(scene: state.keyboardView, input: state.input))
            }
        }

        func show(_ page: DeviceWorkspace, state: AtlasState, motion: Bool = false) {
            guard page != current else { return }
            let animate = motion && current != nil && window?.isVisible == true
            let direction: CGFloat = page == .mouse ? 1 : -1
            if let current, let old = pages[current] {
                if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: old) {
                    window?.makeFirstResponder(nil)
                }
                old.reveal(false, direction: direction, animate: animate)
            }
            current = page
            mount(page, state: state)
            pages[page]?.reveal(true, direction: direction, animate: animate)
        }
    }
}
