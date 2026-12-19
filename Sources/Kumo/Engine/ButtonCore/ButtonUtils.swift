//
//  ButtonUtils.swift
//  Mos
//  按钮绑定工具类 - 获取配置和管理绑定 (带缓存)
//  Created by Claude on 2025/8/10.
//  Copyright © 2025年 Caldis. All rights reserved.
//

import Cocoa

struct ButtonBindingTriggerKey: Hashable {
    let type: EventType
    let code: UInt16
}

final class ButtonUtils {
    static let shared = ButtonUtils()

    /// Keep the front application and the most recent background wheel
    /// target independent. Parse each custom binding once per settings change.
    private struct Index {
        let group: OPTIONS_BUTTONS_DEFAULT
        let bindings: [ButtonBinding]
        let byTrigger: [ButtonBindingTriggerKey: [ButtonBinding]]
        let hasWheelBindings: Bool

        init(_ group: OPTIONS_BUTTONS_DEFAULT) {
            self.group = group
            bindings = group.binding.map { entry in
                var copy = entry
                copy.prepareCustomCache()
                return copy
            }
            byTrigger = Dictionary(grouping: bindings) {
                ButtonBindingTriggerKey(type: $0.triggerEvent.type, code: $0.triggerEvent.code)
            }
            hasWheelBindings = bindings.contains {
                $0.isEnabled && $0.triggerEvent.type == .mouse &&
                    AtlasWheelDirection(rawValue: $0.triggerEvent.code) != nil
            }
        }
    }

    private var foreground: Index?
    private var background: Index?

    init() {
        Options.shared.observe([.buttons, .application]) { [weak self] _ in
            self?.invalidateCache()
        }
    }

    func invalidateCache() {
        assertMainThread()
        foreground = nil
        background = nil
    }

    private func index(for group: OPTIONS_BUTTONS_DEFAULT) -> Index {
        if let foreground, foreground.group === group { return foreground }
        if let background, background.group === group { return background }
        let index = Index(group)
        if group === Options.shared.buttons { foreground = index }
        else { background = index }
        return index
    }

    func hasWheelBindings(in group: OPTIONS_BUTTONS_DEFAULT) -> Bool {
        index(for: group).hasWheelBindings
    }

    func getButtonBindings() -> [ButtonBinding] {
        index(for: Options.shared.buttons).bindings
    }

    func getButtonBindings(for type: EventType, code: UInt16,
                           in group: OPTIONS_BUTTONS_DEFAULT? = nil) -> [ButtonBinding] {
        let key = ButtonBindingTriggerKey(type: type, code: code)
        return index(for: group ?? Options.shared.buttons).byTrigger[key] ?? []
    }

    func getBestMatchingBinding(
        for event: InputEvent,
        in group: OPTIONS_BUTTONS_DEFAULT? = nil,
        where predicate: ((ButtonBinding) -> Bool)? = nil
    ) -> ButtonBinding? {
        let candidates = getButtonBindings(for: event.type, code: event.code, in: group)
        var bestBinding: ButtonBinding?
        var bestPriority = Int.min
        var bestSpecificity = -1

        for binding in candidates {
            guard binding.isEnabled else {
                continue
            }
            if let predicate, !predicate(binding) {
                continue
            }
            guard let priority = binding.triggerEvent.matchPriority(for: event) else {
                continue
            }
            // At equal modifier depth, an exact device rule must take
            // precedence over an earlier wildcard imported from global settings.
            let filter = binding.triggerEvent.deviceFilter
            let specificity = (filter?.vendorId != nil ? 1 : 0) + (filter?.productId != nil ? 1 : 0)
            if priority > bestPriority || (priority == bestPriority && specificity > bestSpecificity) {
                bestBinding = binding
                bestPriority = priority
                bestSpecificity = specificity
            }
        }

        return bestBinding
    }
}
