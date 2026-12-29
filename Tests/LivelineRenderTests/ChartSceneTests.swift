#if os(macOS)
import Liveline
import SwiftUI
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

    @MainActor
    func testTheFirstAndLastCandleBodiesAreWholeInALongSeries() throws {
        for count in [6, 50, 100] {
            var options = RenderOptions()
            (options.chart, options.style, options.showValue) = (.candle, .standard, false)
            // Only the first and the last candle rise, so only they are green.
            options.values = (0..<(count - 1)).map { 1_000 - Double($0) }
            options.values.append(1_015 - Double(count - 2))

            let scene = ChartScene(options: options, elapsedTime: 0)
            let columns = try greenColumns(in: scene, width: options.width, height: options.height)
            let padding = scene.chartPadding
            let plotLeft = CGFloat(options.width) * 0.035 + (padding.left ?? 0)
            let plotRight = CGFloat(options.width) * 0.965 - (padding.right ?? 0)
            // A body is 70 % of a sample's 8 seconds wide, in a window that
            // spans every candle and the 12 seconds beside them.
            let body = (plotRight - plotLeft) * 8 * 0.7 / CGFloat(max(30, count * 8 + 12))

            XCTAssertEqual(columns.count, 2, "\(count) candles: \(columns)")
            let first = try XCTUnwrap(columns.first), last = try XCTUnwrap(columns.last)
            XCTAssertEqual(CGFloat(first.count), body, accuracy: 2, "first of \(count)")
            XCTAssertEqual(CGFloat(last.count), body, accuracy: 2, "last of \(count)")
            XCTAssertGreaterThanOrEqual(CGFloat(first.lowerBound), plotLeft - 1, "first of \(count)")
            XCTAssertLessThanOrEqual(CGFloat(last.upperBound), plotRight + 1, "last of \(count)")
        }
    }

    /// The runs of neighbouring columns that hold the green of a rising candle.
    /// The current price line is drawn fainter and does not count.
    @MainActor
    private func greenColumns(in scene: ChartScene, width: Int, height: Int) throws -> [Range<Int>] {
        let view = NSHostingView(rootView: scene)
        view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.bitmapData)

        var runs: [Range<Int>] = []
        for x in 0..<width {
            let isGreen = (0..<height).contains { y in
                let pixel = data + y * bitmap.bytesPerRow + x * 4
                return Int(pixel[1]) > 120 && Int(pixel[1]) > Int(pixel[0]) + 60
            }
            guard isGreen else { continue }
            if let run = runs.last, run.upperBound == x {
                runs[runs.count - 1] = run.lowerBound..<(x + 1)
            } else {
                runs.append(x..<(x + 1))
            }
        }
        return runs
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
