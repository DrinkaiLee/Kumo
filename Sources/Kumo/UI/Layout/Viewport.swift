import AppKit
import AtlasCore
import SwiftUI

struct CanvasBridge: NSViewRepresentable {
    @ObservedObject var state: AtlasState
    func makeNSView(context: Context) -> ModelViewport {
        let v = ModelViewport()
        v.state = state
        return v
    }
    func updateNSView(_ view: ModelViewport, context: Context) {
        view.state = state
        view.needsDisplay = true
    }
}
final class ModelViewport: NSView {
    weak var state: AtlasState?
    override var isFlipped: Bool { true }
    private var cache: Frame?
    private var tags: [Tag] = []
    private var oldOrbit: Orbit?
    private var lastModel = -1
    private var priorFlags: [Bool] = []
    private var lastPoint = CGPoint.zero
    private var downPoint = CGPoint.zero
    private var dragging = false
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
        super.updateTrackingAreas()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let s = state, bounds.width > 1, bounds.height > 1 else { return }
        let flags = [s.grid, s.labels, s.hidden]
        if lastModel != s.modelRevision || cache?.projection.size != bounds.size || oldOrbit != s.orbit
            || flags != priorFlags
        {
            cache = Frame(
                s.shell, size: bounds.size, view: s.orbit, labels: s.labels, mesh: s.grid, showHidden: s.hidden)
            lastModel = s.modelRevision
            priorFlags = flags
            oldOrbit = s.orbit
        }
        guard let frame = cache else { return }
        let draw = WireDrawing(
            frame: frame, keys: s.focus, labels: s.labels,
            isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua,
            increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        draw.drawShell()
        tags = draw.tags()
        draw.annotate(tags)
        draw.compass()
    }
    private func hit(_ point: CGPoint) -> String? {
        for tag in tags {
            if tag.rect.insetBy(dx: -3, dy: -4).contains(point)
                || hypot(tag.point.x - point.x, tag.point.y - point.y) < 7
            {
                return tag.key
            }
        }
        return cache?.key(at: point)
    }
    private func local(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) {
        guard let s = state, !s.testing else { return }
        let key = hit(local(e))
        if s.hover != key { s.hover = key }
        (key == nil ? NSCursor.openHand : .pointingHand).set()
    }
    override func mouseExited(with e: NSEvent) {
        state?.hover = nil
        NSCursor.arrow.set()
    }
    override func mouseDown(with e: NSEvent) {
        if state?.testClick(e) == true { return }
        lastPoint = local(e)
        downPoint = lastPoint
        dragging = false
        guard state?.testing == false else { return }
        if e.clickCount > 1 {
            state?.setView(.iso)
            dragging = true
        }
    }
    override func mouseDragged(with e: NSEvent) {
        guard let s = state, !s.testing else { return }
        let p = local(e)
        if !dragging && hypot(p.x - downPoint.x, p.y - downPoint.y) < 3 { return }
        dragging = true
        s.hover = nil
        NSCursor.closedHand.set()
        let dx = p.x - lastPoint.x
        let dy = p.y - lastPoint.y
        s.orbit.drag(dx: dx, dy: dy, panning: e.modifierFlags.contains(.shift), in: bounds.size)
        lastPoint = p
    }
    override func mouseUp(with e: NSEvent) {
        if state?.testClick(e) == true { return }
        guard let s = state, !s.testing else { return }
        if !dragging { s.select(hit(local(e))) }
        dragging = false
        mouseMoved(with: e)
    }
    override func rightMouseDown(with e: NSEvent) {
        if state?.testClick(e) != true { super.rightMouseDown(with: e) }
    }
    override func rightMouseUp(with e: NSEvent) {
        if state?.testClick(e) != true { super.rightMouseUp(with: e) }
    }
    override func otherMouseDown(with e: NSEvent) {
        if state?.testClick(e) != true { super.otherMouseDown(with: e) }
    }
    override func otherMouseUp(with e: NSEvent) {
        if state?.testClick(e) != true { super.otherMouseUp(with: e) }
    }
    override func magnify(with e: NSEvent) { if state?.testing == false { state?.zoom(1 + e.magnification) } }
    override func scrollWheel(with e: NSEvent) {
        guard let state, !state.testing, e.scrollingDeltaY != 0 else { return }
        // A sheet can disappear before the last interpolated list frame arrives.
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == MosEventMarker.syntheticSmooth { return }
        let factor = ViewportZoom.factor(
            deltaY: e.scrollingDeltaY, invertedFromDevice: e.isDirectionInvertedFromDevice,
            precise: e.hasPreciseScrollingDeltas)
        state.zoom(factor)
    }
}
