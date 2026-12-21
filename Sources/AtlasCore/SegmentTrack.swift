import Foundation

/// Horizontal tracking in points. Grabbing the selected lens by its edge must
/// not shift the lens to the pointer or change segments on mouse down.
package struct SegmentTrack {
    package let count: Int
    package let step: Double

    package init(count: Int, step: Double) {
        precondition(count > 0 && step.isFinite && step > 0)
        self.count = count
        self.step = step
    }

    package struct Sample {
        package let center: Double
        package let index: Int
        package let stretch: Double
        package let light: Double
    }

    package func sample(start: Double, x: Double, y: Double, height: Double) -> Sample? {
        guard start.isFinite, x.isFinite, y.isFinite, height > 0,
            y >= -height, y <= height * 2
        else { return nil }
        let half = step * 0.5
        let last = Double(count - 1)
        let origin = min(last, max(0, (start / step).rounded(.down)))
        let progress = min(last, max(0, origin + (x - start) / step))
        let nearest = progress.rounded()
        let center = half + progress * step
        // Maximum stretch halfway through the gap, relaxed at each detent.
        let amount = abs(progress - nearest) * 2
        // The highlight sweeps across the curved edge as it crosses each label.
        let glint = 0.5 + (x - center) / step + 0.28 * sin(progress * .pi)
        return Sample(
            center: center, index: Int(nearest), stretch: amount * (2 - amount),
            light: min(1, max(0, glint)))
    }
}
