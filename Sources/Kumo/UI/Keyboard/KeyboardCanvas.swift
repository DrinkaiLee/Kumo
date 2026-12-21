import AtlasCore
import SwiftUI

extension KeyboardArtwork {
    func transform(in size: CGSize, camera: Orbit) -> CGAffineTransform {
        Self.transform(from: self.size, in: size, camera: camera)
    }

    static func transform(from source: CGSize, in size: CGSize, camera: Orbit) -> CGAffineTransform {
        let factor = min(size.width / source.width, size.height / source.height) * camera.zoom
        return CGAffineTransform(
            a: factor, b: 0, c: 0, d: factor,
            tx: (size.width - source.width * factor) / 2 + camera.pan.x,
            ty: (size.height - source.height * factor) / 2 + camera.pan.y)
    }
}

struct KeyboardCanvas: NSViewRepresentable {
    @ObservedObject var scene: KeyboardScene
    @ObservedObject var bindings: KeyboardBindings
    let soundEnabled: Bool

    func makeNSView(context: Context) -> KeyboardViewport {
        let view = KeyboardViewport()
        view.wantsLayer = true
        view.layerContentsRedrawPolicy = .onSetNeedsDisplay
        view.staticRendering = context.environment.staticRendering
        return view
    }
    func updateNSView(_ view: KeyboardViewport, context: Context) {
        view.bindings = bindings
        view.press.soundEnabled = soundEnabled && scene.apple == nil
        view.update(
            scene, dark: context.environment.colorScheme == .dark,
            reduceMotion: context.environment.accessibilityReduceMotion, customized: Set(bindings.actions.keys))
    }
}

