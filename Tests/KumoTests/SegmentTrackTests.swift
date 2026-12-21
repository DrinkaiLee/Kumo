import AtlasCore
import Testing

struct SegmentTrackTests {
    let track = SegmentTrack(count: 5, step: 56)

    @Test func offCenterGrabAndCrossings() throws {
        // The first segment is grabbed close to its trailing edge.
        for x in [3.0, 28.0, 53.0] {
            let down = try #require(track.sample(start: x, x: x, y: 12, height: 30))
            #expect(down.index == 0 && down.center == 28 && down.stretch == 0)
            let mid = try #require(track.sample(start: x, x: x + 28, y: 12, height: 30))
            #expect(mid.center == 56 && mid.stretch == 1)
            #expect(track.sample(start: x, x: x + 27, y: 12, height: 30)?.index == 0)
            #expect(track.sample(start: x, x: x + 29, y: 12, height: 30)?.index == 1)
        }
    }

    @Test func glintTracksTheSurfaceAndStaysInside() throws {
        let positions = try [-100.0, 28, 56, 84, 112, 400].map { x in
            try #require(track.sample(start: 28, x: x, y: 15, height: 30)).light
        }
        #expect(positions.allSatisfy { (0...1).contains($0) })
        #expect(positions[2] > positions[1] && positions[4] < positions[3])
    }

    @Test func travelBothWaysAndClampEnds() {
        for from in 0..<5 {
            for to in 0..<5 {
                let result = track.sample(start: Double(from * 56 + 28), x: Double(to * 56 + 28), y: 0, height: 30)
                #expect(result?.index == to)
                #expect(result?.center == Double(to * 56 + 28))
            }
        }
        #expect(track.sample(start: 80, x: -600, y: 12, height: 30)?.center == 28)
        #expect(track.sample(start: 80, x: 600, y: 12, height: 30)?.center == 252)
    }

    @Test func draggingAwayCancelsAndReturningResumes() {
        #expect(track.sample(start: 70, x: 199, y: -50, height: 30) == nil)
        #expect(track.sample(start: 70, x: 199, y: 72, height: 30) == nil)
        #expect(track.sample(start: 70, x: 199, y: 14, height: 30)?.index == 3)
        #expect(track.sample(start: 70, x: .nan, y: 0, height: 30) == nil)
    }
}
