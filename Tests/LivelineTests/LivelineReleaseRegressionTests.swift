import Combine
import SwiftUI
import XCTest
@testable import Liveline

final class LivelineReleaseRegressionTests: XCTestCase {
    private let layout = LivelineLayout(
        size: CGSize(width: 320, height: 240),
        padding: .init(top: 20, right: 20, bottom: 20, left: 20),
        minValue: 0, maxValue: 10, leftEdge: 4, rightEdge: 6)

    @MainActor
    func testLineUsesNewestValidObservationAndDateKeyPaths() {
        struct Reading { let date: Date; let price: Double }
        let data = [8.0, 4, 8, 12].enumerated().map {
            Reading(date: Date(timeIntervalSince1970: $1), price: $0 == 3 ? .nan : Double($0))
        }
        let line = LivelineChart(data, date: \.date, value: \.price)
        guard case let .line(points, value) = line.content else { return XCTFail("Expected line") }
        XCTAssertEqual(points.map(\.time), [4, 8])
        XCTAssertEqual(value, 2)
        XCTAssertEqual(LivelineChart(data: []).content.semantics().currentValue, 0)
        XCTAssertEqual(LivelineChart(data: points, value: 12).content.semantics().currentValue, 12)
    }

    @MainActor
    func testBatchesPublishOnlyFinalBoundedValues() {
        let stream = LivelineDataStream(capacity: 4, retention: 2)
        var updates: [[LivelinePoint]] = []
        let token = stream.$points.dropFirst().sink { updates.append($0) }
        defer { token.cancel() }
        stream.replace((0...100).reversed().map { .init(time: Double($0), value: Double($0)) })
        stream.append(contentsOf: [.init(time: 101, value: 9), .init(time: 100, value: 7)])
        XCTAssertEqual(updates.map { $0.map(\.value) }, [[98, 99, 100], [99, 7, 9]])
    }

    func testDecimalPriceGridsPreserveExactMovesAndRejectPartialTicks() {
        for end in [100.3, 99.7, 100.29999] {
            let prices = [LivelinePoint(time: 0, value: 100), .init(time: 1, value: end)]
            let expected = end == 100.29999 ? 2 : 3
            XCTAssertEqual(LivelineAdvancedMath.renkoBricks(points: prices, brickSize: 0.1).count, expected)
            XCTAssertEqual(LivelineAdvancedMath.pointFigureColumns(
                points: prices, boxSize: 0.1, reversalBoxes: 3).first?.boxCount, expected)
        }
    }

    func testCorrectedCandleReplacesEarlierVolume() {
        let original = LivelineCandleVolume(time: 10, open: 2, high: 4, low: 1, close: 3, volume: 5)
        var revision = original
        revision.volume = 17
        var extreme = original
        extreme.time = .greatestFiniteMagnitude
        let content = LivelineAdvancedChartContent.ohlcVolume([original, extreme, revision], .init()).normalized()
        guard case .ohlcVolume(let bars, _) = content else { return XCTFail("Expected OHLC") }
        XCTAssertEqual(bars.map(\.volume), [17, 5])
        XCTAssertEqual(bars.last?.time, LivelineScalar.maximumTimeMagnitude)
    }

    func testVisibleGanttHitAreaAndAudioScale() throws {
        let tasks = [LivelineGanttTask(id: "t", label: "Task", start: 0, end: 86_400, lane: 0, progress: 0.75)]
        let chart = LivelineAdvancedChartContent.gantt(tasks, .init(showsProgress: true))
        let target = try XCTUnwrap(LivelineAdvancedInteractionBuilder.targets(
            content: chart, layout: layout, palette: .resolve(accent: .blue, mode: .light, lineWidth: 2),
            configuration: .init(), targetLocation: nil, textScale: .standard).first)
        XCTAssertEqual(target.selection.anchor.x, 160, accuracy: 0.1)
        let audio = LivelineAdvancedAudioGraph.make(content: chart, visibleRange: 4...6)
        XCTAssertEqual(audio.series.flatMap(\.points).map(\.value), [1, 0.75])
        XCTAssertTrue(LivelineAdvancedAudioGraph.make(
            content: .horizon([.init(time: 1, value: 2)], .init()), visibleRange: nil).series.isEmpty)
    }

    func testSparseBumpUsesClippedLineInBothDirections() throws {
        let series = [LivelineRankSeries(id: "a", label: "A", points: [
            .init(time: 0, rank: 0), .init(time: 10, rank: 10)])]
        for rtl in [false, true] {
            var layout = layout
            layout.isRTL = rtl
            let style = LivelineBumpStyle(showsPoints: false)
            let geometry = try XCTUnwrap(LivelineAdvancedLayout.bump(
                series: series, style: style, layout: layout, textScale: .standard))
            let target = try XCTUnwrap(LivelineAdvancedInteractionBuilder.targets(
                content: .bump(series, style), layout: layout,
                palette: .resolve(accent: .blue, mode: .light, lineWidth: 2), configuration: .init(),
                targetLocation: CGPoint(x: geometry.x(time: 4.5), y: geometry.y(rank: 4.5)),
                textScale: .standard).first)
            XCTAssertEqual(target.selection.hover.value, 4.5, accuracy: 0.001)
            XCTAssertEqual(target.selection.hover.time, 4.5, accuracy: 0.001)
        }
    }

