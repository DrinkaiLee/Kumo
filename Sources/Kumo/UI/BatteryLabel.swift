import AtlasHardware
import SwiftUI

extension BatteryReading {
    var caption: String {
        if state == .fault { return "充电异常" }
        if state == .complete { return "已充满" }
        switch level {
        case .percent(let n): return "\(n)%"
        case .estimate(let n, _): return "约 \(n)%"
        case .full: return "充足"
        case .good: return "正常"
        case .low: return "电量低"
        case .critical: return "电量极低"
        case .unknown: return "充电中"
        }
    }

    private var detail: String {
        if case .estimate(_, let steps) = level, steps > 0 {
            return "\(caption) · \(steps) 档估算"
        }
        return caption
    }

    var descriptionText: String {
        if state == .charging && level != .unknown { return detail + " · 充电中" }
        return detail
    }

    fileprivate var symbol: (String, Color) {
        switch state {
        case .charging: return ("battery.100.bolt", .green)
        case .complete: return ("battery.100", .green)
        case .fault: return ("exclamationmark.triangle", .orange)
        case .discharging: break
        }
        let bars: Int
        switch level {
        case .percent(let n), .estimate(let n, _):
            if n <= 10 { return ("battery.0", .red) }
            if n <= 20 { return ("battery.25", .orange) }
            bars = min(100, max(25, (n + 12) / 25 * 25))
        case .full: bars = 100
        case .good: bars = 50
        case .low: return ("battery.25", .orange)
        case .critical: return ("battery.0", .red)
        case .unknown: return ("battery.0", .low)
        }
        return ("battery.\(bars)", .low)
    }
}

struct BatteryLabel: View {
    let reading: BatteryReading
    var body: some View {
        let icon = reading.symbol
        Label {
            Text(reading.caption)
        } icon: {
            Image(systemName: icon.0).foregroundColor(icon.1)
        }
        .fixedSize()
        .help("鼠标电量 · " + reading.descriptionText)
        .accessibilityLabel("鼠标电量 " + reading.descriptionText)
    }
}
