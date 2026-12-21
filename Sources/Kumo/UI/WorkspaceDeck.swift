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
        // Hidden hosts would otherwise apply the new palette in the same
        // transaction as the visible page. Always catch up on early reveal.
        appearance = show ? nil : effectiveAppearance
        let distance = 16 * direction
        let startAlpha = isHidden ? 0 : (layer?.presentation()?.opacity ?? 1)
        let startX = isHidden ? distance : (layer?.presentation()?.transform.m41 ?? 0)
        layer?.removeAnimation(forKey: "page")
        guard animate, let layer else {
            isHidden = !show
            return
        }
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

/// Both device workspaces and mouse tabs use this host. Only the selected
/// view can handle events. Lazy pages reuse their view, focus and scroll state.
struct WorkspaceDeck<Page: Hashable, Content: View>: NSViewRepresentable {
    let selection: Page
    let preload: [Page]
    let direction: CGFloat
    @ViewBuilder let content: (Page) -> Content

    func makeNSView(context: Context) -> Deck {
        let deck = Deck(frame: .zero)
        deck.show(selection, direction: direction, motion: false, content: content)
        for (index, page) in preload.filter({ $0 != selection }).enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 + 0.15 * Double(index)) { [weak deck, content] in
                guard let deck, deck.window != nil else { return }
                deck.mount(page, content: content)
            }
        }
        return deck
    }

    func updateNSView(_ deck: Deck, context: Context) {
        deck.show(
            selection, direction: direction, motion: !context.environment.accessibilityReduceMotion, content: content)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Deck, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    final class Deck: NSView {
        private var pages = [Page: WorkspacePane]()
        private var current: Page?
        private var appearanceRevision = 0

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            appearanceRevision &+= 1
            let revision = appearanceRevision
            // Allow the visible controls to settle first. Stage the cached
            // panes separately, discarding work for superseded selections.
            let inactive = subviews.compactMap { $0 as? WorkspacePane }.filter { !$0.active }
            for (index, pane) in inactive.enumerated() {
                let delay = 0.14 + Double(index) * 0.07
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak pane] in
                    guard let self, self.appearanceRevision == revision,
                        let pane, !pane.active, pane.window != nil else { return }
                    pane.appearance = self.effectiveAppearance
                }
            }
        }

        fileprivate func mount(_ page: Page, content: (Page) -> Content) {
            guard pages[page] == nil else { return }
            let pane = WorkspacePane(frame: bounds)
            pane.wantsLayer = true
            pane.autoresizingMask = [.width, .height]
            pane.isHidden = true
            pane.appearance = effectiveAppearance
            let host = NSHostingView(rootView: content(page).foregroundColor(.ink).ignoresSafeArea())
            host.sizingOptions = []
            host.frame = pane.bounds
            host.autoresizingMask = [.width, .height]
            pane.addSubview(host)
            addSubview(pane)
            pages[page] = pane
        }

        func show(_ page: Page, direction: CGFloat, motion: Bool, content: (Page) -> Content) {
            guard current != page else { return }
            let animate = motion && current != nil && window?.isVisible == true && !isHiddenOrHasHiddenAncestor
            if let current, let old = pages[current] {
                if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: old) {
                    window?.makeFirstResponder(nil)
                }
                old.reveal(false, direction: direction, animate: animate)
            }
            current = page
            mount(page, content: content)
            pages[page]?.reveal(true, direction: direction, animate: animate)
        }
    }
}

extension NSView {
    /// A visible tab may be inside a fading, already inactive workspace.
    var inActiveWorkspace: Bool {
        var ancestor = superview
        while let view = ancestor {
            if let pane = view as? WorkspacePane, !pane.active { return false }
            ancestor = view.superview
        }
        return !isHiddenOrHasHiddenAncestor
    }
}
