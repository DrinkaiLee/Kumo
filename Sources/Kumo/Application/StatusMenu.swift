import AppKit

/// The drawing is a monochrome alpha mask. AppKit chooses the foreground for
/// the menu bar, including the highlighted state and display scale changes.
private enum MenuMouse: CaseIterable {
    case active, paused, authorization

    func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            // A slightly wider palm rest distinguishes the body from a capsule.
            let shell = NSBezierPath()
            shell.move(to: NSPoint(x: 9, y: 1.25))
            shell.curve(
                to: NSPoint(x: 14.55, y: 6.25),
                controlPoint1: NSPoint(x: 12.35, y: 1.25),
                controlPoint2: NSPoint(x: 14.3, y: 3.1))
            shell.line(to: NSPoint(x: 14.95, y: 10.7))
            shell.curve(
                to: NSPoint(x: 9, y: 16.75),
                controlPoint1: NSPoint(x: 15.25, y: 14.55),
                controlPoint2: NSPoint(x: 12.9, y: 16.75))
            shell.curve(
                to: NSPoint(x: 3.05, y: 10.7),
                controlPoint1: NSPoint(x: 5.1, y: 16.75),
                controlPoint2: NSPoint(x: 2.75, y: 14.55))
            shell.line(to: NSPoint(x: 3.45, y: 6.25))
            shell.curve(
                to: NSPoint(x: 9, y: 1.25),
                controlPoint1: NSPoint(x: 3.7, y: 3.1),
                controlPoint2: NSPoint(x: 5.65, y: 1.25))
            shell.close()
            shell.lineWidth = 1.5
            shell.stroke()

            let buttons = NSBezierPath()
            buttons.move(to: NSPoint(x: 3.35, y: 8))
            buttons.curve(
                to: NSPoint(x: 14.65, y: 8),
                controlPoint1: NSPoint(x: 6.6, y: 9.1),
                controlPoint2: NSPoint(x: 11.4, y: 9.1))
            buttons.move(to: NSPoint(x: 9, y: 1.75))
            buttons.line(to: NSPoint(x: 9, y: 8.8))
            buttons.lineWidth = 1.05
            buttons.stroke()

            func mark(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
                let rect = NSRect(x: x, y: y, width: w, height: h)
                NSBezierPath(roundedRect: rect, xRadius: w / 2, yRadius: w / 2).fill()
            }
            mark(7.75, 3.65, 2.5, 3.8)
            switch self {
            case .active:
                break
            case .paused:
                mark(6.75, 10.7, 1.55, 3.8)
                mark(9.7, 10.7, 1.55, 3.8)
            case .authorization:
                mark(8.2, 10.1, 1.6, 2.6)
                mark(8.2, 13.55, 1.6, 1.6)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Kumo"
        return image
    }
}

/// Main-thread owner of a single system status item. Visibility follows the
/// main window and user preference. Other state changes update it in place.
final class StatusMenu: NSObject {
    var onShow: (() -> Void)?
    var onSettings: (() -> Void)?
    var onToggle: (() -> Void)?
    var onMonitor: (() -> Void)?
    var requiresAuthorization = false

    private var item: NSStatusItem?
    private var last: Presentation?
    private lazy var rows = Rows(owner: self)

    private struct Presentation: Equatable {
        let state: MenuMouse
        let title: String
        let detail: String
        let actionTitle: String
        let actionEnabled: Bool

        var description: String {
            ["Kumo", title, detail].filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    func update(
        visible: Bool, enabled: Bool, title: String, detail: String,
        actionTitle: String, actionEnabled: Bool
    ) {
        guard visible else {
            if item?.isVisible == true { item?.isVisible = false }
            return
        }
        let state: MenuMouse = requiresAuthorization ? .authorization : (enabled ? .active : .paused)
        let next = Presentation(
            state: state, title: title, detail: detail,
            actionTitle: actionTitle, actionEnabled: actionEnabled)
        if item == nil {
            let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            status.autosaveName = "MouseAtlas.StatusMenu"
            status.button?.imagePosition = .imageOnly
            status.button?.imageScaling = .scaleNone
            status.button?.setAccessibilityLabel("Kumo")
            status.menu = rows.menu
            item = status
        }
        guard let item else { return }
        if last != next {
            if last?.state != state { item.button?.image = state.image() }
            item.button?.toolTip = next.description
            item.button?.setAccessibilityHelp(next.description)
            rows.apply(next)
            last = next
        }
        if !item.isVisible { item.isVisible = true }
    }

    func remove() {
        guard let item else { return }
        item.menu = nil
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
        last = nil
    }

    @objc private func show() { onShow?() }
    @objc private func settings() { onSettings?() }
    @objc private func toggle() {
        if last?.actionEnabled == true { onToggle?() }
    }
    @objc private func monitor() {
        if last?.state == .active { onMonitor?() }
    }

    private struct Rows {
        let menu: NSMenu
        let status: NSMenuItem
        let device: NSMenuItem
        let toggle: NSMenuItem
        let monitor: NSMenuItem

        init(owner: StatusMenu) {
            let menu = NSMenu(title: "Kumo")
            menu.autoenablesItems = false
            menu.minimumWidth = 205
            func add(
                _ title: String, _ action: Selector?, _ icon: String? = nil,
                key: String = ""
            ) -> NSMenuItem {
                let row = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
                row.target = owner
                row.isEnabled = action != nil
                if let icon { row.image = Self.symbol(icon) }
                return row
            }
            status = add("", nil)
            device = add("", nil)
            device.image = MenuMouse.active.image()
            menu.addItem(.separator())
            _ = add("打开 Kumo", #selector(StatusMenu.show), "macwindow")
            toggle = add("", #selector(StatusMenu.toggle))
            monitor = add("滚动监视器", #selector(StatusMenu.monitor), "waveform.path.ecg")
            _ = add("设置…", #selector(StatusMenu.settings), "gearshape", key: ",")
            menu.addItem(.separator())
            let quit = add("退出 Kumo", #selector(NSApplication.terminate(_:)), "power", key: "q")
            quit.target = NSApp
            self.menu = menu
        }

        func apply(_ display: Presentation) {
            status.title = display.title
            device.title = display.detail
            device.isHidden = display.detail.isEmpty
            toggle.title = display.actionTitle
            toggle.isEnabled = display.actionEnabled
            monitor.isHidden = display.state != .active
            switch display.state {
            case .active:
                status.image = Self.symbol("checkmark.circle")
                toggle.image = Self.symbol("pause.fill")
            case .paused:
                status.image = Self.symbol("pause.circle")
                toggle.image = Self.symbol("play.fill")
            case .authorization:
                status.image = Self.symbol("exclamationmark.triangle")
                toggle.image = Self.symbol("lock.open")
            }
        }

        private static func symbol(_ name: String) -> NSImage? {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        }
    }
}
