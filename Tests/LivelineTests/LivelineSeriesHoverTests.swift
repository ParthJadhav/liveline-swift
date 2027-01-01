import SwiftUI
import XCTest
@testable import Liveline

/// A tooltip on a multi-series chart can select any visible line's sample.
final class LivelineSeriesHoverTests: XCTestCase {
    /// Ten points a second, so a pointer can sit exactly between two samples.
    private func layout(isRTL: Bool) -> LivelineLayout {
        LivelineLayout(
            size: CGSize(width: 640, height: 240), padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 100, leftEdge: 0, rightEdge: 60, isRTL: isRTL
        )
    }

    /// A line whose value is its time plus `offset`, so a row shows where it was read.
    private func series(_ id: String, at times: [Double], offset: Double = 0) -> LivelineSeries {
        let data = times.map { LivelinePoint(time: $0, value: $0 + offset) }
        return LivelineSeries(id: id, data: data, value: data.last?.value ?? 0, color: .blue)
    }

    private func snapshot(
        _ series: [LivelineSeries], hidden: Set<String> = [], isRTL: Bool, location: CGPoint?
    ) -> LivelineInteractionSnapshot {
        let content = LivelineChartContent.series(series).normalized()
        var config = LivelineChartConfiguration()
        config.scrub = true
        config.formatValue = { String($0) }
        config.formatTime = { String($0) }
        return LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: LivelineChartPreparer.prepare(
                for: content, hiddenSeries: hidden, leftEdge: 0, rightEdge: 60, config: config
            ),
            layout: layout(isRTL: isRTL), palette: .resolve(accent: .blue, mode: .light, lineWidth: 2),
            configuration: config, hiddenSeries: hidden,
            behavior: content.semantics().capabilities.hoverBehavior, targetLocation: location
        )
    }

    /// What `onHover` reports and the tooltip selects with the pointer at `time`.
    private func hover(
        _ series: [LivelineSeries], hidden: Set<String> = [], isRTL: Bool, at time: Double
    ) throws -> (point: LivelineHoverPoint, tooltip: LivelineTooltipSelection) {
        let location = CGPoint(x: layout(isRTL: isRTL).x(for: time), y: 100)
        let snapshot = snapshot(series, hidden: hidden, isRTL: isRTL, location: location)
        XCTAssertEqual(snapshot.targets.count, 1, "a pointer formats only the tooltip it selects")
        return try (
            XCTUnwrap(LivelineHoverResolver.resolve(location: location, snapshot: snapshot)),
            XCTUnwrap(LivelineHoverResolver.resolveSelection(location: location, snapshot: snapshot))
        )
    }

    private let everySecond = (0...60).map(Double.init)

    func testAStalledFirstSeriesLeavesNewerSamplesSelectable() throws {
        let stalled = series("stalled", at: [0, 5, 10]), live = series("live", at: everySecond, offset: 20)
        for isRTL in [false, true] {
            let (point, tooltip) = try hover([stalled, live], isRTL: isRTL, at: 50)
            XCTAssertEqual(tooltip.hover.time, 50)
            XCTAssertEqual(tooltip.heading, "50.0")
            XCTAssertEqual(tooltip.rows.map(\.label), ["stalled", "live"])
            XCTAssertEqual(tooltip.rows.map(\.value), ["10.0", "70.0"])
            // The guide stands under the pointer, at the highest line.
            let layout = layout(isRTL: isRTL)
            XCTAssertEqual(tooltip.anchor.x, layout.x(for: 50), accuracy: 0.001)
            XCTAssertEqual(tooltip.anchor.y, layout.clampedY(for: 70), accuracy: 0.001)
            // The callback and the tooltip agree on the time and the first line's value.
            XCTAssertEqual(point.time, tooltip.hover.time, accuracy: 0.001)
            XCTAssertEqual(point.value, tooltip.hover.value, accuracy: 0.001)

            let swapped = try hover([live, stalled], isRTL: isRTL, at: 50).tooltip
            XCTAssertEqual(swapped.hover.time, 50)
            XCTAssertEqual(swapped.rows.map(\.label), ["live", "stalled"])
        }
    }

    func testASparseFirstSeriesIsReadBetweenItsSamples() throws {
        let lines = [series("sparse", at: [0, 30, 60]), series("live", at: everySecond, offset: 20)]
        for isRTL in [false, true] {
            for time in [12.0, 44] {
                let (point, tooltip) = try hover(lines, isRTL: isRTL, at: time)
                XCTAssertEqual(tooltip.hover.time, time)
                XCTAssertEqual(tooltip.hover.value, time, accuracy: 0.001)
                XCTAssertEqual(point.value, time, accuracy: 0.001)
                XCTAssertEqual(tooltip.rows.map(\.label), ["sparse", "live"])
                XCTAssertEqual(tooltip.rows.compactMap { Double($0.value) }, [time, time + 20])
            }
        }
    }

    func testAHiddenSeriesLendsNoTimes() throws {
        let lines = [
            series("hidden", at: everySecond), series("stalled", at: [0, 5, 10]), series("slow", at: [0, 20, 40, 60]),
        ]
        for isRTL in [false, true] {
            let tooltip = try hover(lines, hidden: ["hidden"], isRTL: isRTL, at: 47).tooltip
            XCTAssertEqual(tooltip.hover.time, 40)
            XCTAssertEqual(tooltip.rows.map(\.label), ["stalled", "slow"])
            XCTAssertEqual(try hover(lines, isRTL: isRTL, at: 47).tooltip.hover.time, 47)
        }
    }

    func testATieBetweenSeriesSelectsTheEarlierSample() throws {
        let early = series("early", at: [0, 10, 60]), late = series("late", at: [0, 20, 60])
        for isRTL in [false, true] {
            for lines in [[early, late], [late, early]] {
                XCTAssertEqual(try hover(lines, isRTL: isRTL, at: 15).tooltip.hover.time, 10)
                XCTAssertEqual(try hover(lines, isRTL: isRTL, at: 16).tooltip.hover.time, 20)
            }
        }
    }

    /// The tvOS remote steps through these by index.
    func testWithoutAPointerEachTimeIsOneTargetInOrder() {
        let lines = [series("first", at: [0, 30, 60]), series("second", at: [0, 10, 30, 50], offset: 20)]
        for isRTL in [false, true] {
            let targets = snapshot(lines, isRTL: isRTL, location: nil).targets
            XCTAssertEqual(targets.map(\.selection.hover.time), [0, 10, 30, 50, 60])
            // The value stays on the first line instead of jumping to whichever was sampled.
            for target in targets {
                XCTAssertEqual(target.selection.hover.value, target.selection.hover.time, accuracy: 0.001)
            }
        }
    }
}
