import SwiftUI
import XCTest
@testable import Liveline

final class LivelineAdvancedHoverTests: XCTestCase {
    func testBumpHoverUsesMarkersOrTheConnectingLine() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 10, leftEdge: 4, rightEdge: 6)
        let config = LivelineChartConfiguration(scrub: true)
        // The last series crosses the viewport with both markers offscreen.
        for (times, showsPoints) in [([4.0, 6.0], true), ([4, 6], false), ([0, 10], true)] {
            let series = [LivelineRankSeries(
                id: "a", label: "A", points: times.map { .init(time: $0, rank: $0) })]
            let style = LivelineBumpStyle(showsPoints: showsPoints)
            let chart = LivelineChartContent.advanced(.bump(series, style))
            let prepared = LivelineChartPreparer.prepare(
                for: chart, hiddenSeries: [], leftEdge: 4, rightEdge: 6, config: config)
            func snapshot(_ location: CGPoint?) -> LivelineInteractionSnapshot {
                LivelineInteractionBuilder.snapshot(
                    content: chart, prepared: prepared, layout: layout,
                    palette: .resolve(accent: .blue, mode: .light, lineWidth: 2),
                    configuration: config, hiddenSeries: [],
                    behavior: chart.semantics().capabilities.hoverBehavior, targetLocation: location)
            }
            let full = snapshot(nil)
            XCTAssertEqual(full.targets.map(\.selection.hover.time), [4, 6])
            for target in full.targets {
                let point = target.selection.anchor
                XCTAssertEqual(
                    LivelineHoverResolver.resolve(location: point, snapshot: snapshot(point)),
                    target.selection.hover)
            }
            let geometry = try XCTUnwrap(LivelineAdvancedLayout.bump(
                series: series, style: style, layout: layout, textScale: .standard))
            let midpoint = CGPoint(x: geometry.x(time: 5), y: geometry.y(rank: 5))
            let frame = snapshot(midpoint)
            let hover = LivelineHoverResolver.resolve(location: midpoint, snapshot: frame)
            XCTAssertEqual(hover, LivelineHoverResolver.resolveSelection(location: midpoint, snapshot: frame)?.hover)
            if showsPoints && times == [4, 6] {
                XCTAssertNil(hover)
            } else {
                let hit = try XCTUnwrap(hover)
                XCTAssertEqual(hit.time, 5, accuracy: 0.001)
                XCTAssertEqual(hit.value, 5, accuracy: 0.001)
            }
        }
    }

    private var charts: [(chart: LivelineAdvancedChartContent, values: Int, times: Int)] {
        let style = LivelineRenkoStyle(brickSize: 1, showsWicks: true)
        let prices = [LivelinePoint(time: 0, value: 1), .init(time: 1, value: 9)]
        return [
            (.ecdf([
                .init(id: "a", label: "A", values: [5, 1, 2, 2, 3, .nan]),
                .init(id: "b", label: "B", values: [1, 2, 3, 4]),
            ], .init()), 1, 0),
            (.gantt([
                .init(id: "before", label: "Before", start: -2, end: -1, lane: 0),
                .init(id: "span", label: "Span", start: -1, end: 2, lane: 0),
                .init(id: "a", label: "A", start: 0.1, end: 0.4, lane: 0, progress: 0.75),
                .init(id: "b", label: "B", start: 0.1, end: 0.4, lane: 0),
                .init(id: "short", label: "Short", start: 0.5, end: 0.5, lane: 1),
                .init(id: "after", label: "After", start: 2, end: 3, lane: 1),
            ], .init()), 0, 2),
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
                func snapshot(_ location: CGPoint?, includeTargets: Bool = true) -> LivelineInteractionSnapshot {
                    LivelineInteractionBuilder.snapshot(
                        content: content, prepared: prepared, layout: layout,
                        palette: .resolve(accent: .blue, mode: .light, lineWidth: 2),
                        configuration: config, hiddenSeries: [],
                        behavior: content.semantics().capabilities.hoverBehavior,
                        includeTargets: includeTargets, targetLocation: location)
                }
                let full = snapshot(nil)
                XCTAssertGreaterThan(full.targets.count, 1)
                var probes = full.targets.map(\.selection.anchor)
                for x in stride(from: -8, through: 168, by: 8) {
                    for y in stride(from: -8, through: 120, by: 8) {
                        probes.append(CGPoint(x: x, y: y))
                    }
                }
                // Replay a whole burst against one frame, including a frame
                // drawn on a miss. A callback needs no tooltip text.
                let idle = snapshot(nil, includeTargets: false)
                XCTAssertTrue(idle.needsTargets(at: .zero))
                XCTAssertTrue(idle.hoverMarks.isEmpty)
                XCTAssertTrue(full.hoverMarks.isEmpty)
                let miss = snapshot(CGPoint(x: -100, y: -100))
                XCTAssertTrue(miss.targets.isEmpty)
                let first = snapshot(probes[0])
                if case .gantt = chart {
                    XCTAssertEqual(full.targets.map(\.selection.heading), ["Span", "A", "B", "Short"])
                    XCTAssertEqual(miss.hoverMarks.count, 4)
                    let tied = snapshot(full.targets[1].selection.anchor)
                    XCTAssertEqual(tied.targets.first?.selection.heading, "A")
                    XCTAssertEqual(tied.targets.first?.selection.rows.map(\.value), ["0.1", "0.4", 75.formatted() + "%"])
                }
                var hits = 0
                for point in probes {
                    let context = "\(chart.kind) RTL=\(rtl) at \(point)"
                    let expected = LivelineHoverResolver.resolveSelection(location: point, snapshot: full)
                    valueCalls = 0
                    timeCalls = 0
                    for frame in [miss, first] {
                        XCTAssertFalse(frame.needsTargets(at: point), context)
                        XCTAssertEqual(
                            LivelineHoverResolver.resolve(location: point, snapshot: frame),
                            expected?.hover, context)
                    }
                    XCTAssertEqual(valueCalls, 0, context)
                    XCTAssertEqual(timeCalls, 0, context)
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
                        XCTAssertNil(LivelineHoverResolver.resolveSelection(location: moved, snapshot: narrowed), context)
                        XCTAssertEqual(
                            LivelineHoverResolver.resolve(location: moved, snapshot: narrowed),
                            LivelineHoverResolver.resolve(location: moved, snapshot: full), context)
                    }
                }
                XCTAssertGreaterThan(hits, 0, "\(chart.kind)")
                if case .ternary = chart {
                    XCTAssertEqual(full.targets.map(\.selection.heading), ["A", "B", "C"])
                    let tied = snapshot(full.targets[1].selection.anchor)
                    XCTAssertEqual(tied.targets.first?.selection.heading, "B")
                    XCTAssertEqual(tied.targets.first?.selection.hover.time, 1)
                }
            }
        }
    }

    func testCloserMissDoesNotHideAnOverlappingLargerMarker() throws {
        let content = LivelineChartContent.advanced(.ternary([
            .init(id: "small", label: "Small", a: 1, b: 1, c: 1.1, magnitude: 0),
            .init(id: "large", label: "Large", a: 1, b: 1, c: 1, magnitude: 1),
        ], .init(pointSizeRange: 4...40)))
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 8, right: 8, bottom: 8, left: 8),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        var formatted: [Double] = []
        var config = LivelineChartConfiguration()
        config.scrub = true
        config.formatValue = { formatted.append($0); return String($0) }
        let prepared = LivelineChartPreparer.prepare(
            for: content, hiddenSeries: [], leftEdge: 0, rightEdge: 1, config: config)
        func snapshot(_ location: CGPoint?) -> LivelineInteractionSnapshot {
            LivelineInteractionBuilder.snapshot(
                content: content, prepared: prepared, layout: layout,
                palette: .resolve(accent: .blue, mode: .light, lineWidth: 2),
                configuration: config, hiddenSeries: [], behavior: .none, targetLocation: location)
        }
        let full = snapshot(nil)
        let small = try XCTUnwrap(full.targets.first?.selection.anchor)
        let large = try XCTUnwrap(full.targets.last?.selection.anchor)
        let dx = small.x - large.x
        let dy = small.y - large.y
        let distance = hypot(dx, dy)
        XCTAssertGreaterThan(distance, 0)
        XCTAssertLessThan(distance, 9)
        // A point 11 pt beyond the small center misses its 10 pt radius
        // while remaining within the large marker's 20 pt radius.
        let point = CGPoint(x: small.x + 11 * dx / distance, y: small.y + 11 * dy / distance)
        formatted.removeAll()
        let frame = snapshot(point)
        XCTAssertEqual(frame.targets.first?.selection.heading, "Large")
        XCTAssertEqual(LivelineHoverResolver.resolve(location: small, snapshot: frame)?.time, 0)
        XCTAssertEqual(LivelineHoverResolver.resolve(location: point, snapshot: frame)?.time, 1)
        XCTAssertEqual(formatted, [1])
    }
}
