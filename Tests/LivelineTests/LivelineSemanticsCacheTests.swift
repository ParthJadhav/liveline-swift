import SwiftUI
import XCTest
@testable import Liveline

final class LivelineSemanticsCacheTests: XCTestCase {
    private let state = LivelineRenderState()

    @discardableResult
    private func read(_ content: LivelineAdvancedChartContent) -> LivelineChartSemantics {
        let expected = content.semantics()
        let first = LivelineChartContent.advanced(content).semantics(activeWindow: 60, state: state)
        state.reconcile(identity: first.identity, anchorValue: first.currentValue, window: 60)
        XCTAssertNotNil(state.cachedSemantics(for: content))
        let repeated = LivelineChartContent.advanced(content).semantics(hiddenSeries: ["a"], activeWindow: 120, state: state)
        for actual in [first, repeated] {
            XCTAssertEqual(actual.identity, expected.identity)
            XCTAssertEqual(actual.capabilities, expected.capabilities)
            XCTAssertEqual(actual.currentValue.bitPattern, expected.currentValue.bitPattern)
            XCTAssertEqual(actual.momentum, expected.momentum)
            XCTAssertEqual(actual.earliestTime, expected.earliestTime)
            XCTAssertEqual(actual.latestTime, expected.latestTime)
            XCTAssertEqual(actual.sampleCount, expected.sampleCount)
        }
        return repeated
    }

    func testDistributionFamiliesKeepTheirOwnIdentityAndExactPooledMedian() {
        let series = [
            LivelineDistributionSeries(id: "a", label: "A", values: [9, 1, 3]),
            LivelineDistributionSeries(id: "b", label: "B", values: [7])
        ]
        let plots: [LivelineAdvancedChartContent] = [
            .stripPlot(series, .init()), .violin(series, .init()), .ridgeline(series, .init())
        ]
        for plot in plots {
            XCTAssertNil(state.cachedSemantics(for: plot))
            let result = read(plot)
            XCTAssertEqual(result.currentValue, 5)
            XCTAssertEqual(result.identity.seriesIDs, plot.kind == .stripPlot ? ["a", "b"] : [])
            let prepared = LivelineChartPreparer.prepare(
                for: .advanced(plot), hiddenSeries: [], leftEdge: 0, rightEdge: 1, config: .init(), state: state)
            XCTAssertEqual(prepared.primaryValue, 5)
            XCTAssertEqual(prepared.rangePoints.map(\.value), [9, 1, 3, 7])
        }

        read(.violin([], .init()))
        let limit = Double.greatestFiniteMagnitude
        read(.ridgeline([.init(id: "a", label: "A", values: [-limit, limit])], .init()))
    }

    func testNestedEditsReplacementAndRenameInvalidateEvenWithMatchingEndpoints() {
        var series = [LivelineDistributionSeries(id: "a", label: "A", values: [1, 2, 9])]
        func plot() -> LivelineAdvancedChartContent { .stripPlot(series, .init()) }
        XCTAssertEqual(read(plot()).currentValue, 2)
        series[0].values[1] = 6
        XCTAssertNil(state.cachedSemantics(for: plot()))
        // A draw can request preparation before the new body's semantics.
        let prepared = LivelineChartPreparer.prepare(
            for: .advanced(plot()), hiddenSeries: [], leftEdge: 0, rightEdge: 1, config: .init(), state: state)
        XCTAssertEqual(prepared.primaryValue, 6)
        XCTAssertEqual(read(plot()).currentValue, 6)
        series[0] = .init(id: "a", label: "A", values: [1, 4, 9])
        XCTAssertEqual(read(plot()).currentValue, 4)
        series[0].id = "renamed"
        XCTAssertEqual(read(plot()).identity.seriesIDs, ["renamed"])
    }

    func testBumpRechecksDistinctTimesPrimaryAndSeriesIDs() {
        var series = [
            LivelineRankSeries(id: "a", label: "A", points: [
                .init(time: 1, rank: 3), .init(time: 2, rank: 2), .init(time: 3, rank: 1)
            ]),
            LivelineRankSeries(id: "b", label: "B", points: [
                .init(time: 1, rank: 1), .init(time: 2, rank: 1), .init(time: 4, rank: 2)
            ])
        ]
        func plot() -> LivelineAdvancedChartContent { .bump(series, .init()) }
        XCTAssertEqual(read(plot()).sampleCount, 4)
        series[1].points[1].time = 2.5
        XCTAssertEqual(read(plot()).sampleCount, 5)
        series[0].points[2].rank = 8
        XCTAssertEqual(read(plot()).currentValue, 8)
        series[0].id = "renamed"
        XCTAssertEqual(read(plot()).identity.seriesIDs, ["renamed", "b"])
        series.reverse()
        XCTAssertEqual(read(plot()).currentValue, 2)
    }

    func testSwitchingToWindowedSeriesReleasesCacheAndRespectsVisibility() {
        let plot = LivelineAdvancedChartContent.violin([], .init())
        read(plot)
        let series = LivelineChartContent.series([
            .init(id: "a", data: [.init(time: 1, value: 1)], value: 1, color: .blue),
            .init(id: "b", data: [.init(time: 2, value: 2)], value: 2, color: .blue)
        ])
        let visible = series.semantics(hiddenSeries: ["a"], activeWindow: 60, state: state)
        XCTAssertEqual(visible.currentValue, 2)
        state.reconcile(identity: visible.identity, anchorValue: visible.currentValue, window: 60)
        XCTAssertNil(state.cachedSemantics(for: plot))
        XCTAssertEqual(series.semantics(hiddenSeries: ["b"], activeWindow: 60, state: state).currentValue, 1)
    }
}
