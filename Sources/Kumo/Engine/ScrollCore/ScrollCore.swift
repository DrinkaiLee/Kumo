//
//  ScrollCore.swift
//  Mos
//  滚动事件截取与插值计算核心类
//  Created by Caldis on 2017/1/14.
//  Copyright © 2017年 Caldis. All rights reserved.
//

import Cocoa

/// 滚动事件的来源层级与平滑帧的投递方式
enum ScrollRoute {
    /// Annotated Session tap 捕获, 平滑帧 CGEventPostToPid 投递到事件目标进程
    case standard
    /// 应用适配器在 session 层捕获, 平滑帧交给适配器的输出端
    case adapter(ScrollAdapterRoute)
}

// WPS rounds wheel zoom to whole percentage points (10 continuous wheel points).
// Merge rapid inputs into a single short tail instead of queuing animations.
struct WPSZoomSteps {
    private var remaining: Int64 = 0
    private var count: Int64 = 0
    var hasMore: Bool { count > 0 }

    mutating func begin(points: Int64) {
        let increment = points / 10
        // Offset an unfinished step on reversal, but never keep moving the old way.
        if remaining.signum() != increment.signum() && abs(remaining) >= abs(increment) {
            remaining = 0
        }
        remaining += increment
        count = min(4, abs(remaining))
    }

    mutating func take() -> Int64 {
        guard hasMore else { return 0 }
        let step = remaining.signum() * ((abs(remaining) + count - 1) / count)
        remaining -= step
        count -= 1
        return step * 10
    }
}

class ScrollCore: ScrollActionPort {

    // 单例
    static let shared = ScrollCore()
    
    // 执行状态
    var isActive = false
    // 热键数据
    private static let dashMultiplier = 5.0
    var dashScroll = false
    var dashAmplification = 1.0
    var toggleScroll = false {
        didSet { ScrollPoster.shared.updateShifting(enable: toggleScroll) }
    }
    var blockSmooth = false
    // 非修饰键热键的按下状态跟踪
    var dashKeyHeld = false
    var toggleKeyHeld = false
    var blockKeyHeld = false
    private var mosDashActionCount = 0
    private var mosToggleActionCount = 0
    private var mosBlockActionCount = 0
    // 例外应用数据
    var application: Application?
    private var heldWheelKeys = HeldWheelKeys()
    private var retainsTrackpadIdentity = false
    private lazy var observeTrackpadIdentityOptions: Void = {
        Options.shared.observe([.scroll, .application]) { [weak self] _ in
            self?.syncTrackpadIdentity()
        }
    }()
    // 拦截层
    var scrollEventInterceptor: Interceptor?
    var hotkeyEventInterceptor: Interceptor?
    var mouseEventInterceptor: Interceptor?
    // 拦截掩码
    let scrollEventMask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
    let hotkeyEventMask: CGEventMask = {
        let flagsChanged = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let keyDown = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let keyUp = CGEventMask(1 << CGEventType.keyUp.rawValue)
        let otherMouseDown = CGEventMask(1 << CGEventType.otherMouseDown.rawValue)
        let otherMouseUp = CGEventMask(1 << CGEventType.otherMouseUp.rawValue)
        return flagsChanged | keyDown | keyUp | otherMouseDown | otherMouseUp
    }()
    let mouseLeftEventMask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
    
