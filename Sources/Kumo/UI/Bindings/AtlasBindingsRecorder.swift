import AppKit
import SwiftUI

/// The recorder owns its event tap only between a user click and completion.
/// Closing, hiding or switching away from the source also ends capture.
struct AtlasBindingsRecorder: NSViewRepresentable {
    let mode: KeyRecordingMode
    var title: String = "录制"
    var localKeyboard = false
    var validation: (InputEvent) -> String? = { _ in nil }
    var onProblem: (String) -> Void
    var onResult: (InputEvent) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: title, target: context.coordinator, action: #selector(Coordinator.start(_:)))
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.toolTip = "点击后录制一次，按 Esc 取消，10 秒后自动结束"
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }
    func updateNSView(_ view: NSButton, context: Context) {
        context.coordinator.owner = self
        if !context.coordinator.capturing { view.title = title }
        view.isEnabled = context.environment.isEnabled
    }
    static func dismantleNSView(_ view: NSButton, coordinator: Coordinator) {
        coordinator.cancel()
        view.target = nil
    }
    final class Coordinator: NSObject, KeyRecorderDelegate {
        private static weak var active: Coordinator?
        static func cancelActive() { active?.cancel() }
        var owner: AtlasBindingsRecorder
        let recorder = KeyRecorder()
        private var monitor: Any?
        private var timeout: Timer?
        var capturing: Bool { monitor != nil || recorder.isRecording }
        private weak var source: NSButton?
        private var pending: InputEvent?
        private var problem: String?
        init(_ owner: AtlasBindingsRecorder) {
            self.owner = owner
            super.init()
            recorder.delegate = self
        }
        @objc func start(_ sender: NSButton) {
            if capturing {
                cancel()
                return
            }
            guard let window = sender.window else { return }
            guard owner.localKeyboard || AXIsProcessTrusted() else {
                owner.onProblem("录制需要「\(PermissionHelper.Permission.accessibility.name)」权限。也可以从菜单手动选择。")
                return
            }
            Self.active?.cancel()
            Self.active = self
            source = sender
            owner.onProblem("")
            pending = nil
            problem = nil
            let center = NotificationCenter.default
            center.addObserver(
                self, selector: #selector(leave), name: NSApplication.didResignActiveNotification, object: nil)
            center.addObserver(self, selector: #selector(leave), name: NSWindow.willCloseNotification, object: window)
            center.addObserver(
                self, selector: #selector(leave), name: NSWindow.willMiniaturizeNotification, object: window)
            if owner.localKeyboard {
                center.addObserver(self, selector: #selector(leave), name: NSWindow.didResignKeyNotification, object: window)
                recordInEditor(window)
                return
            }
            recorder.startRecording(from: sender, mode: owner.mode)
            if !recorder.isRecording {
                cancel()
                owner.onProblem("无法开始录制，请检查「\(PermissionHelper.Permission.accessibility.name)」权限。")
            }
        }
        /// Capture only the next key in this sheet. Do not start a global
        /// event tap or ask for permissions in the independent preview.
        private func recordInEditor(_ window: NSWindow) {
            onRecordingStarted(recorder)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
                guard let self, let window, window.isKeyWindow, event.window === window else { return event }
                if event.isARepeat { return nil }
                if event.keyCode == 53 {
                    self.cancel()
                    return nil
                }
                guard let cg = event.cgEvent else { return event }
                let input = InputEvent(type: .keyboard, code: event.keyCode,
                    modifiers: CGEventFlags(rawValue: cg.flags.rawValue & KeyCode.modifiersMask),
                    phase: .down, source: .cgEvent(cg), device: nil)
                self.finish()
                if let issue = self.owner.validation(input) { self.owner.onProblem(issue) }
                else { self.owner.onResult(input) }
                return nil
            }
            timeout = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in self?.cancel() }
        }
        @objc private func leave(_ notification: Notification) { cancel() }
        func cancel() {
            pending = nil
            problem = nil
            recorder.stopRecording()
            finish()
        }
        private func finish() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            timeout?.invalidate()
            timeout = nil
            NotificationCenter.default.removeObserver(self)
            if Self.active === self { Self.active = nil }
            source?.title = owner.title
            source?.bezelColor = nil
            source = nil
        }
        func onRecordingStarted(_ recorder: KeyRecorder) {
            source?.title = "录制中"
            source?.bezelColor = .controlAccentColor
        }
        func validateRecordedEvent(_ recorder: KeyRecorder, event: InputEvent) -> Bool {
            problem = owner.validation(event)
            return problem == nil
        }
        func onEventRecorded(_ recorder: KeyRecorder, didRecordEvent event: InputEvent, isDuplicate: Bool) {
            if !isDuplicate { pending = event }
        }
        func onRecordingStopped(_ recorder: KeyRecorder, didRecord: Bool) {
            let event = pending
            let note = problem
            pending = nil
            problem = nil
            finish()
            if let note { owner.onProblem(note) } else if didRecord, let event { owner.onResult(event) }
        }
        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
            timeout?.invalidate()
            recorder.delegate = nil
            recorder.stopRecording()
            NotificationCenter.default.removeObserver(self)
        }
    }
}

