import AppKit

/// The drawing is a monochrome alpha mask. AppKit chooses the foreground for
/// the menu bar, including the highlighted state and display scale changes.
private enum MenuGlyph: CaseIterable {
    case active, paused, authorization

    func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: true) { _ in
            NSColor.black.set()
            // Leave the bezel open behind the mouse. This keeps both shapes
            // legible without painting a white gap into the template mask.
            let bezel = NSBezierPath()
            bezel.lineCapStyle = .round
            bezel.lineWidth = 1.45
            bezel.move(to: NSPoint(x: 8, y: 13.4))
            bezel.line(to: NSPoint(x: 3.1, y: 13.4))
            bezel.curve(to: NSPoint(x: 1, y: 11.3),
                        controlPoint1: NSPoint(x: 1.7, y: 13.4), controlPoint2: NSPoint(x: 1, y: 12.7))
            bezel.line(to: NSPoint(x: 1, y: 4.7))
            bezel.curve(to: NSPoint(x: 3.1, y: 2.6),
                        controlPoint1: NSPoint(x: 1, y: 3.3), controlPoint2: NSPoint(x: 1.7, y: 2.6))
            bezel.line(to: NSPoint(x: 11.8, y: 2.6))
            bezel.curve(to: NSPoint(x: 13.9, y: 4.1),
                        controlPoint1: NSPoint(x: 13, y: 2.6), controlPoint2: NSPoint(x: 13.6, y: 3))
            bezel.stroke()

            func mark(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
                let radius = min(w, h) / 2
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                             xRadius: radius, yRadius: radius).fill()
            }
            switch self {
            case .active:
                for x: CGFloat in [3.3, 6.2, 9.1] { mark(x, 5.55, 1.65, 1.65) }
                mark(3.3, 9.15, 5.05, 1.55)
            case .paused:
                mark(3.9, 5.3, 1.65, 5.5)
                mark(7.1, 5.3, 1.65, 5.5)
            case .authorization:
                mark(5.45, 4.75, 1.75, 3.9)
                mark(5.45, 9.55, 1.75, 1.75)
            }
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: 14, yBy: 11.35)
            transform.rotate(byDegrees: 14)
            transform.concat()
            let mouse = NSBezierPath(roundedRect: NSRect(x: -3.3, y: -5.05, width: 6.6, height: 10.1),
                                     xRadius: 3.3, yRadius: 3.3)
            mouse.lineWidth = 1.48
            mouse.stroke()
            mark(-0.73, -2.8, 1.46, 2.8)
            NSGraphicsContext.restoreGraphicsState()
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
        let state: MenuGlyph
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
        let state: MenuGlyph = requiresAuthorization ? .authorization : (enabled ? .active : .paused)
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
            device.image = MenuGlyph.active.image()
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
