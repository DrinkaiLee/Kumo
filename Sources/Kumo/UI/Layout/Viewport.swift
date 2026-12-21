import AppKit
import AtlasCore
import SwiftUI

struct CanvasBridge: NSViewRepresentable {
    @ObservedObject var state: AtlasState
    @ObservedObject var camera: MouseCamera
    func makeNSView(context: Context) -> ModelStage {
        let stage = ModelStage(frame: .zero)
        stage.wantsLayer = true
        let surface = stage.surface
        surface.autoresizingMask = [.width, .height]
        surface.wantsLayer = true
        surface.layerContentsRedrawPolicy = .onSetNeedsDisplay
        let v = surface.viewport
        v.wantsLayer = true
        v.layerContentsRedrawPolicy = .onSetNeedsDisplay
        v.autoresizingMask = [.width, .height]
        v.state = state
        v.staticRendering = context.environment.staticRendering
        surface.addSubview(v)
        stage.addSubview(surface)
        return stage
    }
    func updateNSView(_ view: ModelStage, context: Context) {
        view.surface.viewport.update(state, reduceMotion: context.environment.accessibilityReduceMotion)
    }
}

/// Give Core Animation the original bitmap directly. Drawing the entire image
/// into an extended-range window with CGContext.draw converts millions of
/// pixels on each switch. Only the live overlay needs a new backing store.
final class WireSurface: NSView {
    let viewport = ModelViewport()
    var image: CGImage? {
        didSet { if oldValue !== image { needsDisplay = true } }
    }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.contents = image }
}

final class ModelViewport: NSView {
    let motion = CameraMotion()
    private var renderer: WireRenderer?
    private var rendererRevision = -1
    private var accelerated = false
    weak var state: AtlasState?
    var staticRendering = false
    override var isFlipped: Bool { true }
    private var cache: Frame?
    private var tags: [Tag] = []
    private var oldOrbit: Orbit?
    private var lastModel = -1
    private var displayedID: String?
    private var reduceMotion = false
    private var stage: ModelStage? { superview?.superview as? ModelStage }
    private var lastStyle: WireStyle?
    private var lastFocus = Set<String>()
    private var lastDevices: [String] = []
    private let wires = WireCache()

    private func style(_ s: AtlasState) -> WireStyle {
        WireStyle(
            size: bounds.size, scale: window?.backingScaleFactor ?? 1,
            dark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua,
            contrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
            labels: s.labels, grid: s.grid, hidden: s.hidden)
    }

    func update(_ s: AtlasState, reduceMotion: Bool = false) {
        self.reduceMotion = reduceMotion
        if reduceMotion || s.testing || (lastModel == s.modelRevision && oldOrbit != s.displayOrbit) {
            stage?.cancel()
        }
        motion.set(s.displayOrbit, in: self,
                   animated: !staticRendering && !reduceMotion && !s.testing && lastModel == s.modelRevision)
        let changed =
            state !== s || lastModel != s.modelRevision || oldOrbit != s.displayOrbit
            || lastStyle != style(s) || lastFocus != s.focus
        state = s
        if changed {
            needsLayout = true
            needsDisplay = true
        } else if lastDevices != s.devices.map(\.id) {
            prepareOtherDevice(s, style: style(s))
        }
    }

