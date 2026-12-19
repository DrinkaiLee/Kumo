import AppKit

/// Owns macOS lifecycle subscriptions and the permission lease heartbeat.
/// Stop is idempotent, including when the application terminates during sleep.
final class SessionObserver {
    enum Signal { case tick, focus, display, sleep, wake }
    private var subscriptions: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?

    func start(receive: @escaping (Signal) -> Void) {
        stop()
        let nc = NSWorkspace.shared.notificationCenter
        func watch(_ name: Notification.Name, _ signal: Signal, center: NotificationCenter) {
            let item = center.addObserver(forName: name, object: nil, queue: .main) { _ in receive(signal) }
            subscriptions.append((center, item))
        }
        watch(NSWorkspace.didActivateApplicationNotification, .focus, center: nc)
        watch(NSWorkspace.didLaunchApplicationNotification, .tick, center: nc)
        watch(NSWorkspace.didTerminateApplicationNotification, .tick, center: nc)
        watch(NSWorkspace.willSleepNotification, .sleep, center: nc)
        watch(NSWorkspace.sessionDidResignActiveNotification, .sleep, center: nc)
        watch(NSWorkspace.didWakeNotification, .wake, center: nc)
        watch(NSWorkspace.sessionDidBecomeActiveNotification, .wake, center: nc)
        watch(NSApplication.didChangeScreenParametersNotification, .display, center: .default)
        let timer = Timer(timeInterval: 1, repeats: true) { _ in receive(.tick) }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        for (center, token) in subscriptions { center.removeObserver(token) }
        subscriptions.removeAll()
    }
    deinit { stop() }
}