    func testAdvancedHoverCallbacksUseTooltipAnchorsAfterPointerMoves() throws {
        let candles = [
            LivelineCandle(time: 4.5, open: 2, high: 4, low: 1, close: 3),
            LivelineCandle(time: 5.5, open: 3, high: 8, low: 2, close: 7),
        ]
        let families: [LivelineAdvancedChartContent] = [
            .horizon([.init(time: 4.5, value: -3), .init(time: 5.5, value: 7)], .init()),
            .heikinAshi(.init(source: candles), .init()),
            .ohlcVolume(candles.map {
                .init(time: $0.time, open: $0.open, high: $0.high, low: $0.low, close: $0.close, volume: 5)
            }, .init()),
        ]
        let config = LivelineChartConfiguration(scrub: true)
        for family in families {
            let content = LivelineChartContent.advanced(family)
            let prepared = family.prepared(leftEdge: 4, rightEdge: 6, configuration: config)
            func snapshot(at location: CGPoint?, includeTargets: Bool = true) -> LivelineInteractionSnapshot {
                LivelineInteractionBuilder.snapshot(
                    content: content, prepared: prepared, layout: layout,
                    palette: .resolve(accent: .blue, mode: .dark, lineWidth: 2),
                    configuration: config, hiddenSeries: [],
                    behavior: content.semantics().capabilities.hoverBehavior,
                    includeTargets: includeTargets, targetLocation: location)
            }
            let first = CGPoint(x: layout.x(for: 4.6), y: 110)
            let last = CGPoint(x: layout.x(for: 5.4), y: 110)
            let idle = snapshot(at: nil, includeTargets: false)
            XCTAssertTrue(idle.needsTargets(at: first))
            let initial = snapshot(at: first)
            XCTAssertEqual(LivelineHoverResolver.resolve(location: first, snapshot: initial)?.time, 4.5)
            XCTAssertTrue(initial.needsTargets(at: last))
            XCTAssertNil(LivelineHoverResolver.resolve(location: last, snapshot: initial))
            for updated in [snapshot(at: last), snapshot(at: nil)] {
                let hover = try XCTUnwrap(LivelineHoverResolver.resolve(location: last, snapshot: updated))
                let tooltip = try XCTUnwrap(LivelineHoverResolver.resolveSelection(location: last, snapshot: updated))
                XCTAssertEqual(hover, tooltip.hover)
                XCTAssertEqual(hover.time, 5.5)
                XCTAssertEqual(CGPoint(x: hover.x, y: hover.y), tooltip.anchor)
                XCTAssertNil(LivelineHoverResolver.resolve(location: CGPoint(x: last.x, y: 0), snapshot: updated))
            }
        }
    }

    func testMarketDepthUsesThresholdPricesOnBothSidesAndInBothDirections() throws {
        let levels = [
            LivelineOrderBookLevel(price: 99, bidSize: 2), .init(price: 100, bidSize: 3),
            .init(price: 101, askSize: 3), .init(price: 102, askSize: 2),
        ]
        for rtl in [false, true] {
            var layout = layout
            layout.isRTL = rtl
            let depth = try XCTUnwrap(LivelineAdvancedLayout.marketDepth(
                levels: levels, layout: layout, textScale: .standard))
            let targets = LivelineAdvancedInteractionBuilder.targets(
                content: .marketDepth(levels, .init()), layout: layout,
                palette: .resolve(accent: .blue, mode: .dark, lineWidth: 2),
                configuration: .init(), targetLocation: nil, textScale: .standard)
            let snapshot = LivelineInteractionSnapshot(
                layout: layout, points: [], behavior: .none, isEnabled: true, targets: targets)
            for side in LivelineMarketDepthLayout.Side.allCases {
                let price = side == .bid ? 99.5 : 101.5
                let paths = try XCTUnwrap(depth.paths(for: side))
                XCTAssertTrue(paths.area.contains(depth.point(.init(time: price, value: 2))))
                XCTAssertFalse(paths.area.contains(depth.point(.init(time: price, value: 4))))
                for offset in [-0.4, 0, 0.4] {
                    let step = depth.point(.init(time: price + offset, value: 3))
                    let hover = try XCTUnwrap(LivelineHoverResolver.resolve(location: step, snapshot: snapshot))
                    XCTAssertEqual(hover.time, side == .bid ? 100 : 101)
                    XCTAssertEqual(hover.value, 3)
                }
                XCTAssertNil(LivelineHoverResolver.resolve(
                    location: depth.point(.init(time: price, value: 5)), snapshot: snapshot))
            }
        }
    }

    func testMarketDepthKeepsTheHighestStepBelowPriceLabels() throws {
        let scale = LivelineTextScale(factor: 1.8)
        let depth = try XCTUnwrap(LivelineAdvancedLayout.marketDepth(
            levels: [.init(price: 99.82, bidSize: 3)], layout: layout, textScale: scale))
        let point = try XCTUnwrap(depth.curve.bids.first)
        let labelY = try XCTUnwrap(depth.labelY)
        XCTAssertGreaterThan(depth.point(point).y - labelY, scale.scaled(12))
    }

    func testRTLNetworkAndTinyDistributionGeometry() throws {
        var rtl = layout
        rtl.isRTL = true
        let net = try XCTUnwrap(LivelineAdvancedLayout.network(
            nodes: [.init(id: "a", label: "A"), .init(id: "b", label: "B", group: "__0")],
            edges: [], style: .init(layout: .grid), layout: rtl, textScale: .standard))
        XCTAssertGreaterThan(net.placements[0].center.x, net.placements[1].center.x)
        XCTAssertNotEqual(net.placements[0].colorIndex, net.placements[1].colorIndex)
        let tiny = LivelineLayout(size: .init(width: 9, height: 9),
            padding: .init(top: 4, right: 4, bottom: 4, left: 4),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let violin = LivelineAdvancedLayout.violin(series: [], style: .init(), layout: tiny, textScale: .standard)
        XCTAssertTrue(violin.plot.minX.isFinite)
        XCTAssertGreaterThan(violin.bodyBottom, violin.plot.minY)
    }
}
