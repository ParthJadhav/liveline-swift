#if os(macOS)
import Liveline
import XCTest
@testable import LivelineRender

final class ChartSceneTests: XCTestCase {
    @MainActor
    func testTimelineItemsMatchThePerItemPeakFormula() {
        let inputs: [[Double]] = [
            RenderOptions().values,
            [0, 0, 0, 0, 0],
            [-3, -120, -0.5, -40],
            [12, -30, 0, 0.25, 30],
            [0.1, 0.9, -0.4],
            [42],
            [0],
            [-7],
            (0..<257).map { sin(Double($0) * 0.31) * 1_000 },
        ]

        for values in inputs {
            var options = RenderOptions()
            options.labels = ["Plan", "", "Review"]
            XCTAssertEqual(
                ChartScene(options: options, elapsedTime: 0).timelineItems(values),
                itemsScanningForThePeakEveryTime(values),
                "values: \(values)"
            )
        }
    }

    @MainActor
    func testTimelineItemsReadEachValueAFixedNumberOfTimes() {
        let count = 2_000
        let values = ReadCountingValues(count: count)

        let items = ChartScene(options: RenderOptions(), elapsedTime: 0).timelineItems(values)

        XCTAssertEqual(items.count, count)
        XCTAssertGreaterThanOrEqual(values.reads.count, count)
        XCTAssertLessThanOrEqual(values.reads.count, count * 4)
    }

    @MainActor
    func testChartsWithoutAxesAreCenteredInTheFrame() {
        for (width, height) in [(160, 120), (960, 540), (1_920, 1_080)] {
            func padding(_ chart: RenderChart) -> LivelinePadding {
                var options = RenderOptions()
                (options.chart, options.width, options.height) = (chart, width, height)
                return ChartScene(options: options, elapsedTime: 0).chartPadding
            }
            for chart in [RenderChart.radar, .donut, .gauge, .funnel] {
                XCTAssertEqual(padding(chart).left, padding(chart).right, "\(chart) at \(width)")
                XCTAssertEqual(padding(chart).top, padding(chart).bottom, "\(chart) at \(width)")
            }
            // No value labels on the right, but time labels below.
            for chart in [RenderChart.timeline, .heatmap] {
                XCTAssertEqual(padding(chart).right, padding(.donut).right, "\(chart) at \(width)")
                XCTAssertEqual(padding(chart).bottom, padding(.bars).bottom, "\(chart) at \(width)")
            }
            XCTAssertGreaterThan(padding(.bars).right ?? 0, padding(.donut).right ?? 0)
        }
    }

    /// The formula the scene used before the peak moved out of the loop.
    private func itemsScanningForThePeakEveryTime(_ values: [Double]) -> [LivelineTimelineItem] {
        let labels = ["Plan", "Build", "Review", "Ship"]
        return values.enumerated().map { index, value in
            let start = 1_788_888_000 - Double(max(values.count - index, 1)) * 8
            let duration = max(abs(value), 1) / max(values.map(abs).max() ?? 1, 1) * 8 * 3
            return LivelineTimelineItem(
                id: "item-\(index)",
                label: index < labels.count ? labels[index] : "Item \(index + 1)",
                start: start,
                end: start + duration,
                lane: index % 4
            )
        }
    }
}

private struct ReadCountingValues: RandomAccessCollection {
    final class Reads { var count = 0 }

    let reads = Reads()
    let count: Int
    var startIndex: Int { 0 }
    var endIndex: Int { count }

    subscript(position: Int) -> Double {
        reads.count += 1
        return Double(position % 97) - 48
    }
}
#endif
