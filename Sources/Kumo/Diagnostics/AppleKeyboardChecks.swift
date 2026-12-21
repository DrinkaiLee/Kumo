import AppKit
import Metal

/// Verify every target in both projections, including the half-height arrows and numeric Enter.
func checkAppleKeyboards() {
    precondition(KeyboardVariant.builtIn(model: "Mac17,3") == .air13)
    precondition(KeyboardVariant.builtIn(model: "Mac14,15") == .air15)
    precondition(KeyboardVariant.builtIn(model: "MacBookPro18,1") == .pro16)
    precondition(KeyboardVariant.builtIn(model: "Mac17,2") == .pro14)
    precondition(KeyboardVariant.builtIn(model: "MacBookAir10,1") == .airM1)
    precondition(KeyboardVariant.builtIn(model: "Mac17,5") == .neo)
    precondition(KeyboardVariant.builtIn(model: "Unknown") == nil)
    let scene = KeyboardScene()
    scene.show(.exploded)
    let gpu = MTLCreateSystemDefaultDevice()
    var targets = 0
    for model in KeyboardVariant.allCases where model != .mechanical {
        scene.select(model)
        precondition(scene.layer == .assembled && !scene.expanded)
        scene.toggleExpansion()
        scene.show(.pcb)
        precondition(scene.layer == .assembled && !scene.expanded && scene.variant == model)
        let board = scene.apple!
        let count = model.fullSize ? 109 : (model == .pro13 ? 66 : 78)
        let ids = Set(board.keys.map(\.id))
        let mapped = Set(scene.index.keys.map(\.id))
        precondition(board.keys.count == count && ids.count == count)
        precondition(ids == Set(board.shell.targets.keys) && ids == Set(board.shell.travelRanges.keys))
        precondition(mapped == ids.subtracting(["Fn", "TouchID", "Lock"]))
        precondition(scene.index.matches("command").count == 2 && scene.index.matches("option").count == 2)
        precondition(scene.index.matches("⌘").count == 2 && scene.index.matches("⌥").count == 2)
        precondition(scene.index.key("PadEqual")?.code == (model.fullSize ? 81 : nil))
        precondition(scene.index.key("F19")?.code == (model.fullSize ? 80 : nil))
        precondition(scene.index.key("PrintScreen")?.title == (model.fullSize ? "F13" : nil))
        precondition(scene.index.key("F1")?.code == (model == .pro13 ? nil : 122))
        for (i, key) in board.keys.enumerated() {
            for other in board.keys.dropFirst(i + 1) {
                let overlap = key.bounds.intersection(other.bounds)
                precondition(overlap.isEmpty || overlap.width < 0.0001 || overlap.height < 0.0001)
            }
            if mapped.contains(key.id) {
                precondition(scene.index.key(key.id)?.code == KeyboardBindingKey(key.id)?.code)
            }
        }
        for pose in [Pose.top, .iso] {
            let camera = Orbit.keyboard(pose)
            let size = model.size(for: camera, palmRest: true)
            let p = Projection(board.shell, size, camera, labels: false, eyeDistance: camera.keyboardEye)
            let surface = KeyboardSurface(shell: board.shell, projection: p, caps: nil, switches: nil)
            for key in board.keys {
                let pos = p.targets[key.id]!
                let id = surface.key(at: CGPoint(x: pos.x, y: pos.y))
                precondition(id == key.id, "Missed \(key.id) on \(model) in \(pose)")
                targets += 1
            }
            let key = "Space"
            let press = KeyDepression(id: key, amount: 1, reducedMotion: false, travel: 0.92)
            let down = p.moving(key, in: board.shell, by: press.offset)
            precondition(down.targets[key]!.z < p.targets[key]!.z && down.targets["A"] == p.targets["A"])
            if pose == .top, let gpu {
                let atlas = KeyboardGlyphs(device: gpu, apple: board)!
                precondition(atlas.marks.count == count && atlas.marks.values.allSatisfy { $0.count == 2 })
                let renderer = WireRenderer(shell: board.shell, keyboard: true, apple: board)!
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: Int(size.width), height: Int(size.height), mipmapped: false)
                descriptor.usage = .renderTarget
                let texture = gpu.makeTexture(descriptor: descriptor)!
                let frame = renderer.encode(
                    down, style: .init(dark: false, customized: ["A"], press: press),
                    in: CGRect(origin: .zero, size: size), target: texture)!
                frame.commit()
                frame.waitUntilCompleted()
                precondition(frame.status == .completed)
            }
        }
        if model.laptop {
            scene.togglePalmRest()
            precondition(scene.apple!.shell.targets["A"] != board.shell.targets["A"])
            precondition(Set(scene.index.keys.map(\.id)) == mapped)
            scene.togglePalmRest()
        }
    }
    scene.select(.pro16)
    scene.switchFamily(laptop: false, detected: [.magic])
    precondition(scene.variant == .numericTouch)
    scene.switchFamily(laptop: true, detected: [])
    precondition(scene.variant == .pro16)
    scene.select(.mechanical)
    precondition(scene.apple == nil && scene.index.keys.count == 104)
    let other = KeyboardScene()
    other.select(.air15)
    other.switchFamily(laptop: false, detected: [.magic])
    precondition(other.variant == .magic)
    print(
        "PASS Apple keyboard geometry, \(targets) key hits, shared mappings and \(gpu == nil ? "CPU" : "Metal") rendering"
    )
}