    private func prepareOtherDevice(_ s: AtlasState, style: WireStyle) {
        lastDevices = s.devices.map(\.id)
        let other = s.devices.lazy.compactMap { s.library.match($0)?.id }
            .first { $0 != s.definition?.id && s.library.isBuiltin($0) }
        wires.warm(other, style: style, library: s.library)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed {
            needsLayout = true
            needsDisplay = true
        }
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
        needsDisplay = true
    }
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
        stage?.cancel()
        needsLayout = true
        needsDisplay = true
    }
    override func viewDidHide() {
        super.viewDidHide()
        if let state, state.isBuiltin, oldOrbit == Orbit(), let id = state.definition?.id, let lastStyle {
            wires.prepareAlternate(id, style: lastStyle)
        }
    }
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        needsLayout = true
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        guard let surface = superview as? WireSurface, let s = state,
            bounds.width > 1, bounds.height > 1
        else { return }
        let orbit = motion.presented ?? s.displayOrbit
        let style = style(s)
        let changedModel = lastModel != s.modelRevision && displayedID != s.definition?.id
        let animate = changedModel && lastModel >= 0 && lastStyle?.size == style.size
            && !staticRendering && !reduceMotion && !inLiveResize && !s.testing
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && window?.isVisible == true && inActiveWorkspace
        let oldFrame = animate ? cache : nil
        let oldImage = oldFrame.flatMap { frame in
            surface.image ?? lastStyle.flatMap { WirePlate(style: $0, frame: frame)?.image }
        }
        displayedID = s.definition?.id
        if motion.running {
            if rendererRevision != s.modelRevision {
                renderer?.hide()
                renderer = WireRenderer(shell: s.shell, keyboard: false)
                rendererRevision = s.modelRevision
            }
            if let renderer {
                let p = Projection(s.shell, bounds.size, orbit, labels: style.labels)
                let look = WireRenderer.Style(dark: style.dark, grid: style.grid, hidden: style.hidden)
                if renderer.present(p, style: look, in: self, rect: bounds) {
                    accelerated = true
                    surface.image = nil
                    tags = []
                    return
                }
            }
        }
        if accelerated { renderer?.hide(); accelerated = false }
        let id = s.isBuiltin && orbit == Orbit() && !inLiveResize && !staticRendering ? s.definition?.id : nil
        var plate = id.flatMap { wires.plate($0, style: style) }
        if lastModel != s.modelRevision || oldOrbit != orbit
            || lastStyle?.sharesGeometry(with: style) != true || cache == nil
        {
            cache = plate?.frame ?? style.project(s.shell, view: orbit)
            lastModel = s.modelRevision
            oldOrbit = orbit
        }
        lastStyle = style
        if !inLiveResize && !staticRendering { prepareOtherDevice(s, style: style) }
        if let id, plate == nil, let frame = cache, let fresh = WirePlate(style: style, frame: frame) {
            wires.insert(fresh, id: id)
            plate = fresh
        }
        surface.image = plate?.image
        if let oldFrame, let oldImage, let cache {
            stage?.swap(from: oldFrame, image: oldImage, to: cache, dark: style.dark)
        } else if changedModel {
            stage?.cancel()
        }
        s.onOpeningFrame?(self)
    }

    // Share the exact projection and the already rendered lines with the opening.
    func openingDrawing() -> (Frame, CGImage)? {
        guard let cache, let style = lastStyle, let state,
            lastModel == state.modelRevision, style.size == bounds.size,
            let image = (superview as? WireSurface)?.image ?? WirePlate(style: style, frame: cache)?.image
        else { return nil }
        return (cache, image)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !accelerated, let s = state, let frame = cache, let style = lastStyle,
            let context = NSGraphicsContext.current?.cgContext
        else { return }
        lastFocus = s.focus
        let draw = style.drawing(frame, focus: lastFocus)
        if (superview as? WireSurface)?.image == nil { draw.drawShell(in: context) }
        draw.highlight(in: context)
        tags = draw.tags()
        draw.annotate(tags)
        draw.compass()
    }
    private func hit(_ point: CGPoint) -> String? {
        guard !motion.running, stage?.switching != true else { return nil }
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
        if state?.hover != nil { state?.hover = nil }
        NSCursor.arrow.set()
    }
    override func mouseDown(with e: NSEvent) {
        stage?.cancel()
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
        if s.hover != nil { s.hover = nil }
        NSCursor.closedHand.set()
        let dx = p.x - lastPoint.x
        let dy = p.y - lastPoint.y
        var camera = motion.takeOver() ?? s.orbit
        camera.drag(dx: dx, dy: dy, panning: e.modifierFlags.contains(.shift), in: bounds.size)
        s.orbit = camera
        lastPoint = p
    }
    override func mouseUp(with e: NSEvent) {
        if state?.testClick(e) == true { return }
        guard let s = state, !s.testing else { return }
        if !dragging { s.locateFromCanvas(hit(local(e))) }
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
