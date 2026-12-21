import SwiftUI

/// Mark the viewport of each list, not its moving document. A flat SwiftUI
/// hierarchy need not expose an NSScrollView in the AppKit hit-test chain.
extension View {
    func enhancedWheelRegion() -> some View {
        background(ScrollRegion().allowsHitTesting(false))
    }
}

struct ScrollRegion: NSViewRepresentable {
    final class Marker: NSView {
        weak var pane: WorkspacePane?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var parent = superview
            while let view = parent, !(view is WorkspacePane) { parent = view.superview }
            pane = parent as? WorkspacePane
            if window == nil { ScrollRegion.markers.remove(self) }
            else { ScrollRegion.markers.add(self) }
        }
    }

    private static let markers = NSHashTable<Marker>.weakObjects()
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Marker, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    /// Called on the main thread, and only for a wheel targeting this process.
    /// Use the event point rather than the cursor, which may already have moved.
    static func contains(_ event: CGEvent) -> Bool {
        guard let top = NSScreen.screens.first?.frame.maxY else { return false }
        let point = NSPoint(x: event.location.x, y: top - event.location.y)
        // Quartz can supply a destination even while another app is active.
        // Some wheels omit the window number. The host PID was already checked.
        let number = event.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent)
        return markers.allObjects.contains { marker in
            guard marker.pane?.active != false, let window = marker.window, window.isVisible, !window.isMiniaturized,
                  window.attachedSheet == nil, !marker.isHiddenOrHasHiddenAncestor,
                  number <= 0 || number == Int64(window.windowNumber) else { return false }
            let local = window.convertPoint(fromScreen: point)
            return marker.visibleRect.contains(marker.convert(local, from: nil))
        }
    }
}