final class KeyboardViewport: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    var staticRendering = false
    let motion = CameraMotion()
    let press = KeyboardPress()
    private var surface: KeyboardSurface?
    private var heldKey: String?
    private var audition = false
    private var renderer: WireRenderer?
    private weak var fadingBoard: CALayer?
    private var blendBoard = false
    private var renderedVariant: KeyboardVariant?
    private var renderedPalmRest: Bool?
    private var renderedLayer: KeyboardLayer?
    private var renderedKind: SwitchKind?
    private var noteProjection: Projection?
    private var drawing: KeyboardArtwork?
    private weak var scene: KeyboardScene?
    weak var bindings: KeyboardBindings?
    private var pendingClick: DispatchWorkItem?
    private var last = CGPoint.zero
    private var dragging = false
    private var previous: Style?

    private struct Style: Equatable {
        let variant: KeyboardVariant
        let palmRest: Bool
        let camera: Orbit
        let layer: KeyboardLayer
        let kind: SwitchKind
        let expanded: Bool
        let dark, labels, notes: Bool
        let lights: Set<String>
        let customized: Set<String>
    }

    func update(_ scene: KeyboardScene, dark: Bool, reduceMotion: Bool = false, customized: Set<String> = []) {
        let changedModel = previous != nil && (previous?.variant != scene.variant || previous?.palmRest != scene.palmRest)
        let changedLayer = changedModel || (previous != nil && previous?.layer != scene.layer)
        let animate = !staticRendering && !reduceMotion && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        press.reduceMotion = !animate
        motion.set(scene.camera, in: self, animated: animate && !changedLayer, expanded: scene.expanded)
        let style = Style(
            variant: scene.variant, palmRest: scene.palmRest, camera: scene.camera, layer: scene.layer, kind: scene.kind, expanded: scene.expanded, dark: dark,
            labels: scene.labels,
            notes: scene.notes, lights: scene.lights, customized: customized)
        guard self.scene !== scene || previous != style else { return }
        if changedLayer || previous?.camera != style.camera || previous?.expanded != style.expanded
            || previous?.kind != style.kind
        {
            cancelInput()
            surface = nil
        }
        if changedLayer || (previous != nil && previous?.kind != style.kind) {
            layer?.removeAnimation(forKey: "assembly")
            fadingBoard?.removeFromSuperlayer()
            blendBoard = false
            if animate, !isHiddenOrHasHiddenAncestor, window?.isVisible == true {
                blendBoard = changedModel || (changedLayer && renderedLayer?.isBoardPart == true && style.layer.isBoardPart)
                if !blendBoard {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = 0.25
                    fade.toValue = 1
                    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    fade.duration = 0.18
                    layer?.add(fade, forKey: "assembly")
                }
            }
            window?.invalidateCursorRects(for: self)
        }
        if fadingBoard != nil && (previous?.camera != style.camera || !animate) {
            fadingBoard?.removeFromSuperlayer()
            renderer?.finishBlend()
        }
        self.scene = scene
        previous = style
        needsLayout = true
        needsDisplay = true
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

    override func layout() {
        super.layout()
        guard let scene, let style = previous, bounds.width > 1, bounds.height > 1 else { return }
        let camera = motion.presented ?? scene.camera
        let keycaps = style.layer == .assembled
        var held = press.depression
        if scene.apple != nil { held?.travel = 0.92 }
        let rest = held == nil ? nil : surface
        let stack = keycaps && scene.apple == nil ? KeyboardStack.shared(style.kind) : nil
        let shell = rest?.shell ?? scene.apple?.shell ?? stack?.positioned(motion.separation) ?? style.layer.model(for: style.kind)
        let size = style.variant.size(for: camera, palmRest: style.palmRest)
        let base =
            rest?.projection
            ?? Projection(
                shell, size, camera.centered, labels: false,
                eyeDistance: camera.keyboardEye)
        if !staticRendering, !motion.running, keycaps || style.layer == .switches {
            surface = KeyboardSurface(
                shell: shell, projection: base,
                caps: stack?.ranges[KeyboardStack.Part.caps.rawValue],
                switches: style.expanded ? stack?.switchVertices : nil)
        } else {
            surface = nil
        }
        let projection = held.map { base.moving($0.id, in: shell, by: $0.offset) } ?? base
        var outgoing: WireRenderer?
        defer { outgoing?.hide() }
        if renderedLayer != style.layer || renderedKind != style.kind || renderedVariant != style.variant
            || renderedPalmRest != style.palmRest {
            renderedVariant = style.variant
            renderedPalmRest = style.palmRest
            if blendBoard { outgoing = renderer } else { renderer?.hide() }
            renderer = nil
            renderedLayer = style.layer
            renderedKind = style.kind
        }
        blendBoard = false
        noteProjection = nil
        if !staticRendering && renderer == nil {
            renderer = WireRenderer(
                shell: shell, keyboard: true,
                switchVertices: stack?.switchVertices, apple: scene.apple)
        }
        let annotate =
            (style.expanded || (style.layer == .exploded && style.notes)) && camera.pose == .iso && !motion.running
        if !staticRendering, let renderer {
            let tx = KeyboardArtwork.transform(from: size, in: bounds.size, camera: camera)
            let target = CGRect(origin: .zero, size: size).applying(tx)
            let look = WireRenderer.Style(
                dark: style.dark, labels: style.labels,
                lights: style.lights, customized: style.customized, press: held,
                keycaps: keycaps, separation: motion.separation,
                kind: style.layer == .pcb || scene.apple != nil ? nil : style.kind)
            if renderer.present(projection, style: look, in: self, rect: target) {
                if let outgoing { fadingBoard = renderer.crossfade(from: outgoing) }
                if annotate { noteProjection = projection }
                if drawing != nil {
                    drawing = nil
                    window?.invalidateCursorRects(for: self)
                }
                return
            }
        }
        if !staticRendering { renderer?.hide() }
        drawing = KeyboardArtwork(
            shell: shell, layout: .standard, camera: camera,
            exact: !motion.running && !dragging && held == nil, keycaps: keycaps,
            lampLift: KeyboardStack.lampHeight + KeyboardStack.Part.bezel.lift(motion.separation),
            switchVertices: stack?.switchVertices, projection: projection, press: held, apple: scene.apple)
        if annotate { noteProjection = projection }
        window?.invalidateCursorRects(for: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let style = previous, let c = NSGraphicsContext.current?.cgContext else { return }
        let camera = motion.presented ?? style.camera
        c.saveGState()
        c.clip(to: bounds)
        if let art = drawing {
            c.saveGState()
            c.concatenate(art.transform(in: bounds.size, camera: camera))
            art.draw(
                in: c, darkMode: style.dark, labels: style.labels, lit: style.lights,
                accent: style.variant != .mechanical ? (style.dark ? "#72c8ff" : "#075da7") : (style.layer == .pcb ? nil : style.kind.accent(dark: style.dark)),
                customized: style.customized
            )
            c.restoreGState()
        }
        if let projection = noteProjection {
            if style.expanded {
                drawStackNotes(in: c, projection: projection, camera: camera, dark: style.dark)
            } else {
                drawNotes(in: c, projection: projection, camera: camera, dark: style.dark, kind: style.kind)
            }
        }
        c.restoreGState()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
        guard let scene, let art = drawing else { return }
        let tx = art.transform(in: bounds.size, camera: scene.camera)
        guard !scene.expanded else { return }
        for part in art.drawing {
            if let rect = part.surface?.boundingBoxOfPath {
                let visible = rect.applying(tx).intersection(bounds)
                if !visible.isEmpty { addCursorRect(visible, cursor: .pointingHand) }
            }
        }
    }

    private func cancelInput() {
        pendingClick?.cancel()
        pendingClick = nil
        heldKey = nil
        press.cancel()
    }

    override func viewDidHide() {
        super.viewDidHide()
        cancelInput()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if window !== newWindow {
            cancelInput()
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
            if let newWindow {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(abortPress),
                    name: NSWindow.didResignKeyNotification, object: newWindow)
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func abortPress(_ note: Notification) { cancelInput() }

    private func key(at point: CGPoint, camera: Orbit) -> String? {
        guard let surface else { return nil }
        let tx = KeyboardArtwork.transform(from: surface.projection.size, in: bounds.size, camera: camera)
        return surface.key(at: point.applying(tx.inverted()))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        cancelInput()
        last = convert(event.locationInWindow, from: nil)
        audition = event.modifierFlags.contains(.option)
        dragging = event.clickCount > 1 && !audition
        if dragging {
            scene?.choose(.iso)
            return
        }
        guard let scene, !motion.running, let id = key(at: last, camera: scene.camera) else { return }
        heldKey = id
        press.begin(id, kind: scene.kind, in: self)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let scene else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - last.x
        let dy = point.y - last.y
        guard dragging || hypot(dx, dy) >= 3 else { return }
        if !dragging { cancelInput() }
        dragging = true
        var camera = motion.takeOver() ?? scene.orbit
        camera.drag(dx: dx, dy: dy, panning: event.modifierFlags.contains(.shift), in: bounds.size)
        scene.orbit = camera
        NSCursor.closedHand.set()
        last = point
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            if dragging && drawing != nil && scene?.pose == nil {
                needsLayout = true
                needsDisplay = true
            }
            dragging = false
            window?.invalidateCursorRects(for: self)
        }
        guard !dragging, !motion.running, let scene, let id = heldKey else { return }
        heldKey = nil
        let camera = scene.camera
        let point = convert(event.locationInWindow, from: nil)
        guard point == last || key(at: point, camera: camera) == id else {
            press.cancel()
            return
        }
        press.release()
        if scene.expanded { return }
        if audition || event.modifierFlags.contains(.option) {
            if scene.layer == .assembled { scene.toggleLight(for: id) }
            return
        }
        let layer = scene.layer
        let variant = scene.variant
        // Give a double click a chance to reset the camera without opening a sheet.
        let click = DispatchWorkItem { [weak self, weak scene] in
            guard let self, let scene, self.window != nil, self.inActiveWorkspace,
                scene.layer == layer, scene.variant == variant, !scene.expanded, scene.camera == camera
            else { return }
            if layer == .switches {
                scene.show(.exploded)
            } else if let key = scene.index.key(id) {
                self.bindings?.selection = key
            }
        }
        pendingClick = click
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.215, execute: click)
    }

    override func magnify(with event: NSEvent) { scene?.zoom(1 + event.magnification) }

    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaY != 0,
            event.cgEvent?.getIntegerValueField(.eventSourceUserData) != MosEventMarker.syntheticSmooth
        else { return }
        scene?.zoom(
            ViewportZoom.factor(
                deltaY: event.scrollingDeltaY, invertedFromDevice: event.isDirectionInvertedFromDevice,
                precise: event.hasPreciseScrollingDeltas))
    }
}
