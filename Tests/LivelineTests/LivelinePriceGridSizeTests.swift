import SwiftUI
import XCTest
@testable import Liveline

/// Brick and box sizes are used as given, at any price scale.
final class LivelinePriceGridSizeTests: XCTestCase {
    private func prices(_ values: [Double]) -> [LivelinePoint] {
        values.enumerated().map { LivelinePoint(time: Double($0.offset), value: $0.element) }
    }

    private func renko(_ values: [Double], brickSize: Double) -> (LivelineRenkoSeries, LivelineRenkoStyle) {
        let style = LivelineRenkoStyle(brickSize: brickSize)
        return (LivelineRenkoSeries(points: prices(values), style: style), style)
    }

    private func pointFigure(
        _ values: [Double], boxSize: Double
    ) -> (LivelinePointFigureSeries, LivelinePointAndFigureStyle) {
        let style = LivelinePointAndFigureStyle(boxSize: boxSize)
        return (LivelinePointFigureSeries(points: prices(values), style: style), style)
    }

    private func range(_ content: LivelineAdvancedChartContent) throws -> ClosedRange<Double> {
        try XCTUnwrap(content.prepared(leftEdge: 0, rightEdge: 10, configuration: .init()).rangeOverride)
    }

    /// A 300 x 200 plot showing `range`.
    private func layout(_ range: ClosedRange<Double>) -> LivelineLayout {
        LivelineLayout(
            size: CGSize(width: 340, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: range.lowerBound, maxValue: range.upperBound, leftEdge: 0, rightEdge: 10)
    }

    // MARK: - Sizes

    func testLargeSizesAreUsedAsGiven() {
        let values = [15_000_000.0, 15_200_000]
        let bricks = renko(values, brickSize: 50_000).0.bricks
        XCTAssertEqual(bricks.map(\.close), [15_050_000, 15_100_000, 15_150_000, 15_200_000])

        let columns = pointFigure(values, boxSize: 50_000).0.columns
        XCTAssertEqual(columns.map(\.boxCount), [4])
        XCTAssertEqual(columns.last?.high, 15_200_000)
    }

    func testTinySizesAreUsedAsGiven() throws {
        let values = [0.0000085, 0.0000087]
        let bricks = renko(values, brickSize: 0.0000001).0.bricks
        XCTAssertEqual(bricks.count, 2)
        XCTAssertEqual(try XCTUnwrap(bricks.last).close, 0.0000087, accuracy: 1e-15)

        let columns = pointFigure(values, boxSize: 0.0000001).0.columns
        XCTAssertEqual(columns.map(\.boxCount), [2])
        XCTAssertEqual(try XCTUnwrap(columns.last).high, 0.0000087, accuracy: 1e-15)
    }

    func testInvalidSizesStillResolveToOne() {
        for size in [0, -5, Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertEqual(renko([10, 13], brickSize: size).0.bricks.count, 3)
            XCTAssertEqual(pointFigure([10, 13], boxSize: size).0.columns.map(\.boxCount), [3])
        }
    }

    func testExtremeSizesDrawNothingInsteadOfTrapping() {
        for size in [Double.leastNonzeroMagnitude, .greatestFiniteMagnitude] {
            XCTAssertTrue(renko([10, 13], brickSize: size).0.bricks.isEmpty)
            XCTAssertTrue(pointFigure([10, 13], boxSize: size).0.columns.isEmpty)
        }
        // The brick limit holds however small the bricks are.
        XCTAssertEqual(renko([0, 0.001], brickSize: 0.0000001).0.bricks.count, 10_000)
        XCTAssertTrue(renko([0, 0.0010001], brickSize: 0.0000001).0.bricks.isEmpty)
    }

    // MARK: - Box counts

    func testDecimalColumnsCountDrawAndAnnounceEveryBox() throws {
        for values in [[1.0, 1.3], [1.3, 1.0]] {
            let (series, style) = pointFigure(values, boxSize: 0.1)
            let column = try XCTUnwrap(series.columns.first)
            XCTAssertEqual(column.boxCount, 3)

            let content = LivelineAdvancedChartContent.pointAndFigure(series, style)
            let layout = layout(try range(content))
            let geometry = LivelineAdvancedLayout.pointAndFigure(
                columns: series.columns, style: style, layout: layout, textScale: .standard)
            XCTAssertEqual(geometry.symbolIndices(for: column), [0, 1, 2])

            let target = try XCTUnwrap(LivelineAdvancedInteractionBuilder.targets(
                content: content, layout: layout,
                palette: .resolve(accent: .blue, mode: .light, lineWidth: 2), configuration: .init(),
                targetLocation: nil, textScale: .standard).first)
            XCTAssertEqual(target.selection.rows.last?.value, "3")

            let entry = try XCTUnwrap(content.accessibilityEntries(
                formatValue: { String(format: "%.1f", $0) }, formatTime: { String($0) }).first)
            XCTAssertEqual(
                entry.value,
                String(
                    format: LivelineStrings.accessibilityRangeBoxesFormat,
                    values[0] < values[1] ? "1.1" : "1.0", values[0] < values[1] ? "1.3" : "1.2", 3))
        }
    }

    func testLongDecimalColumnCountsTheBoxesAddedTickByTick() {
        // A hundred separate steps drift further than one subtraction does.
        let (series, _) = pointFigure((0...100).map { Double($0) / 10 }, boxSize: 0.1)
        XCTAssertEqual(series.columns.map(\.boxCount), [100])
    }

    // MARK: - Value range

    func testTinyMovesFillThePlot() throws {
        let values = [0.0000085, 0.0000087]
        let (bricks, renkoStyle) = renko(values, brickSize: 0.0000001)
        let renkoLayout = layout(try range(.renko(bricks, renkoStyle)))
        let geometry = LivelineAdvancedLayout.renko(
            bricks: bricks.bricks, style: renkoStyle, layout: renkoLayout)
        XCTAssertEqual(geometry.bricks.count, 2)
        // Two bricks and a 6% inset at each end share the 200 pt plot.
        for index in geometry.bricks.indices {
            XCTAssertEqual(geometry.rect(at: index, layout: renkoLayout).height, 100 / 1.12, accuracy: 0.01)
        }

        let (series, style) = pointFigure(values, boxSize: 0.0000001)
        let column = try XCTUnwrap(series.columns.first)
        let figure = LivelineAdvancedLayout.pointAndFigure(
            columns: series.columns, style: style,
            layout: layout(try range(.pointAndFigure(series, style))), textScale: .standard)
        XCTAssertEqual(figure.y(column.low) - figure.y(column.high), 200 / 1.12, accuracy: 0.01)
        XCTAssertEqual(figure.box, 200 / 1.12, accuracy: 0.01)
        XCTAssertEqual(figure.symbolIndices(for: column), [0, 1])
    }

    func testOneTinyBoxIsVisible() throws {
        let (series, style) = pointFigure([0.0000085, 0.0000086], boxSize: 0.0000001)
        let column = try XCTUnwrap(series.columns.first)
        XCTAssertEqual(column.boxCount, 1)
        let figure = LivelineAdvancedLayout.pointAndFigure(
            columns: series.columns, style: style,
            layout: layout(try range(.pointAndFigure(series, style))), textScale: .standard)
        XCTAssertEqual(figure.box, 20, accuracy: 0.01)
        XCTAssertEqual(figure.y(column.high), figure.body.midY, accuracy: 0.01)
    }

    func testOrdinaryFlatRangesKeepTheirPadding() throws {
        let (series, style) = pointFigure([9, 10], boxSize: 1)
        XCTAssertEqual(try range(.pointAndFigure(series, style)), 9.5...10.5)
        XCTAssertEqual(
            try range(.stripPlot([.init(id: "a", label: "A", values: [10, 10])], .init())), 9.5...10.5)
    }

    func testEmptyValueSpanStillLaysOutColumns() {
        let (series, style) = pointFigure([9, 12], boxSize: 1)
        for bounds in [(10.0, 10.0), (12.0, 10.0)] {
            var layout = layout(0...1)
            layout.minValue = bounds.0
            layout.maxValue = bounds.1
            let figure = LivelineAdvancedLayout.pointAndFigure(
                columns: series.columns, style: style, layout: layout, textScale: .standard)
            XCTAssertTrue(figure.box.isFinite && figure.box > 0)
            XCTAssertTrue(figure.y(11).isFinite)
        }
    }
}
