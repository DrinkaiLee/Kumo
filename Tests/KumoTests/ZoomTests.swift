import AtlasCore
import Testing

struct ZoomTests {
    @Test(arguments: [false, true], [false, true])
    func wheelUpEnlargesAndDownRestores(natural: Bool, precise: Bool) {
        let upwardDelta = natural ? -1.0 : 1.0
        let up = ViewportZoom.factor(deltaY: upwardDelta, invertedFromDevice: natural, precise: precise)
        let down = ViewportZoom.factor(deltaY: -upwardDelta, invertedFromDevice: natural, precise: precise)
        #expect(up > 1 && down < 1)
        #expect(abs(up * down - 1) < 1e-12)
    }

    @Test func wheelImpulseIsBounded() {
        func factor(_ delta: Double, precise: Bool = false) -> Double {
            ViewportZoom.factor(deltaY: delta, invertedFromDevice: false, precise: precise)
        }
        #expect(factor(0) == 1)
        #expect(factor(1, precise: true) < factor(1))
        #expect(factor(1000) == factor(10))
        #expect(factor(-1000) == factor(-10))
    }
}
