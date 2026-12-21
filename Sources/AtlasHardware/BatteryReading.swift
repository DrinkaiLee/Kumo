import Foundation

/// HID++ 0x1004 and 0x1000 report different units and charge states.
package struct BatteryReading: Equatable {
    package enum Level: Equatable {
        case percent(Int), estimate(Int, steps: Int)
        case critical, low, good, full, unknown
    }
    package enum State: Equatable { case discharging, charging, complete, fault }
    package let level: Level
    package let state: State

    var refreshSeconds: Int { state == .charging ? 20 : 60 }
}

enum BatteryFeature: UInt8, CaseIterable {
    case unified = 0x04
    case legacy = 0x00

    var capabilitiesFunction: UInt8 { self == .unified ? 0 : 1 }
    var statusFunction: UInt8 { self == .unified ? 1 : 0 }

    func decode(capabilities: [UInt8], status: [UInt8]?) -> BatteryReading? {
        guard capabilities.count >= 2, let status, status.count >= 3 else { return nil }
        let state: BatteryReading.State
        switch status[2] {
        case 0: state = .discharging
        case 1, 2: state = .charging
        case 3: state = .complete
        case 4: state = self == .legacy ? .charging : .fault
        case 5...7 where self == .legacy: state = .fault
        default: return nil
        }
        let level: BatteryReading.Level
        let capacity = Int(status[0])
        if state == .fault {
            level = .unknown
        } else if state == .complete {
            level = .full
        } else if self == .unified && capabilities[1] & 2 == 0 {
            // On level-only devices the first status byte has no percentage meaning.
            switch status[1] & capabilities[0] & 0x0F {
            case 8...15: level = .full
            case 4...7: level = .good
            case 2...3: level = .low
            case 1: level = .critical
            default:
                guard state == .charging else { return nil }
                level = .unknown
            }
        } else if self == .legacy && state == .charging && capacity == 0 {
            level = .unknown
        } else {
            guard capacity <= 100 else { return nil }
            if self == .legacy && (capabilities[0] < 10 || capabilities[1] & 2 == 0) {
                level = .estimate(capacity, steps: Int(capabilities[0]))
            } else {
                level = .percent(capacity)
            }
        }
        return BatteryReading(level: level, state: state)
    }
}