    // MARK: - 滚动事件处理
    let scrollEventCallBack: CGEventTapCallBack = { (proxy, type, event, refcon) in
        _ = refcon
        // Tap 被系统禁用或重启边界时，强制清理 poster 上下文并失效历史异步帧
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            ScrollCore.shared.cancelWPSZoom()
            ScrollPoster.shared.stop(.TrackingEnd)
            return Unmanaged.passUnretained(event)
        }
        if type != .scrollWheel {
            return Unmanaged.passUnretained(event)
        }
        // 跳过 Mos 自己合成的平滑事件，避免重复进入平滑管线
        if AtlasEventGate.isSynthetic(event) {
            return Unmanaged.passUnretained(event)
        }
        // 适配器已在 session 层处理过该事件 (放行的未平滑轴); 未激活适配器时只读取一个布尔值
        if ScrollAdapterCenter.shared.screenStandardScroll(event) {
            return Unmanaged.passUnretained(event)
        }
        return ScrollCore.shared.handleScroll(event, route: .standard)
    }

    /// 鼠标滚轮的翻转与平滑决策。返回 nil 表示原始事件已被平滑管线接管
    func handleScroll(_ event: CGEvent, route: ScrollRoute) -> Unmanaged<CGEvent>? {
        let inputRoute = AtlasEventGate.inputRoute(event)
        guard inputRoute != .native else {
            cancelWPSZoom()
            ScrollPoster.shared.stop(.TrackingEnd)
            return Unmanaged.passUnretained(event)
        }
        if ScrollMonitorTrace.isRecording {
            ScrollMonitorTrace.shared.recordCapture(event, route: route)
        }
        // 滚动事件
        let scrollEvent = ScrollEvent(with: event)
        var hasVerticalDelta = scrollEvent.Y.valid && scrollEvent.Y.usableValue != 0.0
        var hasHorizontalDelta = scrollEvent.X.valid && scrollEvent.X.usableValue != 0.0
        if inputRoute == .enhanced, hasVerticalDelta || hasHorizontalDelta {
            // 只有真实滚动才会取消 tap replay, 同时触发丢失 mouseUp 的轻量兜底释放。
            InputProcessor.shared.markMosScrollActionSessionsUsedForScroll()
            InputProcessor.shared.releaseMosScrollMouseSessionsIfPhysicalButtonsAreUp()
        }
        // 不处理触控板
        // 无法区分黑苹果, 因为黑苹果的触控板驱动直接模拟鼠标输入
        // 无法区分 Magic Mouse, 因为其滚动特征与内置的 Trackpad 一致
        if scrollEvent.isTrackpad() {
            cancelWPSZoom()
            return Unmanaged.passUnretained(event)
        }
        // 当事件来自远程桌面，且其发送的事件 isContinuous=1.0，此时跳过本地平滑
        if ScrollUtils.shared.isRemoteSmoothedEvent(event) {
            cancelWPSZoom()
            return Unmanaged.passUnretained(event)
        }
        // 当鼠标输入, 根据需要执行翻转方向/平滑滚动
        // 获取事件目标: session 层事件的目标 pid 为前台应用, 适配器路由直接使用适配器给出的应用
        let targetRunningApplication: NSRunningApplication?
        let adapterSink: ScrollOutputSink?
        switch route {
        case .standard:
            targetRunningApplication = ScrollUtils.shared.getRunningApplication(from: event)
            adapterSink = nil
        case .adapter(let adapterRoute):
            targetRunningApplication = adapterRoute.application
            adapterSink = adapterRoute.sink
        }
        // 获取列表中应用程序的列外设置信息
        ScrollCore.shared.application = ScrollUtils.shared.getTargetApplication(from: targetRunningApplication)
        // The selected device and wheel target can both change while a key is down.
        // Resolve physical modifiers on the incoming wheel before WPS adapts its flags.
        updateWheelKeys(flags: event.flags)
        // Kumo's lists share the wheel filter, never wheel-to-action bindings.
        if inputRoute == .enhanced, application != nil || !Options.shared.application.allowlist,
           AtlasWheelDirection.consume(scrollEvent, in: AtlasWheelDirection.effectiveGroup(for: application),
                                       scrollRoleHeld: dashScroll || toggleScroll || blockSmooth) {
            hasVerticalDelta = scrollEvent.Y.usableValue != 0
            hasHorizontalDelta = scrollEvent.X.usableValue != 0
            if !hasVerticalDelta && !hasHorizontalDelta {
                cancelWPSZoom()
                if let target = targetRunningApplication {
                    ScrollPoster.shared.stopBeforeDirectWheel(targetPID: target.processIdentifier)
                }
                return nil
            }
        }
        // 平滑/翻转
        var enableSmooth = false,
            enableSmoothVertical = false,
            enableSmoothHorizontal = false,
            enableReverseVertical = false,
            enableReverseHorizontal = false
        var step = Options.shared.scroll.step,
            speed = Options.shared.scroll.speed,
            duration = Options.shared.scroll.durationTransition
        if let targetApplication = ScrollCore.shared.application {
            enableSmooth = targetApplication.isSmooth(ScrollCore.shared.blockSmooth)
            enableSmoothVertical = targetApplication.isSmoothVertical(ScrollCore.shared.blockSmooth)
            enableSmoothHorizontal = targetApplication.isSmoothHorizontal(ScrollCore.shared.blockSmooth)
            enableReverseVertical = targetApplication.isReverseVertical()
            enableReverseHorizontal = targetApplication.isReverseHorizontal()
            step = targetApplication.getStep()
            speed = targetApplication.getSpeed()
            duration = targetApplication.getDuration()
        } else if !Options.shared.application.allowlist {
            enableSmooth = Options.shared.scroll.smooth && !ScrollCore.shared.blockSmooth
            enableSmoothVertical = enableSmooth && Options.shared.scroll.smoothVertical
            enableSmoothHorizontal = enableSmooth && Options.shared.scroll.smoothHorizontal
            let allowReverse = Options.shared.scroll.reverse
            enableReverseVertical = allowReverse && Options.shared.scroll.reverseVertical
            enableReverseHorizontal = allowReverse && Options.shared.scroll.reverseHorizontal
        }
        // Launchpad 激活则强制屏蔽平滑
        if ScrollUtils.shared.getLaunchpadActivity(withRunningApplication: targetRunningApplication) {
            enableSmooth = false
            enableSmoothVertical = false
            enableSmoothHorizontal = false
        }
        let willShiftVerticalToHorizontal = ScrollCore.shared.toggleScroll && hasVerticalDelta && !hasHorizontalDelta
        let verticalReversePreference = willShiftVerticalToHorizontal ? enableReverseHorizontal : enableReverseVertical
        let reversedVertical = hasVerticalDelta && verticalReversePreference
        let reversedHorizontal = hasHorizontalDelta && enableReverseHorizontal
        if reversedVertical {
            ScrollEvent.reverseY(scrollEvent)
        }
        if reversedHorizontal {
            ScrollEvent.reverseX(scrollEvent)
        }

        let verticalPreference = willShiftVerticalToHorizontal ? enableSmoothHorizontal : enableSmoothVertical
        var shouldSmoothVertical = hasVerticalDelta && verticalPreference
        var shouldSmoothHorizontal = hasHorizontalDelta && enableSmoothHorizontal

        if !enableSmooth {
            shouldSmoothVertical = false
            shouldSmoothHorizontal = false
        }

        var amplification = ScrollCore.shared.dashAmplification
        if hasVerticalDelta, !hasHorizontalDelta, adapterSink == nil,
           !event.flags.intersection([.maskControl, .maskCommand, .maskAlternate]).isEmpty,
           let target = targetRunningApplication, AtlasEventGate.wpsCompatibility, target.bundleIdentifier == Self.wpsBundleID {
            if shouldSmoothVertical, !ScrollCore.shared.toggleScroll, !ScrollCore.shared.dashScroll,
               prepareWPSZoom(scrollEvent, bundleIdentifier: target.bundleIdentifier) {
                ScrollPoster.shared.stopBeforeDirectWheel(targetPID: target.processIdentifier)
                // WPS may ignore synthetic magnify gestures even if AppKit decodes
                // them. Always pass the physical Control wheel as the first step.
                startWPSZoom(event, target: target)
                return Unmanaged.passUnretained(event)
            }
            // Use this wheel's target; Command may have been pressed in another app.
            let settings = ScrollCore.shared.application
            if settings != nil || !Options.shared.application.allowlist,
               ScrollUtils.shared.optionsBlockKey(application: settings)?.modifierMask == .maskCommand,
               Self.consumeWPSCommand(scrollEvent) {
                cancelWPSZoom()
                ScrollPoster.shared.stopBeforeDirectWheel(targetPID: target.processIdentifier)
                return Unmanaged.passUnretained(event)
            }
            // Read the binding for this wheel's target even if Option went down
            // over another app. WPS must see a plain, already accelerated wheel.
            if shouldSmoothVertical, !ScrollCore.shared.toggleScroll,
               Self.isDiscreteWheel(scrollEvent, modifier: .maskAlternate),
               ScrollUtils.shared.optionsDashKey(application: settings)?.modifierMask == .maskAlternate {
                amplification = Self.dashMultiplier
                event.flags.remove(.maskAlternate)
            }
        }
        cancelWPSZoom()

        var smoothedY = 0.0
        var smoothedX = 0.0

        if shouldSmoothVertical {
            if scrollEvent.Y.usableValue.magnitude < step {
                ScrollEvent.normalizeY(scrollEvent, step)
            }
            smoothedY = scrollEvent.Y.usableValue
        }
        if shouldSmoothHorizontal {
            if scrollEvent.X.usableValue.magnitude < step {
                ScrollEvent.normalizeX(scrollEvent, step)
            }
            smoothedX = scrollEvent.X.usableValue
        }

        let needVerticalPassthrough = hasVerticalDelta && !shouldSmoothVertical
        let needHorizontalPassthrough = hasHorizontalDelta && !shouldSmoothHorizontal
        let needsPassthrough = needVerticalPassthrough || needHorizontalPassthrough
        let shouldSmoothAny = (smoothedY != 0.0) || (smoothedX != 0.0)

        if shouldSmoothAny {
            let shiftTarget = ScrollCore.shared.toggleScroll && adapterSink == nil && hasVerticalDelta != hasHorizontalDelta
                ? targetRunningApplication?.bundleIdentifier : nil
            ScrollPoster.shared.update(
                event: event,
                duration: duration,
                y: smoothedY,
                x: smoothedX,
                speed: speed,
                amplification: amplification,
                route: adapterSink.map { .adapter($0) } ?? .process,
                targetPID: targetRunningApplication?.processIdentifier,
                shiftTarget: shiftTarget
            ).tryStart()
        }

        if needsPassthrough {
            if shouldSmoothVertical {
                ScrollEvent.clearY(scrollEvent)
            }
            if shouldSmoothHorizontal {
                ScrollEvent.clearX(scrollEvent)
            }
            if let sink = adapterSink {
                sink.preparePassthrough(event, reversedY: reversedVertical, reversedX: reversedHorizontal,
                                        clearedY: shouldSmoothVertical, clearedX: shouldSmoothHorizontal)
            }
            return Unmanaged.passUnretained(event)
        }

        if shouldSmoothAny && ScrollPoster.shared.isAvailable {
            return nil
        }
        if let sink = adapterSink {
            sink.preparePassthrough(event, reversedY: reversedVertical, reversedX: reversedHorizontal,
                                    clearedY: false, clearedX: false)
        }
        return Unmanaged.passUnretained(event)
    }
    
    private static let wpsBundleID = "com.kingsoft.wpsoffice.mac"

    private static func isDiscreteWheel(_ wheel: ScrollEvent, modifier: CGEventFlags) -> Bool {
        let event = wheel.event
        let modifiers: CGEventFlags = [.maskControl, .maskShift, .maskCommand, .maskAlternate, .maskSecondaryFn]
        return event.flags.intersection(modifiers) == modifier
            && event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0
            && event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0
            && event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
            && wheel.Y.usableValue != 0 && wheel.X.usableValue == 0
    }

    static func consumeWPSCommand(_ wheel: ScrollEvent) -> Bool {
        guard isDiscreteWheel(wheel, modifier: .maskCommand) else { return false }
        // WPS ignores Command-wheel. Consume only the modifier on this wheel,
        // leaving the physical key and the user's chosen scroll direction intact.
        wheel.event.flags.remove(.maskCommand)
        return true
    }

    private var lastWPSZoom: (time: UInt64, pid: Int64, positive: Bool)?
    private var zoomSteps = WPSZoomSteps()
    private var zoomTimer: Timer?

    func cancelPendingMotion() {
        cancelWPSZoom()
        ScrollPoster.shared.stop()
        heldWheelKeys = HeldWheelKeys()
        application = nil
        updateWheelKeys(flags: [])
    }

    private func cancelWPSZoom() {
        guard lastWPSZoom != nil else { return }
        zoomTimer?.invalidate()
        zoomTimer = nil
        zoomSteps = WPSZoomSteps()
        lastWPSZoom = nil
    }

    // Only the standard main-run-loop tap enters here. Pass the first step
    // through synchronously, then send up to three more to the same process.
    private func startWPSZoom(_ event: CGEvent, target: NSRunningApplication) {
        guard target.isActive, let template = event.copy() else {
            cancelWPSZoom() // Keep the original single-step zoom for background windows.
            return
        }
        zoomTimer?.invalidate()
        zoomTimer = nil
        zoomSteps.begin(points: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: zoomSteps.take())
        guard zoomSteps.hasMore else { return }
        let deadline = DispatchTime.now() + .milliseconds(240)
        let timer = Timer(timeInterval: 0.040, repeats: true) { [weak self] timer in
            guard let self = self, self.zoomTimer === timer else { timer.invalidate(); return }
            guard target.isActive, !target.isTerminated, DispatchTime.now() < deadline,
                  let frame = template.copy() else { self.cancelWPSZoom(); return }
            frame.timestamp = DispatchTime.now().uptimeNanoseconds
            frame.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: self.zoomSteps.take())
            ScrollUtils.shared.markSyntheticSmoothEvent(frame)
            frame.postToPid(target.processIdentifier)
            if !self.zoomSteps.hasMore {
                timer.invalidate()
                self.zoomTimer = nil
            }
        }
        zoomTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func prepareWPSZoom(_ wheel: ScrollEvent, bundleIdentifier: String?) -> Bool {
        guard AtlasEventGate.wpsCompatibility, bundleIdentifier == Self.wpsBundleID, Self.isDiscreteWheel(wheel, modifier: .maskControl) else { return false }
        let event = wheel.event
        let now = event.timestamp
        let pid = event.getIntegerValueField(.eventTargetUnixProcessID)
        let positive = wheel.Y.usableValue > 0
        // WPS uses ten continuous points per percentage point. Native zoom
        // jumps from 200% to 300%; keep individual steps bounded instead.
        var points = 200.0
        if let previous = lastWPSZoom, previous.pid == pid,
           now > previous.time, now - previous.time <= 150_000_000 {
            if previous.positive == positive { points = 250.0 }
        } else {
            cancelWPSZoom()
        }
        lastWPSZoom = (now, pid, positive)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: positive ? points : -points)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        return true
    }

    private func syncTrackpadIdentity() {
        guard #available(macOS 15.0, *) else { return }
        let options = Options.shared
        let applications = options.application.applications
        let shouldRetain = isActive && (
            (options.scroll.smooth && options.scroll.smoothSimTrackpad)
            || (0..<applications.count).contains { index in
                guard let app = applications.get(by: index), !app.inherit else { return false }
                return app.scroll.smooth && app.scroll.smoothSimTrackpad
            }
        )
        guard shouldRetain != retainsTrackpadIdentity else { return }
        retainsTrackpadIdentity = shouldRetain
        let identity = VirtualTrackpadIdentity.shared
        if shouldRetain {
            identity.retain()
        } else {
            ScrollPoster.shared.endTrackpadSenderSession()
            ScrollDispatchContext.shared.afterPendingAdapterOutput { identity.release() }
        }
    }

    func handleMosScrollAction(role: ScrollRole, isDown: Bool) {
        assertMainThread()
        switch role {
        case .dash:
            mosDashActionCount = updatedActionCount(mosDashActionCount, isDown: isDown)
            refreshDashState()
        case .toggle:
            mosToggleActionCount = updatedActionCount(mosToggleActionCount, isDown: isDown)
            refreshToggleState()
        case .block:
            mosBlockActionCount = updatedActionCount(mosBlockActionCount, isDown: isDown)
            refreshBlockState()
        }
    }

    private func updatedActionCount(_ count: Int, isDown: Bool) -> Int {
        if isDown {
            return count + 1
        }
        return max(0, count - 1)
    }

    private func refreshDashState() {
        dashScroll = dashKeyHeld || mosDashActionCount > 0
        dashAmplification = dashScroll ? Self.dashMultiplier : 1.0
    }

    private func refreshToggleState() {
        let next = toggleKeyHeld || mosToggleActionCount > 0
        if toggleScroll != next { toggleScroll = next }
    }

    private func refreshBlockState() {
        blockSmooth = blockKeyHeld || mosBlockActionCount > 0
    }

    /// Track only configured non-modifier triggers. Release is by trigger,
    /// independent of the current target and profile. Modifiers are taken
    /// directly from each wheel's CGEvent, including left/right key variants.
    struct HeldWheelKeys {
        private var held: [ScrollHotkey] = []

        mutating func press(_ key: ScrollHotkey, in options: OPTIONS_SCROLL_DEFAULT) -> Bool {
            guard !key.isModifierKey, key == options.dash || key == options.toggle || key == options.block else {
                return false
            }
            if !held.contains(key) { held.append(key) }
            return true
        }

        mutating func release(_ key: ScrollHotkey) -> Bool {
            guard let index = held.firstIndex(of: key) else { return false }
            held.remove(at: index)
            return true
        }

        func isHeld(_ key: ScrollHotkey?, flags: CGEventFlags) -> Bool {
            guard let key else { return false }
            return key.isModifierKey ? flags.contains(key.modifierMask) : held.contains(key)
        }
    }

    private var wheelOptions: OPTIONS_SCROLL_DEFAULT {
        application?.resolvedScrollOptions() ?? Options.shared.scroll
    }

    private func updateWheelKeys(flags: CGEventFlags) {
        let options = wheelOptions
        dashKeyHeld = heldWheelKeys.isHeld(options.dash, flags: flags)
        toggleKeyHeld = heldWheelKeys.isHeld(options.toggle, flags: flags)
        blockKeyHeld = heldWheelKeys.isHeld(options.block, flags: flags)
        refreshDashState()
        refreshToggleState()
        refreshBlockState()
    }

    @discardableResult
    func handleScrollHotkey(code: UInt16, isDown: Bool) -> Bool {
        assertMainThread()
        let key = ScrollHotkey(type: .mouse, code: code)
        let matched: Bool
        if isDown {
            application = ScrollUtils.shared.getTargetApplication(from: NSWorkspace.shared.frontmostApplication)
            matched = heldWheelKeys.press(key, in: wheelOptions)
        } else {
            matched = heldWheelKeys.release(key)
        }
        if matched { updateWheelKeys(flags: CGEventSource.flagsState(.combinedSessionState)) }
        return matched
    }

    // MARK: - 热键事件处理 (CGEventTap)
    let hotkeyEventCallBack: CGEventTapCallBack = { (_, type, event, _) in
        let core = ScrollCore.shared
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            core.heldWheelKeys = HeldWheelKeys()
            core.updateWheelKeys(flags: [])
            return Unmanaged.passUnretained(event)
        }
        guard !AtlasEventGate.isSynthetic(event) else {
            return Unmanaged.passUnretained(event)
        }
        if event.isKeyDown {
            guard AtlasEventGate.shouldProcess(event),
                  !core.shouldDeferToMosScrollButtonBinding(event) else {
                return Unmanaged.passUnretained(event)
            }
        }
        if type != .flagsChanged {
            let key = ScrollHotkey(from: event)
            if event.isKeyDown {
                let utils = ScrollUtils.shared
                if Options.shared.application.applications.count > 0 {
                    let target = utils.getRunningApplication(from: event) ?? NSWorkspace.shared.frontmostApplication
                    core.application = utils.getTargetApplication(from: target)
                } else {
                    core.application = nil
                }
                let options = core.wheelOptions
                guard core.heldWheelKeys.press(key, in: options) else { return Unmanaged.passUnretained(event) }
            } else if !core.heldWheelKeys.release(key) {
                return Unmanaged.passUnretained(event)
            }
        }
        core.updateWheelKeys(flags: event.flags)
        return Unmanaged.passUnretained(event)
    }

    private func shouldDeferToMosScrollButtonBinding(_ event: CGEvent) -> Bool {
        let inputEvent = InputEvent(fromCGEvent: event)
        return ButtonUtils.shared.getBestMatchingBinding(
            for: inputEvent,
            where: { ShortcutExecutor.isMosScrollActionIdentifier($0.systemShortcutName) }
        ) != nil
    }
    
    // MARK: - 鼠标事件处理
    let mouseLeftEventCallBack: CGEventTapCallBack = { (proxy, type, event, refcon) in
        guard type == .leftMouseDown,
              !AtlasEventGate.isSynthetic(event),
              AtlasEventGate.shouldProcess(event) else { return Unmanaged.passUnretained(event) }
        // 如果点击左键则停止滚动
        ScrollCore.shared.cancelWPSZoom()
        ScrollPoster.shared.stop()
        return nil
    }
    
    // MARK: - 事件运行管理
    // 启动
    func enable(keyboard: Bool) {
        // Guard
        if isActive { return }
        isActive = true
        // 启动事件拦截层
        do {
            scrollEventInterceptor = try Interceptor(
                event: scrollEventMask,
                handleBy: scrollEventCallBack,
                listenOn: .cgAnnotatedSessionEventTap,
                placeAt: .tailAppendEventTap,
                for: .defaultTap, supervision: .engine
            )
            scrollEventInterceptor?.onRestart = {
                ScrollCore.shared.cancelWPSZoom()
                ScrollPoster.shared.stop(.TrackingEnd)
            }
            hotkeyEventInterceptor = try Interceptor(
                event: AtlasEventGate.eventMask(hotkeyEventMask, keyboard: keyboard),
                handleBy: hotkeyEventCallBack,
                listenOn: .cgAnnotatedSessionEventTap,
                placeAt: .tailAppendEventTap,
                for: .listenOnly, supervision: .engine
            )
            mouseEventInterceptor = try Interceptor(
                event: mouseLeftEventMask,
                handleBy: mouseLeftEventCallBack,
                listenOn: .cgAnnotatedSessionEventTap,
                placeAt: .tailAppendEventTap,
                for: .listenOnly, supervision: .engine
            )
            // 初始化滚动事件发送器
            ScrollPoster.shared.create()
            ScrollPoster.shared.startKeeper()
            _ = observeTrackpadIdentityOptions
            syncTrackpadIdentity()
            // 应用滚动适配器: 只在目标应用运行时创建 session 层 tap
            ScrollAdapterCenter.shared.start()
        } catch {
            disable()
            print("[ScrollCore] Create Interceptor failure: \(error)")
        }
    }
    // 停止
    func disable() {
        cancelWPSZoom()
        dashKeyHeld = false
        toggleKeyHeld = false
        blockKeyHeld = false
        heldWheelKeys = HeldWheelKeys()
        mosDashActionCount = 0
        mosToggleActionCount = 0
        mosBlockActionCount = 0
        application = nil
        refreshDashState()
        refreshToggleState()
        refreshBlockState()
        // Guard
        if !isActive {return}
        isActive = false
        // 停止滚动事件发送器
        ScrollPoster.shared.stop()
        ScrollPoster.shared.stopKeeper()
        syncTrackpadIdentity()
        // 停止截取事件
        ScrollAdapterCenter.shared.stop()
        scrollEventInterceptor?.stop()
        hotkeyEventInterceptor?.stop()
        mouseEventInterceptor?.stop()
        // 显式释放, 避免旧 tap 残留在对象图中
        scrollEventInterceptor = nil
        hotkeyEventInterceptor = nil
        mouseEventInterceptor = nil
    }
}
