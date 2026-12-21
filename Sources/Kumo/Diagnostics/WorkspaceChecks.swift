import Foundation

func checkDeviceWorkspaces() {
    let state = AtlasState()
    let mice = LaunchOptions.sampleDevices()
    state.apply(mice)
    precondition(state.workspace == .mouse && DeviceWorkspace.allCases == [.keyboard, .mouse])
    state.tab = .scroll
    state.setView(.right)
    state.zoom(1.4)
    let mouseCamera = state.orbit
    let revision = state.modelRevision
    state.testing = true
    state.info = true
    state.hover = "G3"
    state.scrubPose = .bottom
    state.selectWorkspace(.keyboard)
    precondition(!state.testing && !state.info && state.hover == nil && state.scrubPose == nil)
    state.startTesting()
    precondition(!state.testing)
    let keyboard = state.keyboardView
    precondition(KeyboardScene.views == Pose.allCases)
    keyboard.prepare(synchronously: true)
    state.toggleLabels()
    precondition(state.labels && !keyboard.labels)
    for pose in KeyboardScene.views {
        state.selectCamera(pose)
        let art = KeyboardArtwork(
            shell: keyboard.model, layout: .standard, camera: keyboard.camera,
            lampLift: KeyboardStack.lampHeight)
        precondition(art.drawing.compactMap(\.key).count == 104 && keyboard.pose == pose)
        if pose != .top && pose != .iso {
            precondition(art.drawing.allSatisfy { $0.surface == nil && $0.legend == nil })
            precondition(art.lights.isEmpty && art.drawing[0].strokes.contains { !$0.isEmpty })
            continue
        }
        precondition(art.lights.map(\.key) == ["NumLock", "CapsLock", "ScrollLock"])
        // Both pairs span the same two switch pitches in the navigation
        // block. Compare centre spacing, independent of the cap's tilt.
        func distance(_ a: String, _ b: String) -> CGFloat {
            func center(_ id: String) -> CGPoint {
                let box = art.drawing.first { $0.key?.id == id }!.surface!.boundingBoxOfPath
                return CGPoint(x: box.midX, y: box.midY)
            }
            let p = center(a)
            let q = center(b)
            return hypot(p.x - q.x, p.y - q.y)
        }
        let ratio = distance("PrintScreen", "Pause") / distance("Left", "Right")
        if pose == .top { precondition(abs(ratio - 1) < 0.00001) } else { precondition(ratio < 0.99 && ratio > 0.80) }
        keyboard.zoom(1.3)
        keyboard.orbit.pan = CGPoint(x: -30, y: 12)
        let tx = art.transform(in: CGSize(width: 990, height: 460), camera: keyboard.camera)
        for part in art.drawing {
            guard let key = part.key, let bounds = part.surface?.boundingBoxOfPath else { continue }
            let point = CGPoint(x: bounds.midX, y: bounds.midY).applying(tx)
            precondition(art.key(at: point.applying(tx.inverted()))?.id == key.id)
        }
        for lamp in art.lights { keyboard.toggleLight(for: lamp.key) }
    }
    keyboard.toggleLight(for: "A")
    precondition(keyboard.lights == ["NumLock"])
    state.selectCamera(.left)
    precondition(keyboard.camera == .keyboard(.left))
    keyboard.orbit.drag(dx: 42, dy: 35, panning: false, in: CGSize(width: 980, height: 480))
    precondition(keyboard.pose == nil && keyboard.camera.yaw > 90 && keyboard.camera.elevation > 0)
    let keyboardCamera = keyboard.camera
    let begin = Orbit(yaw: 350, elevation: 34, zoom: 1.5, pan: CGPoint(x: 18, y: 6), pose: nil)
    let flight = CameraMove(from: begin, to: .keyboard(.top))
    let mid = flight.at(0.5)
    precondition(mid.pose == nil && mid.yaw == 355 && mid.elevation == 62 && mid.zoom == 1.25)
    precondition(mid.pan == CGPoint(x: 9, y: 3) && flight.at(1) == .keyboard(.top))
    for pose in Pose.allCases {
        let next = CameraMove(from: mid, to: .keyboard(pose))
        precondition(abs(next.yaw) <= 180 && next.at(0) == mid && next.at(1) == .keyboard(pose))
    }
    print("PASS five keyboard poses, occlusion, manual orbit and shortest camera moves")
    checkKeyboardAssembly(keyboard)
    checkKeyboardBindings()
    checkKeyboardPresses()
    precondition(keyboard.camera == keyboardCamera && state.orbit == mouseCamera)
    keyboard.scrubPose = .iso
    state.selectWorkspace(.mouse)
    precondition(keyboard.scrubPose == nil && keyboard.camera == keyboardCamera)
    precondition(state.modelRevision == revision && state.device == mice[0])
    precondition(state.tab == .scroll && state.orbit == mouseCamera)
    state.selectWorkspace(.keyboard)
    state.apply([])
    state.apply(mice)
    precondition(state.workspace == .keyboard && keyboard.camera == keyboardCamera)
    state.showModel("g502")
    precondition(state.workspace == .mouse && state.preview == "g502")
    print("PASS workspace navigation, camera isolation, test cleanup, hotplug, 104 key hits and lock lights")
}

