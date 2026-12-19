import Foundation

/// The model follows physical wheel travel even when macOS inverts content scrolling.
package enum ViewportZoom {
    package static func factor(deltaY: Double, invertedFromDevice: Bool, precise: Bool) -> Double {
        guard deltaY.isFinite else { return 1 }
        let travel = invertedFromDevice ? -deltaY : deltaY
        let change = travel * (precise ? 0.004 : 0.065)
        return exp(min(0.22, max(-0.22, change)))
    }
}