struct AtlasHotkeyButton: View {
    let title: String
    @Binding var hotkey: ScrollHotkey?
    var conflicts: [ScrollHotkey] = []
    var standardButtonCount: Int = 5
    @StateObject private var notice = HotkeyNotice()
    private final class HotkeyNotice: ObservableObject {
        @Published var problem = ""
    }
    private func recordedHotkey(_ input: InputEvent) -> ScrollHotkey {
        let event = AtlasBindingsDraft.fromRecording(input)
        return ScrollHotkey(type: event.type, code: event.code)
    }
    private func standardButton(_ key: ScrollHotkey) -> UInt16 {
        LogiCenter.shared.nativeMouseButton(forMosCode: key.code) ?? key.code
    }
    private func objection(_ key: ScrollHotkey) -> String? {
        if key.type == .mouse && (standardButton(key) < 2 || LogiCenter.isPrimaryMouseButton(key.code)) {
            return "左键和右键保留给系统。"
        }
        let inUse = conflicts.contains { other in
            other == key || (other.isModifierKey && key.isModifierKey && other.modifierMask == key.modifierMask)
                || (key.type == .mouse && other.type == .mouse && standardButton(other) == standardButton(key))
        }
        return inUse ? "该键已分配给另一个滚轮操作。" : nil
    }
    private func set(_ value: ScrollHotkey?) {
        if let value, let reason = objection(value) {
            notice.problem = reason
            return
        }
        notice.problem = ""
        hotkey = value
    }
    @ViewBuilder private func option(_ type: EventType, _ code: UInt16) -> some View {
        let candidate = ScrollHotkey(type: type, code: code)
        Button((candidate == hotkey ? "✓  " : "") + AtlasBindingLabel.hotkey(candidate)) { set(candidate) }
            .disabled(objection(candidate) != nil)
    }
    var body: some View {
        HStack(spacing: 3) {
            Menu {
                Button("关闭") { set(nil) }
                Divider()
                ForEach([56, 58, 55, 59, 63] as [UInt16], id: \.self) { key in option(.keyboard, key) }
                Divider()
                ForEach(AtlasBindingsDraft.standardButtons(count: standardButtonCount), id: \.self) { key in
                    option(.mouse, key)
                }
                ForEach(AtlasBindingLabel.keyboardGroups.indices, id: \.self) { i in
                    Menu(AtlasBindingLabel.keyboardGroups[i].0) {
                        ForEach(AtlasBindingLabel.keyboardGroups[i].1, id: \.self) { code in option(.keyboard, code) }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 13)).frame(width: 72, alignment: .leading)
                    HStack(spacing: 5) {
                        Text(AtlasBindingLabel.hotkey(hotkey)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.sub)
                    }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 9)
                        .frame(maxWidth: .infinity).frame(height: 29)
                        .background(Color.inset, in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .panelMenu().accessibilityLabel(title).accessibilityValue(AtlasBindingLabel.hotkey(hotkey))
            if !LaunchOptions.editablePreview {
                AtlasBindingsRecorder(
                    mode: .singleKey, validation: { objection(recordedHotkey($0)) },
                    onProblem: { notice.problem = $0 }, onResult: { set(recordedHotkey($0)) }
                )
                .frame(width: 60, height: 28)
            }
        }
        .alert(
            "设置滚轮按键", isPresented: Binding(get: { !notice.problem.isEmpty }, set: { if !$0 { notice.problem = "" } })
        ) {
            Button("知道了", role: .cancel) { notice.problem = "" }
        } message: {
            Text(notice.problem)
        }
    }
}
