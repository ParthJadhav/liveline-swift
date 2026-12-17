import CoreGraphics
import XCTest
@testable import Liveline

final class LivelineCoreChartRegressionTests: XCTestCase {
    func testUnitPositionClampsFiniteOutliersBeforeTinyDomainArithmetic() {
        XCTAssertEqual(LivelineScalar.unitPosition(1e150, in: 0...1e-200), 1)
        XCTAssertEqual(LivelineScalar.unitPosition(-1e150, in: -1e-200...0), 0)
    }

    func testUnitPositionPreservesTheMidpointOfNarrowLargeDomains() {
        let lower = 1e150
        let midpoint = lower.nextUp
        let upper = midpoint.nextUp

        XCTAssertEqual(LivelineScalar.unitPosition(lower, in: lower...upper), 0)
        XCTAssertEqual(LivelineScalar.unitPosition(midpoint, in: lower...upper), 0.5)
        XCTAssertEqual(LivelineScalar.unitPosition(upper, in: lower...upper), 1)
    }

    func testParallelCoordinatesPlaceNarrowDomainMidpointAtChartCenter() {
        let lower = 1e150
        let midpoint = lower.nextUp
        let upper = midpoint.nextUp
        let body = CGRect(x: 0, y: 20, width: 300, height: 120)
        let layout = LivelineParallelLayout(
            plot: body,
            body: body,
            axisCount: 1,
            ranges: [lower...upper],
            recordLabelWidth: 0,
            isRTL: false
        )

        XCTAssertEqual(layout.y(midpoint, axis: 0), body.midY, accuracy: 0.000_001)
    }

    func testUnitPositionHandlesDomainsWhoseSpanOverflows() {
        let maximum = Double.greatestFiniteMagnitude
        let domain = -maximum...maximum

        XCTAssertEqual(LivelineScalar.unitPosition(-maximum, in: domain), 0)
        XCTAssertEqual(LivelineScalar.unitPosition(-maximum / 2, in: domain), 0.25)
        XCTAssertEqual(LivelineScalar.unitPosition(0, in: domain), 0.5)
        XCTAssertEqual(LivelineScalar.unitPosition(maximum / 2, in: domain), 0.75)
        XCTAssertEqual(LivelineScalar.unitPosition(maximum, in: domain), 1)
    }

    func testMarimekkoProportionsAreInvariantUnderTinyPositiveScaling() {
        func columns(scale: Double) -> [LivelineMarimekkoColumn] {
            (1...2).map { column in
                LivelineMarimekkoColumn(
                    id: "\(column)", label: "Column", width: Double(column) * scale,
                    segments: [
                        .init(id: "a", label: "A", value: scale),
                        .init(id: "b", label: "B", value: 2 * scale),
                    ]
                )
            }
        }
        let body = CGRect(x: 10, y: 20, width: 300, height: 120)
        let ordinary = LivelineVisualGeometry.marimekko(
            columns: columns(scale: 1), in: body, columnSpacing: 7, segmentSpacing: 3)
        let tiny = LivelineVisualGeometry.marimekko(
            columns: columns(scale: 1e-20), in: body, columnSpacing: 7, segmentSpacing: 3)

        XCTAssertEqual(tiny.count, ordinary.count)
        for (actual, expected) in zip(tiny, ordinary) {
            XCTAssertEqual(actual.rect.width, expected.rect.width, accuracy: 0.000_001)
            XCTAssertEqual(actual.segments.count, expected.segments.count)
            for (actualSegment, expectedSegment) in zip(actual.segments, expected.segments) {
                XCTAssertEqual(
                    actualSegment.rect.height, expectedSegment.rect.height,
                    accuracy: 0.000_001)
            }
        }
    }

    func testContourSamplerInterpolatesAcrossOppositeFiniteCoordinateExtremes() throws {
        let maximum = Double.greatestFiniteMagnitude
        let samples = contourSamples(lower: -maximum, upper: maximum)
        let sampler = try XCTUnwrap(LivelineContourSampler(samples: samples))

        XCTAssertEqual(try XCTUnwrap(sampler.value(x: 0, y: 0)), 1, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(sampler.value(x: maximum, y: maximum)), 2)
    }

