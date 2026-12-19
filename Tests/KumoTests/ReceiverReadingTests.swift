@testable import AtlasHardware
import Testing

struct ReceiverReadingTests {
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