private func checkKeyboardAssembly(_ scene: KeyboardScene) {
    let keys = KeyboardLayout.standard.keys
    let addresses = keys.map(KeyboardAssembly.Site.init)
    precondition(Set(addresses.map { $0.row * 32 + $0.col }).count == keys.count)
    precondition(Set(addresses.map(\.row)).count == 6 && Set(addresses.map(\.col)).count == 22)
    precondition(keys.flatMap(KeyboardAssembly.stabilizers).count == 16)
    let saved = scene.orbit
    scene.show(.switches)
    let plate = scene.model
    let top = Orbit.keyboard(.top)
    let frame = Frame(
        plate, size: top.keyboardSize, view: top, labels: false, mesh: true,
        showHidden: false, traceStrokes: false)
    scene.show(.pcb)
    let pcb = scene.model
    for pose in Pose.allCases {
        let view = Orbit.keyboard(pose)
        let a = Projection(plate, view.keyboardSize, view, labels: false, eyeDistance: view.keyboardEye)
        let b = Projection(pcb, view.keyboardSize, view, labels: false, eyeDistance: view.keyboardEye)
        precondition(a.pixelsPerMM == b.pixelsPerMM && a.project(.zero) == b.project(.zero))
    }
    for dark in [false, true] {
        precondition(SwitchKind.linear.accent(dark: dark) == (dark ? "#FFBE71" : "#9E4D05"))
        precondition(SwitchKind.tactile.accent(dark: dark) == (dark ? "#72C8FF" : "#075DA7"))
    }
    print("PASS registered switch/PCB framing across five poses, linear amber and tactile blue")
    precondition(scene.layer == .pcb && scene.orbit == saved)
    precondition(plate.targets.count == 104 && pcb.targets.count == 104)
    for key in keys {
        let stem = plate.targets[key.id]!
        let pin = pcb.targets[key.id]!
        precondition(abs(pin.x - stem.x - KeyboardAssembly.common.x) < 0.0001)
        precondition(abs(pin.y - stem.y - KeyboardAssembly.common.y) < 0.0001)
        let point = frame.projection.targets[key.id]!
        precondition(frame.key(at: CGPoint(x: point.x, y: point.y)) == key.id, "Missing switch \(key.id)")
    }
    scene.show(.exploded)
    let detail = scene.model
    precondition(Set(detail.faces.compactMap(\.key)) == ["stem", "base", "cover", "spring", "contacts"])
    for model in [plate, pcb, detail] {
        let indices = model.points.indices
        precondition(model.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        precondition(
            model.faces.allSatisfy { indices.contains($0.a) && indices.contains($0.b) && indices.contains($0.c) })
        precondition(model.strokes.allSatisfy { indices.contains($0.a) && indices.contains($0.b) })
    }
    scene.choose(.right)
    scene.zoom(1.7)
    scene.show(.assembled)
    precondition(scene.orbit == saved)
    scene.show(.exploded)
    precondition(scene.pose == .right && scene.orbit.zoom == 1.7)
    scene.show(.assembled)
    print("PASS keyboard assembly, 104 switch hits, 8 stabilizers, matrix addresses, mesh bounds and camera recall")
    checkKeyboardStack(scene)
}

private func checkKeyboardStack(_ scene: KeyboardScene) {
    let original = scene.orbit
    let parts = KeyboardStack.Part.allCases
    let linear = KeyboardStack.shared(.linear)
    precondition(parts.count == 7 && linear.ranges.count == parts.count)
    precondition(linear.ranges.reduce(0) { $0 + $1.count } == linear.mesh.points.count)
    precondition(linear.ranges.allSatisfy { !$0.isEmpty })
    precondition(linear.mesh.targets.count == 104)
    for amount in [0.0, 0.25, 0.5, 0.75, 1.0] {
        let positioned = linear.positioned(amount)
        let shifts = parts.map { $0.lift(amount) }
        precondition(shifts == shifts.sorted(by: >))
        for part in parts {
            let dz = shifts[part.rawValue]
            let region = linear.ranges[part.rawValue]
            for i in region {
                let closed = linear.mesh.points[i]
                precondition(positioned.points[i] == closed + Point3(0, 0, dz))
            }
        }
        for (key, target) in positioned.targets {
            precondition(target == linear.mesh.targets[key]! + Point3(0, 0, shifts[0]))
        }
    }
    let opened = linear.positioned(1)
    // Interlocking parts can meet at rest but must clear one another in the exploded view.
    for (upper, lower) in zip(linear.ranges, linear.ranges.dropFirst()) {
        let minZ = opened.points[upper].map(\.z).min()!
        let maxZ = opened.points[lower].map(\.z).max()!
        precondition(minZ > maxZ)
    }
    for face in opened.faces {
        precondition(
            opened.points.indices.contains(face.a) && opened.points.indices.contains(face.b)
                && opened.points.indices.contains(face.c))
    }
    for crease in opened.creases {
        precondition(opened.faces.indices.contains(crease.first) && opened.faces.indices.contains(crease.second))
    }
    let tactile = KeyboardStack.shared(.tactile)
    precondition(linear.ranges == tactile.ranges)
    for region in linear.ranges {
        let same = linear.mesh.points[region].elementsEqual(tactile.mesh.points[region])
        precondition(same == (region != linear.switchVertices))
    }
    let ramp = SwitchKind.linear.profile.map(\.y)
    let bump = SwitchKind.tactile.profile.map(\.y)
    precondition(ramp == ramp.sorted() && bump.max()! > bump.last!)
    let detail = KeyboardLayer.exploded
    precondition(detail.model(for: .linear).points != detail.model(for: .tactile).points)
    scene.toggleExpansion()
    precondition(scene.expanded && scene.camera == KeyboardStack.presentation)
    scene.choose(.right)
    scene.zoom(1.4)
    scene.toggleExpansion()
    precondition(!scene.expanded && scene.orbit == original)
    scene.toggleExpansion()
    scene.kind = .tactile
    scene.show(.switches)
    precondition(scene.kind == .tactile && !scene.expanded && scene.orbit == original)
    scene.show(.assembled)
    scene.kind = .linear
    print("PASS two distinct switch profiles, seven registered meshes, separation, picking anchors and exact return")
}
