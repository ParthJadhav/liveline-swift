import Foundation
import SwiftUI
import XCTest

@testable import Liveline

final class LivelineAdvancedRegressionTests: XCTestCase {
    private let layout = LivelineLayout(
        size: CGSize(width: 320, height: 240),
        padding: .init(top: 20, right: 20, bottom: 20, left: 20),
        minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 2)

    func testChordGeometryPreservesSmallPositiveWeights() {
        func geometry(scale: Double) -> LivelineChordLayout {
            LivelineAdvancedLayout.chord(
                links: [
                    .init(source: "A", target: "B", value: scale),
                    .init(source: "A", target: "C", value: 2 * scale),
                    .init(source: "C", target: "C", value: scale),
                ], style: .init(), layout: layout, textScale: .standard)
        }
        let ordinary = geometry(scale: 1)
        let tiny = geometry(scale: 1e-300)
        XCTAssertEqual(tiny.arcs.count, ordinary.arcs.count)
        for (actual, expected) in zip(tiny.arcs, ordinary.arcs) {
            XCTAssertEqual(actual.start, expected.start, accuracy: 1e-12)
            XCTAssertEqual(actual.sweep, expected.sweep, accuracy: 1e-12)
        }
        for (actual, expected) in zip(tiny.ribbons, ordinary.ribbons) {
            XCTAssertEqual(actual.sourceEnd - actual.sourceStart,
                           expected.sourceEnd - expected.sourceStart, accuracy: 1e-12)
            XCTAssertEqual(actual.targetEnd - actual.targetStart,
                           expected.targetEnd - expected.targetStart, accuracy: 1e-12)
        }
    }

    func testFinancialGeometryUsesTheActualPositiveMaximum() throws {
        let style = LivelineVolumeProfileStyle(showsValues: false)
        let profile = LivelineAdvancedLayout.volumeProfile(
            levels: [.init(price: 1, volume: 1e-300), .init(price: 2, volume: 2e-300)],
            style: style, layout: layout, textScale: .standard)
        XCTAssertEqual(profile.rect(at: 1).width,
                       profile.body.width * style.resolvedWidthRatio, accuracy: 1e-10)
        XCTAssertEqual(profile.rect(at: 0).width / profile.rect(at: 1).width, 0.5, accuracy: 1e-12)

        let depth = try XCTUnwrap(LivelineAdvancedLayout.marketDepth(
            levels: [.init(price: 1, bidSize: 1e-300), .init(price: 2, askSize: 2e-300)],
            layout: layout, textScale: .standard))
        XCTAssertEqual(depth.point(depth.curve.asks[0]).y, depth.plot.minY, accuracy: 1e-10)
        XCTAssertEqual(depth.point(depth.curve.bids[0]).y, depth.plot.midY, accuracy: 1e-10)

        let candles = try XCTUnwrap(LivelineAdvancedLayout.ohlcVolume(
            values: [.init(time: 1, open: 2, high: 3, low: 1, close: 2, volume: 1e-300)],
            style: .init(), layout: layout))
        XCTAssertEqual(candles.values[0].volume / candles.maximumVolume, 1)
    }

    func testPolarAreaAndNetworkGeometryAreInvariantToWeightUnits() throws {
        func polar(scale: Double) -> LivelinePolarAreaLayout {
            LivelineAdvancedLayout.polarArea(
                values: [.init(id: "a", label: "A", value: scale),
                         .init(id: "b", label: "B", value: 4 * scale)],
                style: .init(), layout: layout, textScale: .standard)
        }
        let ordinary = polar(scale: 1)
        let tiny = polar(scale: 1e-300)
        for (actual, expected) in zip(tiny.wedges, ordinary.wedges) {
            XCTAssertEqual(actual.radius, expected.radius, accuracy: 1e-10)
        }

        func network(scale: Double) throws -> LivelineNetworkGeometry {
            try XCTUnwrap(LivelineAdvancedLayout.network(
                nodes: [.init(id: "a", label: "A", weight: scale),
                        .init(id: "b", label: "B", weight: 4 * scale)],
                edges: [], style: .init(), layout: layout, textScale: .standard))
        }
        let normalNodes = try network(scale: 1)
        let tinyNodes = try network(scale: 1e-300)
        for (actual, expected) in zip(tinyNodes.placements, normalNodes.placements) {
            XCTAssertEqual(actual.size, expected.size, accuracy: 1e-10)
        }
    }

