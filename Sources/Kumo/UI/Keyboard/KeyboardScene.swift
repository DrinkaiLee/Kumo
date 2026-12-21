import SwiftUI

/// Only the destination is published. Intermediate frames belong to the viewport.
final class KeyboardScene: ObservableObject {
    static let views = Pose.allCases
    @Published var orbit = Orbit.keyboard(.iso)
    @Published var scrubPose: Pose?
    @Published var labels = true
    @Published private(set) var layer = KeyboardLayer.assembled
    @Published var kind = SwitchKind.linear
    @Published private(set) var expanded = false
    private var closedOrbit = Orbit.keyboard(.iso)
    @Published var notes = true
    private var boardOrbit = Orbit.keyboard(.iso)
    private var switchOrbit = KeyboardLayer.exploded.orbit(.iso)
    @Published private(set) var lights: Set<String> = ["NumLock"]
    @Published private(set) var ready = false
    private var preparing = false

    @Published private(set) var apple: AppleKeyboard?
    private(set) var palmRest = true
    private(set) var index = KeyboardIndex.standard
    private var notebook = KeyboardVariant.local ?? .air13
    private var external: KeyboardVariant?

    var variant: KeyboardVariant { apple?.variant ?? .mechanical }
    // On desktop Macs, follow the first recognised Magic Keyboard until the user
    // deliberately picks a board. A preview must never modify the HID selection.
    func followExternal(_ detected: [KeyboardVariant]) {
        guard KeyboardVariant.local == nil, external == nil, !variant.laptop else { return }
        select(detected.first ?? .mechanical)
        external = nil
    }

    func switchFamily(laptop: Bool, detected: [KeyboardVariant]) {
        guard laptop != variant.laptop else { return }
        select(laptop ? notebook : (external ?? detected.first ?? .mechanical))
    }

    func select(_ model: KeyboardVariant) {
        if model.laptop { notebook = model } else { external = model }
        guard model != variant else { return }
        if expanded { toggleExpansion() }
        show(.assembled)
        scrubPose = nil
        orbit = .keyboard(orbit.pose ?? .iso)
        let board = model == .mechanical ? nil : AppleKeyboard(model, palmRest: palmRest)
        index = board.map { KeyboardIndex(keys: $0.keys) } ?? .standard
        apple = board
    }

    func togglePalmRest() {
        guard variant.laptop else { return }
        palmRest.toggle()
        scrubPose = nil
        orbit.zoom = 1
        orbit.pan = .zero
        apple = AppleKeyboard(variant, palmRest: palmRest)
    }

    var pose: Pose? { scrubPose ?? orbit.pose }
    var model: Shell { apple?.shell ?? layer.model(for: kind) }
    private func preset(_ pose: Pose) -> Orbit {
        expanded && pose == .iso ? KeyboardStack.presentation : layer.orbit(pose)
    }
    var camera: Orbit {
        guard let scrubPose, scrubPose != orbit.pose else { return orbit }
        return preset(scrubPose)
    }

    func toggleExpansion() {
        guard apple == nil, layer == .assembled else { return }
        scrubPose = nil
        if expanded {
            orbit = closedOrbit
        } else {
            closedOrbit = orbit
            orbit = KeyboardStack.presentation
        }
        expanded.toggle()
    }

    func show(_ next: KeyboardLayer) {
        guard apple == nil, next != layer else { return }
        if expanded { toggleExpansion() }
        scrubPose = nil
        if next == .exploded {
            boardOrbit = orbit
            orbit = switchOrbit
        } else if layer == .exploded {
            switchOrbit = orbit
            orbit = boardOrbit
        }
        layer = next
    }

    func prepare(synchronously: Bool = false) {
        guard !preparing else { return }
        preparing = true
        let initial = kind
        if synchronously {
            _ = KeyboardStack.shared(initial)
            ready = true
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            _ = KeyboardStack.shared(initial)
            DispatchQueue.main.async { [weak self] in self?.ready = true }
        }
    }

    func choose(_ pose: Pose) {
        guard Self.views.contains(pose) else { return }
        scrubPose = nil
        orbit = preset(pose)
    }

    func zoom(_ factor: Double) {
        orbit.zoom = clamp(orbit.zoom * factor, 0.45, 3.5)
    }

    func toggleLight(for id: String) {
        guard apple == nil, KeyboardLayout.standard.indicators.contains(where: { $0.key == id }) else { return }
        if !lights.insert(id).inserted { lights.remove(id) }
    }
}
