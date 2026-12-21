import AtlasHardware
import SwiftUI
import UniformTypeIdentifiers

/// Editing commands target the visible profile and scope, independently of
/// the device that produced the last global event.
extension InputController {
    static func title(_ rule: Application) -> String {
        if let title = rule.displayName, !title.isEmpty { return title }
        if let part = rule.path.split(separator: "/").last(where: { $0.hasSuffix(".app") }) {
            return String(part.dropLast(4))
        }
        return URL(fileURLWithPath: rule.path).lastPathComponent
    }

    func value<T>(_ path: ReferenceWritableKeyPath<DevicePreset, T>) -> Binding<T> {
        Binding(get: { self.preset[keyPath: path] }, set: { v in self.change { $0[keyPath: path] = v } })
    }
    func wheel<T>(_ path: ReferenceWritableKeyPath<OPTIONS_SCROLL_DEFAULT, T>) -> Binding<T> {
        let owner = preset
        let target = scroll
        let rule = scope
        return Binding(
            get: { target[keyPath: path] },
            set: { [weak self] value in
                guard let self, self.preset === owner, self.scope == rule, self.scroll === target, !self.bypass,
                    self.selectedRule?.inherit != true
                else { return }
                self.change { _ in target[keyPath: path] = value }
            })
    }
    func restoreScrollParameters() {
        guard !bypass, selectedRule?.inherit != true else { return }
        let defaults = OPTIONS_SCROLL_DEFAULT()
        change { profile in
            let value = profile.effective(scope)
            value.step = defaults.step
            value.speed = defaults.speed
            value.duration = defaults.duration
            value.deadZone = defaults.deadZone
        }
    }
    func editBindings(_ values: [ButtonBinding]) {
        change { $0.setActions(values, scope) }
    }
    func setRuleMode(_ index: Int, buttons: Bool) {
        guard let rule = selectedRule else { return }
        closeEditor()
        change { preset in
            if index == 2 {
                preset.bypass.insert(rule.path)
                return
            }
            preset.bypass.remove(rule.path)
            if buttons {
                if index == 0 {
                    rule.buttons = nil
                } else if rule.buttons == nil {
                    preset.setActions(preset.bindings, rule.path)
                }
            } else {
                if index == 1 && rule.inherit {
                    rule.scroll = DevicePreset.clone(preset.scroll) ?? OPTIONS_SCROLL_DEFAULT()
                }
                rule.inherit = index == 0
            }
        }
    }

    func chooseApp() {
        guard let device else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle, .executable]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        guard panel.runModal() == .OK, self.device?.id == device.id else { return }
        addApps(panel.urls)
    }
    func addApps(_ urls: [URL]) {
        for url in urls where url.standardizedFileURL != Bundle.main.bundleURL.standardizedFileURL {
            let path = url.path
            if preset.rule(path) == nil {
                let target = Application(path: path)
                target.displayName = url.deletingPathExtension().lastPathComponent
                change { $0.rules.append(target) }
            }
            chooseScope(path)
        }
    }

}
