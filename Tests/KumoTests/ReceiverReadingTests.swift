@testable import AtlasHardware
import Testing

struct ReceiverReadingTests {
    @Test func usbBatteryFeatureReportsItsOwnPrecision() {
        let unified = BatteryFeature.unified.decode(capabilities: [15, 15], status: [75, 8, 0])
        #expect(unified?.level == .percent(75))
        #expect(unified?.state == .discharging)
        #expect(unified?.refreshSeconds == 60)
        let legacy = BatteryFeature.legacy.decode(capabilities: [4, 0], status: [90, 50, 0])
        #expect(legacy?.level == .estimate(90, steps: 4))
        #expect(BatteryFeature.unified.decode(capabilities: [15, 1], status: [0, 2, 0])?.level == .low)
        #expect(BatteryFeature.unified.decode(capabilities: [15, 2], status: [0, 0, 0])?.level == .percent(0))
    }

    @Test func chargingAndFaultCodesDifferBetweenBatteryProtocols() {
        let slow = BatteryFeature.legacy.decode(capabilities: [4, 0], status: [0, 0, 4])
        #expect(slow?.state == .charging)
        #expect(slow?.level == .unknown)
        #expect(slow?.refreshSeconds == 20)
        #expect(BatteryFeature.unified.decode(capabilities: [15, 3], status: [0, 0, 4])?.state == .fault)
        #expect(BatteryFeature.legacy.decode(capabilities: [4, 0], status: [0, 0, 3])?.level == .full)
        #expect(BatteryFeature.unified.decode(capabilities: [15, 3], status: [46, 0, 1])?.level == .percent(46))
    }

    @Test func incompleteBatteryDataDoesNotProduceAFakePercentage() {
        #expect(BatteryFeature.unified.decode(capabilities: [15], status: [75, 8, 0]) == nil)
        #expect(BatteryFeature.unified.decode(capabilities: [15, 3], status: [101, 8, 0]) == nil)
        #expect(BatteryFeature.unified.decode(capabilities: [15, 1], status: [0, 0, 0]) == nil)
        #expect(BatteryFeature.legacy.decode(capabilities: [4, 0], status: [0, 0]) == nil)
        #expect(BatteryFeature.legacy.decode(capabilities: [4, 0], status: nil) == nil)
    }

    @Test func activeResolutionOverridesDefault() {
        #expect(ReceiverReading.dpi([0, 6, 64, 3, 32]) == 1600)
        #expect(ReceiverReading.dpi([0, 0, 0, 3, 32]) == 800)
    }

    @Test func invalidPacketsNeverEraseSuccessfulReadings() {
        #expect(ReceiverReading.dpi(nil) == nil)
        #expect(ReceiverReading.dpi([0, 6, 64]) == nil)
        #expect(ReceiverReading.dpi([0, 0, 0, 0, 0]) == nil)
        #expect(ReceiverReading.dpi([1, 6, 64, 3, 32]) == nil)
        #expect(ReceiverReading.profile([0, 3]) == 3)
        #expect(ReceiverReading.profile([0, 16]) == nil)
        #expect(ReceiverReading.profile([1, 0]) == nil)
    }
}
