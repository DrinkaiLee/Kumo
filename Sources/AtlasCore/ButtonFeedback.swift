import Foundation

/// Combines observations of the same physical edge. A claimed HID capability
/// is never evidence that a button has actually been reported.
package struct ButtonFeedback {
    package enum Source: Equatable { case window, hid, receiver }
    package typealias Edge = (String, Bool)
    package init() {}

    private struct Contact {
        let began: Double
        let source: Source
        var released: Double?
        var deadline: Double?
    }
    private var contacts = [String: Contact]()
    private var latest: String?
    private let minimumDisplay = 0.16
    private let duplicateWindow = 0.035

    package var visible: [String] { Array(contacts.keys) }
    package var needsTimer: Bool { contacts.values.contains { $0.deadline != nil } }

    package mutating func button(_ id: String, down: Bool, at now: Double, source: Source = .hid) -> [Edge] {
        let previous = contacts[id]
        if down {
            if let previous {
                // The same click may finish over HID before its AppKit down arrives.
                // A second down from the original producer is a new physical click.
                if previous.source != source, now - previous.began < duplicateWindow { return [] }
                if previous.released == nil && !(source == .window && previous.source == .window) {
                    if now - previous.began < 1.5 { return [] }
                }
            }
            contacts[id] = Contact(began: now, source: source)
            latest = id
            return previous == nil ? [(id, true)] : [(id, false), (id, true)]
        }
        guard var previous, previous.released == nil else { return [] }
        let deadline = previous.began + minimumDisplay
        if now < deadline {
            previous.released = now
            previous.deadline = deadline
            contacts[id] = previous
            return []
        }
        contacts.removeValue(forKey: id)
        return [(id, false)]
    }

    package mutating func pulse(_ id: String, at now: Double) -> [Edge] {
        if let contact = contacts[id], contact.released == nil, contact.source == .receiver {
            return []  // A tilt can emit a stream of pan deltas until the switch is released.
        }
        let refresh = contacts[id] == nil || latest != id
        latest = id
        contacts[id] = Contact(began: now, source: .hid, released: now, deadline: now + minimumDisplay)
        return refresh ? [(id, true)] : []
    }

    package mutating func expire(at now: Double) -> [String] {
        let due = contacts.compactMap { key, value in (value.deadline ?? .infinity) <= now ? key : nil }
        for key in due { contacts.removeValue(forKey: key) }
        return due
    }
}
