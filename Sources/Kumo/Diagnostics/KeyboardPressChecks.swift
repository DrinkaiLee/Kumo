import AVFoundation
import AppKit

func checkKeyboardPresses() {
    let keys = KeyboardLayout.standard.keys
    let stack = KeyboardStack.shared(.linear)
    for layer in [KeyboardLayer.assembled, .switches] {
        let shell = layer.model(for: .linear)
        precondition(shell.travelRanges.count == keys.count)
        for key in keys {
            let count = (layer == .assembled ? 2 : 1) + KeyboardAssembly.stabilizers(key).count
            precondition(shell.travelRanges[key.id]?.count == count)
        }
        for pose in [Pose.top, .iso] {
            let camera = Orbit.keyboard(pose)
            let rest = Projection(shell, camera.keyboardSize, camera, labels: false, eyeDistance: camera.keyboardEye)
            let surface = KeyboardSurface(
                shell: shell, projection: rest,
                caps: layer == .assembled ? stack.ranges[KeyboardStack.Part.caps.rawValue] : nil, switches: nil)
            for key in keys {
                let center = rest.targets[key.id]!
                precondition(surface.key(at: CGPoint(x: center.x, y: center.y)) == key.id, "Miss \(key.id) \(pose)")
            }
            let press = KeyDepression(id: "Space", amount: 1, reducedMotion: false)
            let down = rest.moving(press.id, in: shell, by: press.offset)
            precondition(down.targets["Space"]!.z < rest.targets["Space"]!.z && down.targets["A"] == rest.targets["A"])
            let moving = Set(shell.travelRanges["Space"]!.flatMap { $0 })
            for index in shell.points.indices {
                let expected =
                    moving.contains(index) ? rest.project(shell.points[index] + press.offset) : rest.projected[index]
                precondition(down.projected[index] == expected)
            }
        }
    }
    print("PASS 104 caps and switches, fixed camera and sockets, coupled spacebar stabilizers")
    for kind in SwitchKind.allCases {
        var stroke = KeyStrokeMotion(kind: kind, start: 0)
        precondition(stroke.amount(at: 0) == 0 && stroke.amount(at: 4) == 1)
        stroke.release(at: 0.003)
        precondition(stroke.amount(at: stroke.bottom) == 1 && stroke.amount(at: 0.26) < 0.0001)
    }
    do {
        let red = try KeyboardRecordings(.linear).keys
        let brown = try KeyboardRecordings(.tactile).keys
        for bank in [red, brown] {
            precondition(Set(bank.keys) == Set(keys.map(\.id)))
            precondition(Set(bank.values.map(\.down)).count >= 80)
            precondition(bank["Space"]?.down != bank["Enter"]?.down)
            for (id, pair) in bank {
                precondition(pair.down != pair.up && red[id]?.down != brown[id]?.down && red[id]?.up != brown[id]?.up)
                for wave in [pair.down, pair.up] {
                    let player = try AVAudioPlayer(data: wave, fileTypeHint: AVFileType.wav.rawValue)
                    precondition((0.04...0.13).contains(player.duration) && player.numberOfChannels == 1, id)
                }
            }
        }
        print("PASS downstroke, hold and rebound, 104 key pairs on each MX switch, 416 playable clips")
    } catch {
        preconditionFailure("Invalid keyboard sound bank: \(error)")
    }
}
