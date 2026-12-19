//
//  Options.swift
//  Mos
//  配置参数
//  Created by Caldis on 2018/2/19.
//  Copyright © 2018年 Caldis. All rights reserved.
//

import Cocoa
// The host owns profile persistence. Keep only the runtime containers
// and synchronous invalidation callbacks used by the mouse engine.
enum OptionsGroup: CaseIterable {case scroll,buttons,application}

final class Options {
    static let shared=Options()
    private var observers:[(groups:Set<OptionsGroup>,handler:(OptionsGroup)->Void)]=[]

    // 滚动
    var scroll = OPTIONS_SCROLL_DEFAULT() {
        didSet { markChanged(.scroll) }
    }
    var scrollNormalizeTiming = false {
        didSet { if scrollNormalizeTiming != oldValue { markChanged(.scroll) } }
    }
    // 按钮绑定
    var buttons = OPTIONS_BUTTONS_DEFAULT() {
        didSet { markChanged(.buttons) }
    }
    // 应用
    var application = OPTIONS_APPLICATION_DEFAULT() {
        didSet { markChanged(.application) }
    }

    /// 订阅指定组的变更 (同步派发, 主线程)
    func observe(_ groups: Set<OptionsGroup>, handler: @escaping (OptionsGroup) -> Void) {
        observers.append((groups: groups, handler: handler))
    }

    /// 变更入口: 同步通知订阅者
    func markChanged(_ group: OptionsGroup) {
        assert(Thread.isMainThread, "Options.markChanged is main-thread-only")
        for observer in observers where observer.groups.contains(group) {
            observer.handler(group)
        }
    }

    /// 身份路由: scroll 容器被全局配置与 per-app (Application.scroll) 复用
    func markChanged(scrollContainer: OPTIONS_SCROLL_DEFAULT) {
        markChanged(scrollContainer === scroll ? .scroll : .application)
    }
    /// 身份路由: buttons 容器被全局配置与 per-app (Application.buttons) 复用
    func markChanged(buttonsContainer: OPTIONS_BUTTONS_DEFAULT) {
        markChanged(buttonsContainer === buttons ? .buttons : .application)
    }

}
