import XCTest
@testable import Liveline

final class LivelineLineDecimationTests: XCTestCase {
    private let state = LivelineRenderState()
    private var data = (0..<4_000).map {
        LivelinePoint(time: 110 + Double($0) / 100, value: Double($0 % 37))
    }

    private func visible(endingAt end: TimeInterval = 160) -> [LivelinePoint] {
        LivelineChartPreparer.prepare(
            for: .line(data: data, value: 12),
            hiddenSeries: [],
            leftEdge: end - 60,
            rightEdge: end,
            config: LivelineChartConfiguration(window: 60),
            state: state
        ).primaryVisible
    }

    func testOnlyTheStrokeReusesSamplesAtTheSameIntegerLimit() {
        let points = visible()
        let first = state.decimatedLinePoints(points, plotWidth: 100)
        XCTAssertEqual(first, LivelineDecimator.decimated(points: points, plotWidth: 100))
        let repeated = state.decimatedLinePoints(visible(), plotWidth: 100.9)
        XCTAssertTrue(repeated.livelineSharesStorage(with: first))
        XCTAssertEqual(visible(), data)

        let wider = state.decimatedLinePoints(points, plotWidth: 150)
        XCTAssertEqual(wider, LivelineDecimator.decimated(points: points, plotWidth: 150))
        XCTAssertNotEqual(wider, first)
        let full = state.decimatedLinePoints(points, plotWidth: 2_000)
        XCTAssertTrue(full.livelineSharesStorage(with: points))
    }

    func testInteriorEditsAndAppendsReplaceTheStroke() {
        let first = state.decimatedLinePoints(visible(), plotWidth: 100)
        data[500].value = 9_999
        let edited = state.decimatedLinePoints(visible(), plotWidth: 100)
        XCTAssertNotEqual(edited, first)
        XCTAssertEqual(edited, LivelineDecimator.decimated(points: data, plotWidth: 100))

        data.append(LivelinePoint(time: 151, value: -50))
        let appended = state.decimatedLinePoints(visible(), plotWidth: 100)
        XCTAssertEqual(appended, LivelineDecimator.decimated(points: data, plotWidth: 100))
    }

    func testExactWindowAndWiderBucketDoNotExchangeSamples() {
        data.append(LivelinePoint(time: 160.105, value: 9_999))
        // These windows share a snapped key, but only the later one sees the spike.
        let includingSpike = state.decimatedLinePoints(visible(endingAt: 160.11), plotWidth: 100)
        XCTAssertEqual(includingSpike.last, data.last)
        let earlier = visible(endingAt: 160.1)
        let excludingSpike = state.decimatedLinePoints(earlier, plotWidth: 100)
        XCTAssertEqual(excludingSpike, LivelineDecimator.decimated(points: earlier, plotWidth: 100))
        XCTAssertNotEqual(excludingSpike, includingSpike)
        XCTAssertEqual(state.decimatedLinePoints(visible(endingAt: 160.11), plotWidth: 100), includingSpike)
    }

    func testPanningBetweenEqualSizedSlicesReplacesTheStroke() {
        data = (0..<10_000).map { LivelinePoint(time: Double($0) / 64, value: Double($0 % 37)) }
        let before = visible(endingAt: 90)
        let first = state.decimatedLinePoints(before, plotWidth: 100)
        let after = visible(endingAt: 105)
        XCTAssertEqual(before.count, after.count)
        let panned = state.decimatedLinePoints(after, plotWidth: 100)
        XCTAssertNotEqual(first, panned)
        XCTAssertEqual(panned, LivelineDecimator.decimated(points: after, plotWidth: 100))
    }
}