    func testHexbinIntensityPreservesSmallPositiveWeights() throws {
        let bins = try XCTUnwrap(LivelineAdvancedLayout.hexbin(
            points: [.init(id: "a", x: 0, y: 0, weight: 1e-300),
                     .init(id: "b", x: 1, y: 1, weight: 2e-300)],
            style: .init(), layout: layout, textScale: .standard))
        XCTAssertEqual(bins.cells.map(\.weight).max(), bins.maximumWeight)
        XCTAssertEqual(bins.cells[0].weight / bins.maximumWeight, 0.5)
    }

    func testDensityShapeIsIndependentOfLargeOffsets() throws {
        let observations = [0.0, 0.01, 0.02]
        for bandwidth in [nil, 0.002] as [Double?] {
            let base = try XCTUnwrap(LivelineAdvancedMath.densityProfile(
                values: observations, bandwidth: bandwidth))
            for offset in [-1e9, 1e9] {
                let shifted = try XCTUnwrap(LivelineAdvancedMath.densityProfile(
                    values: observations.map { $0 + offset }, bandwidth: bandwidth))
                XCTAssertEqual(shifted.samples.count, base.samples.count)
                let largestError = zip(base.samples, shifted.samples).map {
                    abs(($1.value - offset) - $0.value)
                }.max() ?? .infinity
                XCTAssertLessThan(largestError, 2 * offset.ulp)
                let shapeError = zip(base.samples, shifted.samples).map {
                    abs($1.density / shifted.peakDensity - $0.density / base.peakDensity)
                }.max() ?? .infinity
                XCTAssertLessThan(shapeError, 0.000_01)
            }
        }
    }

    func testAdvancedPriceRangeRemainsFiniteAtDoubleLimits() throws {
        let limit = Double.greatestFiniteMagnitude
        func priceRange(_ low: Double, _ high: Double) throws -> ClosedRange<Double> {
            let candle = LivelineCandleVolume(
                time: 1, open: low, high: high, low: low, close: high, volume: 1)
            let content = LivelineAdvancedChartContent.ohlcVolume([candle], .init())
            let prepared = content.prepared(leftEdge: 0, rightEdge: 2, configuration: .init())
            return try XCTUnwrap(prepared.rangeOverride)
        }
        XCTAssertEqual(try priceRange(10, 20), 9.4...20.6)
        XCTAssertEqual(try priceRange(10, 10), 9.5...10.5)
        for value in [-limit, limit] {
            let range = try priceRange(value, value)
            XCTAssertTrue(range.lowerBound.isFinite && range.upperBound.isFinite)
            XCTAssertLessThan(range.lowerBound, range.upperBound)
            XCTAssertTrue(range.contains(value))
        }
        let asymmetric = try priceRange(-limit, limit / 2)
        XCTAssertEqual(asymmetric.lowerBound, -limit)
        XCTAssertEqual(asymmetric.upperBound / limit, 0.59, accuracy: 1e-14)
        let step = LivelineRenderer.pickGridInterval(
            valueRange: limit, pxPerUnit: 200 / limit, minGap: 32)
        XCTAssertTrue(step.isFinite && step > 0)

        let range = try priceRange(-limit, limit)
        XCTAssertEqual(range, -limit...limit)
        var extreme = layout
        extreme.minValue = range.lowerBound
        extreme.maxValue = range.upperBound
        XCTAssertEqual(extreme.y(for: -limit), extreme.bottomY)
        XCTAssertEqual(extreme.y(for: 0), extreme.bottomY - extreme.chartHeight / 2)
        XCTAssertEqual(extreme.y(for: limit), extreme.padding.top)
        XCTAssertEqual(LivelineMath.lerp(-limit, limit, speed: 0.5, deltaTime: 16.667), 0)
        XCTAssertEqual(layout.y(for: limit), layout.padding.top)
        XCTAssertEqual(layout.y(for: -limit), layout.bottomY)
    }

