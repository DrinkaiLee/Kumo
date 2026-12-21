import AVFoundation
import Foundation

/// Both banks contain independent down/up recordings. The lookup key is the
/// same ANSI ID used by the mesh and the binding editor.
struct KeyboardRecordings {
    struct Pair: Decodable {
        let down: Data
        let up: Data
    }
    let keys: [String: Pair]
    static let root: URL = {
        let app = Bundle.main.resourceURL?.appendingPathComponent("KeySounds")
        if let app, FileManager.default.fileExists(atPath: app.path) { return app }
        #if SWIFT_PACKAGE
            return (Bundle.module.resourceURL ?? Bundle.module.bundleURL).appendingPathComponent("KeySounds")
        #else
            return Bundle.main.bundleURL.appendingPathComponent("KeySounds")
        #endif
    }()

    init(_ kind: SwitchKind) throws {
        let file = Self.root.appendingPathComponent(kind == .linear ? "red.plist" : "brown.plist")
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        keys = try PropertyListDecoder().decode([String: Pair].self, from: data)
    }
}

/// Only the most recent voices stay resident. Separate players let a release
/// ring out while the next key is pressed, even on a repeated key.
final class KeyboardSound {
    static let shared = KeyboardSound()
    private let queue = DispatchQueue(label: "Kumo.keyboard.sound", qos: .userInitiated)
    private var banks: [SwitchKind: KeyboardRecordings] = [:]
    private struct Voice {
        let kind: SwitchKind
        let key: String
        let release: Bool
        let player: AVAudioPlayer
    }
    private var recent = [Voice]()

    func play(_ kind: SwitchKind, key: String, release: Bool) {
        queue.async {
            if let index = self.recent.lastIndex(where: {
                $0.kind == kind && $0.key == key && $0.release == release && !$0.player.isPlaying
            }) {
                let voice = self.recent.remove(at: index)
                self.recent.append(voice)
                voice.player.currentTime = 0
                voice.player.play()
                return
            }
            do {
                if self.banks[kind] == nil { self.banks[kind] = try KeyboardRecordings(kind) }
                guard let sample = self.banks[kind]?.keys[key] else { return }
                let player = try AVAudioPlayer(
                    data: release ? sample.up : sample.down,
                    fileTypeHint: AVFileType.wav.rawValue)
                guard player.play() else { return }
                self.recent.append(Voice(kind: kind, key: key, release: release, player: player))
                if self.recent.count > 12 { self.recent.removeFirst() }
            } catch {
                NSLog("Kumo keyboard audio unavailable: %@", error.localizedDescription)
            }
        }
    }
}