    func testContourGeometryIsInvariantUnderExtremeCoordinateScaling() {
        let maximum = Double.greatestFiniteMagnitude
        let plot = CGRect(x: 10, y: 20, width: 300, height: 120)
        let ordinary = LivelineVisualGeometry.contour(
            samples: contourSamples(lower: -1, upper: 1),
            levelCount: 4, plot: plot, subdivisions: 4)
        let extreme = LivelineVisualGeometry.contour(
            samples: contourSamples(lower: -maximum, upper: maximum),
            levelCount: 4, plot: plot, subdivisions: 4)

        XCTAssertFalse(ordinary.lines.isEmpty)
        XCTAssertEqual(extreme.lines.count, ordinary.lines.count)
        XCTAssertEqual(extreme.fillCells.count, ordinary.fillCells.count)
        for (actual, expected) in zip(extreme.fillCells, ordinary.fillCells) {
            XCTAssertEqual(actual.level, expected.level)
            XCTAssertEqual(actual.rect.minX, expected.rect.minX, accuracy: 0.000_001)
            XCTAssertEqual(actual.rect.minY, expected.rect.minY, accuracy: 0.000_001)
            XCTAssertEqual(actual.rect.width, expected.rect.width, accuracy: 0.000_001)
            XCTAssertEqual(actual.rect.height, expected.rect.height, accuracy: 0.000_001)
        }
    }

    func testContourLevelsPreserveTinyAndCloselySpacedValueDomains() {
        let plot = CGRect(x: 0, y: 0, width: 300, height: 120)
        let samples = contourSamples(lower: -1, upper: 1)
        let ordinary = LivelineVisualGeometry.contour(
            samples: samples, levelCount: 4, plot: plot, subdivisions: 4)

        for (scale, offset) in [(1e-20, 0.0), (1.0, 1e12)] {
            let transformed = samples.map { sample -> LivelineContourSample in
                var sample = sample
                sample.value = sample.value * scale + offset
                return sample
            }
            let geometry = LivelineVisualGeometry.contour(
                samples: transformed, levelCount: 4, plot: plot, subdivisions: 4)
            // Floating-point ties can split a level into a different number
            // of polylines; every actual contour level must still be drawn.
            XCTAssertEqual(Set(geometry.lines.map(\.level)), Set(ordinary.lines.map(\.level)))
            XCTAssertEqual(Set(geometry.fillCells.map(\.level)), Set(ordinary.fillCells.map(\.level)))
        }
    }

    func testContourCrossingsPreservePositionsWithinNarrowValueDomains() {
        let lower = 1e12
        let samples: [LivelineContourSample] = [
            .init(id: "ll", x: 0, y: 0, value: lower),
            .init(id: "ul", x: 1, y: 0, value: lower + 2),
            .init(id: "lu", x: 0, y: 1, value: lower),
            .init(id: "uu", x: 1, y: 1, value: lower + 2),
        ]
        let plot = CGRect(x: 0, y: 0, width: 300, height: 120)
        let geometry = LivelineVisualGeometry.contour(
            samples: samples, levelCount: 4, plot: plot, subdivisions: 1)

        XCTAssertEqual(Set(geometry.lines.map(\.level)), Set([1, 2, 3]))
        for line in geometry.lines {
            let expectedX = plot.width * CGFloat(line.level) / 4
            for point in line.points {
                XCTAssertEqual(point.x, expectedX, accuracy: 0.02)
            }
        }
    }

    private func contourSamples(lower: Double, upper: Double) -> [LivelineContourSample] {
        [
            .init(id: "ll", x: lower, y: lower, value: 0),
            .init(id: "ul", x: upper, y: lower, value: 1),
            .init(id: "lu", x: lower, y: upper, value: 1),
            .init(id: "uu", x: upper, y: upper, value: 2),
        ]
    }
}
