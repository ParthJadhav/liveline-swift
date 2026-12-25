import SwiftUI
import XCTest
@testable import Liveline

final class LivelineAdvancedHoverTests: XCTestCase {
    private var charts: [(chart: LivelineAdvancedChartContent, values: Int, times: Int)] {
        let style = LivelineRenkoStyle(brickSize: 1, showsWicks: true)
        let prices = [LivelinePoint(time: 0, value: 1), .init(time: 1, value: 9)]
        return [
            (.ecdf([
                .init(id: "a", label: "A", values: [5, 1, 2, 2, 3, .nan]),
                .init(id: "b", label: "B", values: [1, 2, 3, 4]),
            ], .init()), 1, 0),
            (.ternary([
                .init(id: "a", label: "A", a: 1, b: 1, c: 1),
                .init(id: "b", label: "B", a: 1, b: 1, c: 1.1),
                .init(id: "c", label: "C", a: 1, b: 1, c: 1.1),
            ], .init()), 1, 0),
            (.marketDepth([
                .init(price: 13, askSize: 3), .init(price: 7, bidSize: 2),
                .init(price: 12, askSize: 2), .init(price: 10, bidSize: 1),
            ], .init(lineWidth: 20)), 2, 0),
            (.renko(.init(points: prices, style: style), style), 4, 1),
            (.parallelCoordinates([
                .init(id: "a", label: "A", values: [1, 4, 1]),
                .init(id: "b", label: "B", values: [4, 1, 4]),
                .init(id: "c", label: "C", values: [1, 2, 4]),
            ], .init()), 3, 0),
        ]
    }

    func testPointerMatchesFullSelectionAndFormatsOnlyTheWinner() {
        for (chart, values, times) in charts {
            let content = LivelineChartContent.advanced(chart).normalized()
            var valueCalls = 0
            var timeCalls = 0
            var config = LivelineChartConfiguration()
            config.scrub = true
            config.formatValue = { valueCalls += 1; return String($0) }
            config.formatTime = { timeCalls += 1; return String($0) }
            let prepared = LivelineChartPreparer.prepare(
                for: content, hiddenSeries: [], leftEdge: 0, rightEdge: 1, config: config)
            for rtl in [false, true] {
                let layout = LivelineLayout(
                    size: CGSize(width: 160, height: 112),
                    padding: .init(top: 8, right: 8, bottom: 8, left: 8),
                    minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 1, isRTL: rtl)
                func snapshot(_ location: CGPoint?) -> LivelineInteractionSnapshot {
                    LivelineInteractionBuilder.snapshot(
                        content: content, prepared: prepared, layout: layout,
                        palette: .resolve(accent: .blue, mode: .light, lineWidth: 2),
                        configuration: config, hiddenSeries: [],
                        behavior: content.semantics().capabilities.hoverBehavior,
                        targetLocation: location)
                }
                let full = snapshot(nil)
                XCTAssertGreaterThan(full.targets.count, 1)
                var probes = full.targets.map(\.selection.anchor)
                for x in stride(from: -8, through: 168, by: 8) {
                    for y in stride(from: -8, through: 120, by: 8) {
                        probes.append(CGPoint(x: x, y: y))
                    }
                }
                var hits = 0
                for point in probes {
                    let context = "\(content.kind) RTL=\(rtl) at \(point)"
                    let expected = LivelineHoverResolver.resolveSelection(location: point, snapshot: full)
                    valueCalls = 0
                    timeCalls = 0
                    let narrowed = snapshot(point)
                    let actual = LivelineHoverResolver.resolveSelection(location: point, snapshot: narrowed)
                    XCTAssertEqual(actual?.hover, expected?.hover, context)
                    XCTAssertEqual(actual?.anchor, expected?.anchor, context)
                    XCTAssertEqual(actual?.heading, expected?.heading, context)
                    XCTAssertEqual(actual?.rows.map(\.label), expected?.rows.map(\.label), context)
                    XCTAssertEqual(actual?.rows.map(\.value), expected?.rows.map(\.value), context)
                    XCTAssertEqual(actual?.rows.map(\.color), expected?.rows.map(\.color), context)
                    XCTAssertEqual(narrowed.targets.count, expected == nil ? 0 : 1, context)
                    XCTAssertEqual(valueCalls, expected == nil ? 0 : values, context)
                    XCTAssertEqual(timeCalls, expected == nil ? 0 : times, context)
                    if expected != nil {
                        hits += 1
                        let moved = CGPoint(x: point.x, y: point.y + 1)
                        XCTAssertTrue(narrowed.needsTargets(at: moved), context)
                        XCTAssertNil(LivelineHoverResolver.resolve(location: moved, snapshot: narrowed), context)
                    }
                }
                XCTAssertGreaterThan(hits, 0, "\(content.kind)")
                if case .ternary = chart {
                    XCTAssertEqual(full.targets.map(\.selection.heading), ["A", "B", "C"])
                    let tied = snapshot(full.targets[1].selection.anchor)
                    XCTAssertEqual(tied.targets.first?.selection.heading, "B")
                    XCTAssertEqual(tied.targets.first?.selection.hover.time, 1)
                }
            }
        }
    }
}