    func testDensityWithHugeBandwidthRemainsFiniteAndNonzero() throws {
        let profile = try XCTUnwrap(LivelineAdvancedMath.densityProfile(
            values: [0, 0], bandwidth: .greatestFiniteMagnitude))
        XCTAssertTrue(profile.samples.allSatisfy { $0.value.isFinite && $0.density.isFinite })
        XCTAssertTrue(profile.samples.contains { $0.density > 0 })
        XCTAssertEqual(profile.peakDensity, profile.samples.map(\.density).max())
        XCTAssertEqual(profile.samples.map(\.value), profile.samples.map(\.value).sorted())
    }

    func testDensityBandwidthOutOfScaleWithTinyObservationsKeepsItsRequestedDomain() throws {
        let tiny = Double.leastNonzeroMagnitude
        let profile = try XCTUnwrap(LivelineAdvancedMath.densityProfile(
            values: [tiny, tiny], bandwidth: 1))
        XCTAssertEqual(try XCTUnwrap(profile.samples.first).value, -2.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(profile.samples.last).value, 2.5, accuracy: 1e-12)
        XCTAssertEqual(profile.median, tiny)
        XCTAssertTrue(profile.samples.allSatisfy { $0.value.isFinite && $0.density.isFinite })
    }

    func testContourInspectionMapsExtremeFiniteCoordinatesToTheirMidpoint() throws {
        let maximum = Double.greatestFiniteMagnitude
        let samples = [
            LivelineContourSample(id: "a", x: -maximum, y: -maximum, value: 7),
            LivelineContourSample(id: "b", x: maximum, y: -maximum, value: 7),
            LivelineContourSample(id: "c", x: -maximum, y: maximum, value: 7),
            LivelineContourSample(id: "d", x: maximum, y: maximum, value: 7),
        ]
        let geometry = try XCTUnwrap(LivelineAdvancedLayout.contour(
            samples: samples, layout: layout, textScale: .standard))
        let sample = try XCTUnwrap(geometry.interpolatedSample(
            at: CGPoint(x: geometry.plot.midX, y: geometry.plot.midY), samples: samples))
        XCTAssertEqual(sample.x, 0)
        XCTAssertEqual(sample.y, 0)
        XCTAssertEqual(sample.value, 7)
    }

    func testPointFigureSymbolSamplingHandlesAnAccumulatedExtremeColumn() throws {
        let columns = LivelineAdvancedMath.pointFigureColumns(
            points: [.init(time: 0, value: 0), .init(time: 1, value: -4e18),
                     .init(time: 2, value: 4e18), .init(time: 3, value: 8e18)],
            boxSize: 1, reversalBoxes: 3)
        XCTAssertTrue(columns.isEmpty, "Accumulated unrepresentable columns must not be truncated.")
        let column = LivelinePointFigureColumn(
            index: 0, isRising: true, low: -4e18, high: 8e18, boxSize: 1)
        XCTAssertEqual(column.boxCount, Int.max)
        let geometry = LivelineAdvancedLayout.pointAndFigure(
            columns: [column], style: .init(boxSize: 1),
            layout: LivelineLayout(size: CGSize(width: 320, height: 240),
                                   padding: .init(top: 20, right: 20, bottom: 20, left: 20),
                                   minValue: -4e18, maxValue: 8e18, leftEdge: 0, rightEdge: 3),
            textScale: .standard)
        let indices = geometry.symbolIndices(for: column)
        XCTAssertLessThanOrEqual(indices.count, 2_048)
        XCTAssertEqual(indices.first, 0)
        XCTAssertEqual(indices.last, Int.max - 1)
        XCTAssertEqual(indices, indices.sorted())
    }

    func testSingletonExtremeFinancialPricesKeepFiniteDomains() throws {
        for price in [-Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude] {
            let depth = try XCTUnwrap(LivelineAdvancedLayout.marketDepth(
                levels: [.init(price: price, bidSize: 1)],
                layout: layout, textScale: .standard))
            let candle = try XCTUnwrap(LivelineAdvancedLayout.ohlcVolume(
                values: [.init(time: 1, open: price, high: price, low: price,
                               close: price, volume: 1)], style: .init(), layout: layout))
            for domain in [depth.priceDomain, candle.priceDomain] {
                XCTAssertTrue(domain.lowerBound.isFinite && domain.upperBound.isFinite)
                XCTAssertLessThan(domain.lowerBound, domain.upperBound)
                XCTAssertTrue(domain.contains(price))
            }
        }
    }
}
