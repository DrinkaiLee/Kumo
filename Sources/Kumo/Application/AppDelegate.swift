import AppKit
import AtlasHardware
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private let state = AtlasState()
    private let options = LaunchOptions(arguments: CommandLine.arguments)
    private var terminating = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        let work = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 840)
        let w = Double(options.value("--width") ?? "") ?? min(1224.0, work.width - 40)
        let h = Double(options.value("--height") ?? "") ?? min(786.0, work.height - 34)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: max(990, w), height: max(674, h)),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        window.title = "Kumo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .windowBackgroundColor
        // Override just this offscreen window when checking both appearances.
        if options.output != nil {
            switch options.value("--appearance") {
            case "light": window.appearance = NSAppearance(named: .aqua)
            case "dark": window.appearance = NSAppearance(named: .darkAqua)
            default: break
            }
        }
        window.toolbar = NSToolbar(identifier: "MouseAtlas.Title")
        window.toolbar?.showsBaselineSeparator = false
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 990, height: 674)
        let host = NSHostingView(rootView: AtlasWindow(s: state)
            .environment(\.staticRendering, options.output != nil))
        // The content already includes the transparent titlebar.
        host.sizingOptions = []
        window.contentView = host
        window.acceptsMouseMovedEvents = true
        window.center()
        if options.output != nil {
            options.render(in: window, state: state)
            return
        }
        state.input.showSettings = { [weak self] in self?.settings() }
        state.input.showWindow = { [weak self] in self?.showWindow() }
        addMenus()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        state.onCatalogChange = { [weak self] in self?.refreshModels() }
        state.begin()
        refreshModels()
    }
    private func showWindow() {
        guard !terminating else { return }
        // Restore the Dock and the main menu before bringing the window forward.
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        state.input.setMainWindowClosed(false)
        state.setWindowVisible(!window.isMiniaturized)
        state.setForeground(NSApp.isActive)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidBecomeActive(_ notification: Notification) {
        guard options.output == nil, window?.isVisible == true, !window.isMiniaturized, !terminating else { return }
        state.setWindowVisible(true)
        state.setForeground(true)
    }
    func applicationDidResignActive(_ notification: Notification) {
        if options.output == nil { state.setForeground(false) }
    }
    func applicationDidHide(_ notification: Notification) { state.setWindowVisible(false) }
    func applicationDidUnhide(_ notification: Notification) {
        if window?.isVisible == true && !window.isMiniaturized { state.setWindowVisible(true) }
    }
    func windowDidMiniaturize(_ notification: Notification) { state.setWindowVisible(false) }
    func windowDidDeminiaturize(_ notification: Notification) {
        state.setForeground(NSApp.isActive)
        state.setWindowVisible(true)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard options.output == nil else { return .terminateNow }
        terminating = true
        PermissionHelper.shared.close()
        state.end()
        LightspeedSession.afterStops { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) { if !terminating { state.end() } }
    func windowWillClose(_ notification: Notification) {
        guard !terminating, options.output == nil, notification.object as? NSWindow === window else { return }
        state.setWindowVisible(false)
        state.stopTesting()
        state.input.closeEditor()
        PermissionHelper.shared.close()
        // Make the menu available before removing the Dock entry. Minimize,
        // Hide and closing a secondary window do not enter this mode.
        state.input.setMainWindowClosed(true)
        NSApp.setActivationPolicy(.accessory)
    }
    @objc func settings() {
        showWindow()
        state.stopTesting()
        state.tab = .preferences
    }
    @objc func reset() {
        state.setView(.iso)
        state.selected = nil
    }
    @objc func scan() { state.refresh() }
    @objc func toggleTags() { state.labels.toggle() }
    @objc func stopTest() {
        state.stopTesting()
        state.selected = nil
    }
    private let devices = NSMenu(title: "机型")
    @objc func modelChange(_ sender: NSMenuItem) {
        showWindow()
        state.showModel(sender.representedObject as? String)
    }
    @objc func importMouse() {
        showWindow()
        state.importMouse()
    }
    @objc func exportMouse(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { state.exportMouse(id) }
    }
    private func refreshModels() {
        devices.removeAllItems()
        devices.addItem(withTitle: "跟随当前设备", action: #selector(modelChange), keyEquivalent: "").target = self
        devices.addItem(.separator())
        let export = NSMenu(title: "导出机型")
        for model in state.library.models {
            let row = devices.addItem(withTitle: model.name, action: #selector(modelChange), keyEquivalent: "")
            row.target = self
            row.representedObject = model.id
            let save = export.addItem(withTitle: model.name, action: #selector(exportMouse), keyEquivalent: "")
            save.target = self
            save.representedObject = model.id
        }
        devices.addItem(.separator())
        devices.addItem(withTitle: "导入机型…", action: #selector(importMouse), keyEquivalent: "o").target = self
        devices.addItem(withTitle: "导出机型", action: nil, keyEquivalent: "").submenu = export
    }
    @objc func viewChange(_ sender: NSMenuItem) { state.setView(Pose.allCases[sender.tag]) }
    private func addMenus() {
        let bar = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = NSMenuItem()
            bar.addItem(item)
            let submenu = NSMenu(title: name)
            item.submenu = submenu
            return submenu
        }
        let app = menu("Kumo")
        app.addItem(withTitle: "设置…", action: #selector(settings), keyEquivalent: ",").target = self
        app.addItem(
            withTitle: "关于 Kumo", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 Kumo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 Kumo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = menu("编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let view = menu("视图")
        view.addItem(withTitle: "重新检测鼠标", action: #selector(scan), keyEquivalent: "r").target = self
        view.addItem(withTitle: "复位视角", action: #selector(reset), keyEquivalent: "0").target = self
        view.addItem(withTitle: "切换标注", action: #selector(toggleTags), keyEquivalent: "l").target = self
        let esc = view.addItem(withTitle: "退出测试或取消选择", action: #selector(stopTest), keyEquivalent: "\u{1b}")
        esc.target = self
        esc.keyEquivalentModifierMask = []
        view.addItem(.separator())
        for (idx, p) in Pose.allCases.enumerated() {
            let row = view.addItem(
                withTitle: p.rawValue, action: #selector(viewChange(_:)), keyEquivalent: String(idx + 1))
            row.target = self
            row.tag = idx
        }
        let item = NSMenuItem()
        bar.addItem(item)
        item.submenu = devices
        let win = menu("窗口")
        NSApp.windowsMenu = win
        win.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }
}
