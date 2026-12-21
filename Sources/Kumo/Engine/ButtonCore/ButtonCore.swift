//
//  ButtonCore.swift
//  Mos
//  鼠标按钮事件截取与处理核心类
//  Created by Claude on 2025/8/10.
//  Copyright © 2025年 Caldis. All rights reserved.
//

import Cocoa

final class ButtonCore {
    static let shared = ButtonCore()
    private(set) var isActive = false
    private(set) var dispatchInterceptor: Interceptor?

    // Intercept before system assignments (e.g. Mission Control), but only
    // rewrite drags that started with a consumed primary button press.
    private static let events: [CGEventType] = [
        .keyDown, .keyUp, .otherMouseDown, .otherMouseUp,
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
        .leftMouseDragged, .rightMouseDragged
    ]
    let dispatchEventMask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    let dispatchEventTapLocation = CGEventTapLocation.cgSessionEventTap
    let buttonEventCallBack: CGEventTapCallBack = { _, type, event, _ in
        ButtonCore.filter(type, event: event)
    }

    static func filter(_ type: CGEventType, event: CGEvent,
                       processor: InputProcessor = .shared) -> Unmanaged<CGEvent>? {
        let original = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            processor.clearActiveBindings()
            return original
        }
        guard !AtlasEventGate.isSynthetic(event) else { return original }

        let keyboard = type == .keyDown || type == .keyUp
        if keyboard, AtlasEventGate.suppressOnboard?(event) == true { return nil }
        if type == .leftMouseDragged || type == .rightMouseDragged {
            if processor.ownsPrimaryDrag(event) {
                event.type = .mouseMoved
                event.setIntegerValueField(.mouseEventButtonNumber, value: 0)
            }
            return original
        }

        let input = InputEvent(fromCGEvent: event)
        if type == .leftMouseDown || type == .rightMouseDown {
            processor.prepareForPrimaryPress(input)
            // Recovery chord always preserves the native left and right buttons.
            if event.flags.contains([.maskAlternate, .maskShift]) { return original }
        }
        // A release still belongs to the original press if a device, app rule,
        // or recording state has changed since then.
        if input.phase == .down, !AtlasEventGate.shouldProcess(event) { return original }
        if processor.process(input) == .consumed { return nil }
        if keyboard, processor.activeModifierFlags != 0 {
            event.flags = processor.combinedModifierFlags(physicalModifiers: input.modifiers)
        }
        return original
    }

    func enable(keyboard: Bool) {
        guard !isActive else { return }
        do {
            let interceptor = try Interceptor(
                event: AtlasEventGate.eventMask(dispatchEventMask, keyboard: keyboard),
                handleBy: buttonEventCallBack,
                listenOn: dispatchEventTapLocation,
                placeAt: .tailAppendEventTap,
                for: .defaultTap, supervision: .engine
            )
            interceptor.onRestart = { InputProcessor.shared.clearActiveBindings() }
            dispatchInterceptor = interceptor
            isActive = true
        } catch {
            NSLog("ButtonCore: Failed to create interceptor: \(error)")
        }
    }

    func disable() {
        guard isActive else { return }
        dispatchInterceptor?.stop()
        dispatchInterceptor = nil
        isActive = false
        InputProcessor.shared.clearActiveBindings()
    }

}
