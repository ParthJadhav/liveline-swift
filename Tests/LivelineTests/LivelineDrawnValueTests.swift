#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import Liveline

/// Reads drawn pixels back and checks that they sit where the data says.
@available(macOS 13, *)
final class LivelineDrawnValueTests: XCTestCase {
    private final class Drawn {
        var layout: LivelineLayout!
        var grid: [Double] = []
    }

    @MainActor
    private func draw(
        _ content: LivelineChartContent,
        frozenRightEdge: Double? = nil,
        now: Double,
        height: Double = 220,
        lineMode: Bool = false,
        hoverTime: Double? = nil,
        referenceValue: Double? = nil,
        window: Double = 30,
        settles: Bool = true,
        paused: Bool = false,
        fadeEffects: Bool = true,
        isRTL: Bool = false,
        state: LivelineRenderState = .init()
    ) throws -> (drawn: Drawn, image: NSBitmapImageRep) {
        let drawn = Drawn()
        let content = content.normalized()
        var config = LivelineChartConfiguration(theme: .light, style: .standard)
        config.zoomAndPan = true
        config.badge = true
        config.lineMode = lineMode
        config.fadeEffects = fadeEffects
        config.referenceLine = referenceValue.map { LivelineReferenceLine(value: $0) }
        let motion = LivelineMotionPolicy(
            isPaused: paused, requiresTimeline: !settles && !paused, settlesImmediately: settles && !paused
        )
        let view = Canvas { context, size in
            var hoverLocation: CGPoint?
            if let hoverTime {
                // Settle the layout first, so the pointer lands on the time it means.
                var measuring = context
                LivelineRenderer.draw(context: &measuring, state: state, input: .init(
                    content: content, semantics: content.semantics(activeWindow: window), accent: .blue, configuration: config,
                    motion: motion,
                    activeWindow: window, frozenRightEdge: frozenRightEdge, hiddenSeries: [], hoverLocation: nil,
                    timestamp: now, size: size, isRTL: isRTL
                ))
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                hoverLocation = state.interactionSnapshot.map { CGPoint(x: $0.layout.x(for: hoverTime), y: size.height / 2) }
            }
            LivelineRenderer.draw(context: &context, state: state, input: .init(
                content: content, semantics: content.semantics(activeWindow: window), accent: .blue, configuration: config,
                motion: motion,
                activeWindow: window, frozenRightEdge: frozenRightEdge, hiddenSeries: [], hoverLocation: hoverLocation,
                timestamp: now, size: size, isRTL: isRTL
            ))
            drawn.layout = state.interactionSnapshot?.layout
            drawn.grid = state.gridLabelAlphas.keys.sorted()
        }
        .frame(width: 360, height: height)
        .background(Color.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        return (drawn, NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)))
    }

    /// Rows where the series color was drawn in the column showing `time`.
    private func lineRows(_ image: NSBitmapImageRep, _ layout: LivelineLayout, at time: Double) -> [Int] {
        let x = Int(layout.x(for: time))
        return (0..<image.pixelsHigh).filter { y in
            guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
            return color.blueComponent - color.redComponent > 0.6
        }
    }

    /// Pixels that clearly differ in a strip down the plot, in red, the channel blue on white changes most.
    /// Repeated renders can vary a little along antialiased edges, so faint changes don't count.
    private func changedPixels(_ lhs: NSBitmapImageRep, _ rhs: NSBitmapImageRep) -> Int {
        func red(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> CGFloat {
            image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.redComponent ?? 0
        }
        return (0..<lhs.pixelsHigh).reduce(0) { count, y in
            count + (100..<148).filter { x in abs(red(lhs, x, y) - red(rhs, x, y)) > 0.1 }.count
        }
    }

    @MainActor
    func testPanningBackDoesNotDrawTheLiveValueOnOldSamples() throws {
        // 10 until t=90, then 100. Every sample in the panned window is 10.
        let data = stride(from: 0.0, through: 100, by: 4).map { LivelinePoint(time: $0, value: $0 < 90 ? 10 : 100) }
        let contents: [LivelineChartContent] = [
            .line(data: data, value: 100),
            .series([LivelineSeries(id: "a", data: data, value: 100, color: .blue)]),
        ]
        for content in contents {
            let (drawn, image) = try draw(content, frozenRightEdge: 58, now: 100)
            let expected = drawn.layout.y(for: 10)
            // 56 is the last visible sample, so 57 also proves the line reaches the edge.
            for time in [40.0, 52, 55, 57] {
                let rows = lineRows(image, drawn.layout, at: time)
                XCTAssertFalse(rows.isEmpty, "no line at t=\(time)")
                XCTAssertGreaterThan(CGFloat(rows.min() ?? 0), expected - 8, "the line left 10 at t=\(time)")
            }
        }

        // At the live edge the tip still carries the live value.
        let live = try draw(contents[0], now: 100)
        let tip = lineRows(live.image, live.drawn.layout, at: 99)
        XCTAssertLessThan(CGFloat(try XCTUnwrap(tip.min())), live.drawn.layout.y(for: 90))
    }

    @MainActor
    func testPannedLineHeadsForAnOffScaleSample() throws {
        // Flat at 10, then 1,000 at t=60. The window ends at 58 and is scaled for 10.
        let data = stride(from: 0.0, through: 100, by: 4).map { LivelinePoint(time: $0, value: $0 == 60 ? 1_000 : 10) }
        let (drawn, image) = try draw(.line(data: data, value: 10), frozenRightEdge: 58, now: 100)
        XCTAssertLessThan(drawn.layout.maxValue, 100)
        // Halfway to that sample the line has long left the plot through the top.
        XCTAssertFalse(lineRows(image, drawn.layout, at: 55).isEmpty)
        XCTAssertTrue(lineRows(image, drawn.layout, at: 57.8).isEmpty, "the line bent back into the plot")
    }

    @MainActor
    func testPannedCandleLineReachesTheEdge() throws {
        let candles = stride(from: 0.0, to: 100, by: 10).map {
            LivelineCandle(time: $0, open: 10, high: 12, low: 8, close: 10)
        }
        let ticks = stride(from: 0.0, through: 100, by: 8).map { LivelinePoint(time: $0, value: 10) }
        for lineData in [ticks, []] {
            let content = LivelineChartContent.candle(
                data: candles.map { .init(time: $0.time, value: $0.close) }, value: 100, candles: candles,
                candleWidth: 10, liveCandle: nil, lineData: lineData, lineValue: lineData.isEmpty ? nil : 100
            )
            // The last tick in view is 56 and the last candle's middle is 55.
            let (drawn, image) = try draw(content, frozenRightEdge: 63.5, now: 100, lineMode: true)
            for time in [50.0, 57, 60, 62.5] {
                let rows = lineRows(image, drawn.layout, at: time)
                XCTAssertFalse(rows.isEmpty, "no line at t=\(time) with \(lineData.count) ticks")
            }
        }
    }

    @MainActor
    func testScrubbingTheNewestSamplesOfAPannedChartKeepsTheGuide() throws {
        let data = stride(from: 0.0, through: 100, by: 4).map { LivelinePoint(time: $0, value: 10) }
        let candles = data.map { LivelineCandle(time: $0.time, open: 10, high: 12, low: 8, close: 10) }
        let contents: [(content: LivelineChartContent, lineMode: Bool)] = [
            (.line(data: data, value: 10), false),
            (.bars(data: data, style: .init()), false),
            (.candle(
                data: data, value: 10, candles: candles, candleWidth: 4, liveCandle: nil, lineData: data, lineValue: 10
            ), true),
        ]
        // The guide is the only thing drawn between the marks and the top of the plot.
        func guideIsVisible(_ entry: (content: LivelineChartContent, lineMode: Bool), at time: Double, rightEdge: Double?) throws -> Bool {
            let pixel = { (hover: Double?) throws -> NSColor in
                let (drawn, image) = try self.draw(
                    entry.content, frozenRightEdge: rightEdge, now: 100, lineMode: entry.lineMode, hoverTime: hover
                )
                let x = Int(drawn.layout.x(for: time)), y = Int(drawn.layout.padding.top) + 8
                return try XCTUnwrap(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
            }
            return try abs(pixel(time).brightnessComponent - pixel(nil).brightnessComponent) > 0.03
        }
        for (index, entry) in contents.enumerated() {
            XCTAssertTrue(try guideIsVisible(entry, at: 56, rightEdge: 58), "no guide on chart \(index)")
        }
        // At the live edge the guide still gives way to the live dot.
        XCTAssertFalse(try guideIsVisible(contents[0], at: 100, rightEdge: nil))
    }

    @MainActor
    func testScrubbingCandlesFadesOnlyTheNewerOnes() throws {
        let candles = stride(from: 0.0, to: 100, by: 5).map {
            LivelineCandle(time: $0, open: 8, high: 12, low: 8, close: 12)
        }
        let content = LivelineChartContent.candle(
            data: candles.map { .init(time: $0.time, value: $0.close) }, value: 12, candles: candles,
            candleWidth: 5, liveCandle: nil, lineData: [], lineValue: nil
        )
        for isRTL in [false, true] {
            for fadeEffects in [true, false] {
                // The window holds the candles from 30 to 55; the pointer is on the middle of the one at 45.
                let (drawn, still) = try draw(content, frozenRightEdge: 60, now: 100, fadeEffects: fadeEffects, isRTL: isRTL)
                let scrubbed = try draw(
                    content, frozenRightEdge: 60, now: 100, hoverTime: 47.5, fadeEffects: fadeEffects, isRTL: isRTL
                ).image
                // How much a candle's body lightens, low enough to miss the tooltip and beside its middle.
                func fade(ofCandleAt time: Double) throws -> CGFloat {
                    let x = Int(drawn.layout.x(for: time + 2.5)) + 4, y = Int(drawn.layout.y(for: 8.7))
                    let before = try XCTUnwrap(still.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)).redComponent
                    let after = try XCTUnwrap(scrubbed.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)).redComponent
                    XCTAssertLessThan(before, 0.5, "no candle at t=\(time), RTL \(isRTL)")
                    return after - before
                }
                let label = "RTL \(isRTL), fade effects \(fadeEffects)"
                XCTAssertEqual(try fade(ofCandleAt: 35), 0, accuracy: 0.03, "older candle, \(label)")
                XCTAssertEqual(try fade(ofCandleAt: 45), 0, accuracy: 0.03, "selected candle, \(label)")
                if fadeEffects {
                    XCTAssertGreaterThan(try fade(ofCandleAt: 55), 0.2, "newer candle, \(label)")
                } else {
                    XCTAssertEqual(try fade(ofCandleAt: 55), 0, accuracy: 0.03, "newer candle, \(label)")
                }
            }
        }
    }

    /// Samples near 100 up to t=60, then `live`. A window ending at 58 shows only the old ones.
    private func history(live: Double = 200, through end: Double = 100) -> [LivelinePoint] {
        stride(from: 0.0, through: end, by: 2).map { time in
            LivelinePoint(time: time, value: time > 60 ? live : 100 + 2 * sin(time / 3))
        }
    }

    private func series(_ data: [LivelinePoint], value: Double) -> LivelineChartContent {
        .series([
            LivelineSeries(id: "a", data: data, value: value, color: .blue),
            LivelineSeries(id: "b", data: data.map { .init(time: $0.time, value: $0.value + 1) }, value: value + 1, color: .red),
        ])
    }

    private func candles(_ data: [LivelinePoint], value: Double) -> LivelineChartContent {
        .candle(
            data: data, value: value,
            candles: data.map { .init(time: $0.time, open: $0.value, high: $0.value + 1, low: $0.value - 1, close: $0.value) },
            candleWidth: 2, liveCandle: nil, lineData: [], lineValue: nil
        )
    }

    private func ranges(_ data: [LivelinePoint]) -> LivelineChartContent {
        .range(data: data.map { .init(time: $0.time, lower: $0.value - 1, upper: $0.value + 1) }, style: .init())
    }

    @MainActor
    func testPanningBackFitsTheSamplesInView() throws {
        let data = history()
        let contents: [(name: String, content: LivelineChartContent)] = [
            ("line", .line(data: data, value: 200)),
            ("series", series(data, value: 200)),
            ("candle", candles(data, value: 200)),
            ("scatter", .scatter(data: data, value: 200, style: .init())),
            ("steps", .steps(data: data, value: 200, style: .init())),
            ("range", ranges(data)),
            ("box plots", .boxPlots(data: data.map {
                .init(
                    time: $0.time, minimum: $0.value - 2, lowerQuartile: $0.value - 1, median: $0.value,
                    upperQuartile: $0.value + 1, maximum: $0.value + 2
                )
            }, style: .init())),
            ("error bars", .errorBars(data: data.map {
                .init(time: $0.time, value: $0.value, lower: $0.value - 1, upper: $0.value + 1)
            }, style: .init())),
            ("dumbbells", .dumbbells(data: data.map {
                .init(time: $0.time, start: $0.value - 1, end: $0.value + 1)
            }, style: .init())),
        ]
        for (name, content) in contents {
            let layout = try XCTUnwrap(draw(content, frozenRightEdge: 58, now: 100).drawn.layout)
            XCTAssertLessThan(layout.maxValue, 110, name)
            XCTAssertGreaterThan(layout.minValue, 90, name)
        }

        // Marks that grow from zero keep their baseline and still fill the plot.
        let fromZero: [(name: String, content: LivelineChartContent)] = [
            ("bars", .bars(data: data, style: .init())),
            ("lollipops", .lollipops(data: data, style: .init())),
            ("stacked bars", .stackedBars(data: data.map { .init(time: $0.time, values: [$0.value / 2, $0.value / 2]) }, style: .init())),
        ]
        for (name, content) in fromZero {
            let layout = try XCTUnwrap(draw(content, frozenRightEdge: 58, now: 100).drawn.layout)
            XCTAssertLessThan(layout.maxValue, 120, name)
            XCTAssertLessThanOrEqual(layout.minValue, 0, name)
        }
    }

    @MainActor
    func testNewLiveValuesDoNotMoveAFrozenScale() throws {
        let charts: [([LivelinePoint], Double) -> LivelineChartContent] = [
            { .line(data: $0, value: $1) },
            { self.series($0, value: $1) },
            { data, _ in .bars(data: data, style: .init()) },
            { data, _ in self.ranges(data) },
        ]
        for (index, chart) in charts.enumerated() {
            let state = LivelineRenderState()
            let before = try XCTUnwrap(draw(chart(history(), 200), frozenRightEdge: 58, now: 100, state: state).drawn.layout)
            let grown = history(live: 900, through: 104)
            let after = try XCTUnwrap(draw(chart(grown, 900), frozenRightEdge: 58, now: 104, state: state).drawn.layout)
            XCTAssertEqual(before.minValue, after.minValue, accuracy: 1e-9, "chart \(index)")
            XCTAssertEqual(before.maxValue, after.maxValue, accuracy: 1e-9, "chart \(index)")
        }
    }

    @MainActor
    func testAFrozenScaleStillReachesTheReferenceLine() throws {
        let data = history()
        for content in [.line(data: data, value: 200), series(data, value: 200), ranges(data)] {
            let layout = try XCTUnwrap(draw(content, frozenRightEdge: 58, now: 100, referenceValue: 150).drawn.layout)
            XCTAssertGreaterThan(layout.maxValue, 150)
            XCTAssertLessThan(layout.maxValue, 170)
        }
    }

    @MainActor
    func testTheScaleIncludesTheLiveValueAgainAtTheLiveEdge() throws {
        // Every sample is near 100, so only the live value can take the scale to 200.
        let data = history(live: 100)
        for content in [.line(data: data, value: 200), series(data, value: 200), candles(data, value: 200)] {
            let state = LivelineRenderState()
            // 101 is panned, but not far enough to put the live edge out of view.
            for (edge, reachesLive) in [(58.0, false), (101, true), (58, false), (nil, true)] as [(Double?, Bool)] {
                let layout = try XCTUnwrap(draw(content, frozenRightEdge: edge, now: 100, state: state).drawn.layout)
                XCTAssertEqual(layout.maxValue > 200, reachesLive, "right edge \(String(describing: edge))")
            }
        }
    }

    @MainActor
    func testTheLiveEdgeLeavingAFrozenWindowRefitsTheScale() throws {
        // Neither the data nor the window changes; only the clock moves past the edge.
        let data = history(live: 100)
        for content in [.line(data: data, value: 200), series(data, value: 200)] {
            let state = LivelineRenderState()
            // A chart's first frame clears its caches, so the second is the one that fills them.
            for (now, reachesLive) in [(100.5, true), (101, true), (103, false)] {
                let layout = try XCTUnwrap(draw(content, frozenRightEdge: 102, now: now, state: state).drawn.layout)
                XCTAssertEqual(layout.maxValue > 200, reachesLive, "t=\(now)")
            }
        }
    }

    @MainActor
    func testFollowingAShortWindowKeepsTheLiveValueInScale() throws {
        // The eased edge trails the clock by more than a short window's buffer.
        for chart in [{ .line(data: $0, value: 200) }, { self.series($0, value: 200) }] as [([LivelinePoint]) -> LivelineChartContent] {
            let state = LivelineRenderState()
            for frame in 540..<580 {
                let data = (0...frame).map { LivelinePoint(time: Double($0) / 60, value: 100) }
                let now = Double(frame) / 60
                let layout = try XCTUnwrap(draw(chart(data), now: now, window: 0.2, settles: false, state: state).drawn.layout)
                if frame == 579 { XCTAssertLessThan(layout.rightEdge, now) }
                XCTAssertGreaterThan(layout.maxValue, 200, "frame \(frame)")
            }
        }
    }

    @MainActor
    func testAnOffScaleLivePriceLeavesNoGuideOnAPannedChart() throws {
        let data = history(live: 100)
        let contents: [(Double) -> LivelineChartContent] = [
            { .line(data: data, value: $0) },
            { .series([LivelineSeries(id: "a", data: data, value: $0, color: .blue)]) },
        ]
        for content in contents {
            func picture(_ value: Double) throws -> NSBitmapImageRep {
                try draw(content(value), frozenRightEdge: 58, now: 100).image
            }
            // A guide held at the plot's edge would sit at the top for 200 and the bottom for 0.
            XCTAssertLessThan(changedPixels(try picture(200), try picture(0)), 8)
            // A live price the scale reaches is still marked.
            XCTAssertGreaterThan(changedPixels(try picture(200), try picture(101)), 12)
        }
    }

    @MainActor
    func testFollowingKeepsTheGuideWhileTheScaleCatchesUpWithAJump() throws {
        // On a short window the eased edge trails the clock, but the chart never left live.
        let charts: [(window: Double, content: ([LivelinePoint], Double) -> LivelineChartContent)] = [
            (0.2, { .line(data: $0, value: $1) }),
            (1, { .series([LivelineSeries(id: "a", data: $0, value: $1, color: .blue)]) }),
        ]
        for (index, chart) in charts.enumerated() {
            let state = LivelineRenderState()
            let jump = 640
            for frame in 540..<(jump + 4) {
                let data = (0...frame).map { LivelinePoint(time: Double($0) / 60, value: $0 < jump ? 100 : 200) }
                let now = Double(frame) / 60
                let (drawn, image) = try draw(
                    chart.content(data, data[frame].value), now: now, window: chart.window, settles: false, state: state
                )
                guard frame >= jump else { continue }
                let layout = try XCTUnwrap(drawn.layout)
                XCTAssertLessThan(layout.rightEdge, now, "chart \(index)")
                // A line's guide follows the eased price; a series draws it at its value.
                let price = try index == 0 ? XCTUnwrap(state.smoothValue) : 200
                XCTAssertLessThan(layout.maxValue, price, "chart \(index)")
                // Until the scale reaches the price, its guide waits at the top of the plot.
                let top = Int(layout.padding.top)
                let dashes = (100..<148).filter { x in
                    guard let color = image.colorAt(x: x, y: top)?.usingColorSpace(.deviceRGB) else { return false }
                    return color.blueComponent - color.redComponent > 0.1
                }
                XCTAssertGreaterThan(dashes.count, 12, "chart \(index), \(frame - jump) frames after the jump")
            }
        }
    }

    /// Samples near 100 that reach 200 for the last ten seconds, so a live window holds both.
    private func recentJump() -> [LivelinePoint] {
        stride(from: 0.0, through: 100, by: 2).map { LivelinePoint(time: $0, value: $0 > 90 ? 200 : 100 + 2 * sin($0 / 3)) }
    }

    @MainActor
    func testReturningToLiveWhilePausedBringsTheLiveValueBackIntoScale() throws {
        let data = recentJump()
        let contents: [(name: String, content: LivelineChartContent)] = [
            ("line", .line(data: data, value: 200)),
            ("series", series(data, value: 200)),
            ("candle", candles(data, value: 200)),
            ("range", ranges(data)),
        ]
        for (name, content) in contents {
            let state = LivelineRenderState()
            _ = try draw(content, now: 100, state: state)
            XCTAssertLessThan(try draw(content, frozenRightEdge: 58, now: 100, state: state).drawn.layout.maxValue, 110, name)
            let paused = try draw(content, frozenRightEdge: 58, now: 101, paused: true, state: state).drawn
            XCTAssertLessThan(paused.layout.maxValue, 110, name)

            let live = try draw(content, now: 102, paused: true, state: state).drawn
            XCTAssertGreaterThan(live.layout.maxValue, 200, name)
            // No later frame fades the grid in, so it has to arrive with the scale.
            let spacing = try XCTUnwrap(zip(live.grid.dropFirst(), live.grid).map { $0 - $1 }.min())
            XCTAssertGreaterThan(spacing, 4, "\(name): lines of the old scale are left")
            XCTAssertEqual(state.gridLabelAlphas.values.max(), 1, name)
        }
    }

    @MainActor
    func testPausingWhileReturningToLiveStillReachesTheLiveValue() throws {
        let data = recentJump()
        for content in [.line(data: data, value: 200), series(data, value: 200)] {
            let state = LivelineRenderState()
            _ = try draw(content, now: 100, state: state)
            _ = try draw(content, frozenRightEdge: 58, now: 100, state: state)
            for frame in 1...2 {
                let easing = try draw(content, now: 100 + Double(frame) / 60, settles: false, state: state).drawn
                XCTAssertLessThan(easing.layout.maxValue, 200)
            }
            let live = try draw(content, now: 100.05, paused: true, state: state).drawn
            XCTAssertGreaterThan(live.layout.maxValue, 200)
        }
    }

    @MainActor
    func testPanningAPausedChartFitsTheSamplesInView() throws {
        // 100, then 150, then 200, each long enough to fill a window.
        let data = stride(from: 0.0, through: 130, by: 2).map {
            LivelinePoint(time: $0, value: ($0 <= 50 ? 100 : $0 <= 90 ? 150 : 200) + sin($0 / 3))
        }
        for content in [.line(data: data, value: 200), series(data, value: 200), ranges(data)] {
            let state = LivelineRenderState()
            _ = try draw(content, now: 130, state: state)
            for (edge, expected) in [(48.0, 100.0), (88, 150), (48, 100)] {
                let layout = try XCTUnwrap(draw(content, frozenRightEdge: edge, now: 130, paused: true, state: state).drawn.layout)
                XCTAssertGreaterThan(layout.minValue, expected - 10, "right edge \(edge)")
                XCTAssertLessThan(layout.maxValue, expected + 10, "right edge \(edge)")
            }
        }
    }

    @MainActor
    func testPausingAtTheLiveEdgeHoldsTheScale() throws {
        let data = recentJump()
        let state = LivelineRenderState()
        // Pan away and back first: once the scale has caught up, a pause freezes it as before.
        for edge in [nil, 58.0, nil] {
            _ = try draw(.line(data: data, value: 200), frozenRightEdge: edge, now: 100, state: state)
        }
        let jumped = LivelineChartContent.line(data: data, value: 400)
        let easing = try XCTUnwrap(draw(jumped, now: 100 + 1 / 60, settles: false, state: state).drawn.layout)
        let held = try XCTUnwrap(draw(jumped, now: 101, paused: true, state: state).drawn.layout)
        // The next eased frame would move the top by several units.
        XCTAssertEqual(held.maxValue, easing.maxValue, accuracy: 1)
        XCTAssertEqual(held.minValue, easing.minValue, accuracy: 1)
    }

    @MainActor
    func testVerySmallValuesUseThePlotHeight() throws {
        let data = (0...30).map { LivelinePoint(time: Double($0), value: 0.00002 + 0.00001 * sin(Double($0) / 3)) }
        let layout = try XCTUnwrap(draw(.line(data: data, value: data[30].value), now: 30).drawn.layout)
        let rows = data.map { layout.y(for: $0.value) }
        XCTAssertGreaterThan(try XCTUnwrap(rows.max()) - XCTUnwrap(rows.min()), layout.chartHeight * 0.5)
    }

    @MainActor
    func testGridReachesTheTopWhileALiveValueClimbs() throws {
        for height in [400.0, 600, 1_000] {
            let state = LivelineRenderState()
            for top in [50.0, 100, 130, 160, 175] {
                let data = (0...30).map { LivelinePoint(time: Double($0), value: Double($0) / 30 * top) }
                let drawn = try draw(.line(data: data, value: top), now: 30, height: height, state: state).drawn
                let highest = try XCTUnwrap(drawn.grid.max())
                XCTAssertLessThanOrEqual(
                    drawn.layout.maxValue - highest, state.gridInterval,
                    "no grid line above \(highest) of \(drawn.layout.maxValue) at \(height)pt"
                )
            }
        }
    }

    /// Every chart that connects its samples, each reaching `value(time)` at the top of its marks.
    private func connected(_ data: [LivelinePoint], value: Double) -> [(name: String, content: LivelineChartContent)] {
        let steps = LivelineStepPosition.allCases.map { position in
            ("steps \(position)", LivelineChartContent.steps(data: data, value: value, style: .init(position: position)))
        }
        return [
            ("line", .line(data: data, value: value)),
            ("series", .series([LivelineSeries(id: "a", data: data, value: value, color: .blue)])),
            ("range", .range(data: data.map { .init(time: $0.time, lower: $0.value - 1, upper: $0.value) }, style: .init())),
            ("stacked areas", .stackedAreas(
                data: data.map { .init(time: $0.time, values: [$0.value / 2, $0.value / 2]) },
                style: .init(colors: [.blue], boundaryLineWidth: 2)
            )),
        ] + steps
    }

    /// What one of those charts shows between samples 60 s apart whose value is a tenth of their time.
    private func shownValue(_ name: String, at time: Double) -> Double {
        let before = (time / 60).rounded(.down) * 60
        switch name {
        case "steps leading": return (before + 60) / 10
        case "steps center": return (time - before < 30 ? before : before + 60) / 10
        case "steps trailing": return before / 10
        default: return time / 10
        }
    }

    @MainActor
    private func assertDrawn(
        _ entry: (name: String, content: LivelineChartContent), at times: [Double], rightEdge: Double, window: Double,
        isRTL: Bool, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        // The past edge fades out by default, which would hide the pixels read here.
        let (drawn, image) = try draw(
            entry.content, frozenRightEdge: rightEdge, now: 3_000, window: window, fadeEffects: false, isRTL: isRTL
        )
        for time in times {
            let expected = drawn.layout.y(for: shownValue(entry.name, at: time))
            let distance = lineRows(image, drawn.layout, at: time).map { abs(CGFloat($0) + 0.5 - expected) }.min()
            XCTAssertLessThan(distance ?? .infinity, 3, "\(entry.name) at t=\(time), RTL \(isRTL)", file: file, line: line)
            XCTAssertGreaterThan(expected, drawn.layout.padding.top, "\(entry.name) left the plot", file: file, line: line)
            XCTAssertLessThan(expected, drawn.layout.bottomY, "\(entry.name) left the plot", file: file, line: line)
        }
    }

    /// One sample a minute, rising by 6 a time.
    private var sparse: [LivelinePoint] {
        stride(from: 0.0, through: 3_000, by: 60).map { LivelinePoint(time: $0, value: $0 / 10) }
    }

    @MainActor
    func testSparseSamplesAreDrawnFromTheLeftEdge() throws {
        for entry in connected(sparse, value: 300) {
            for isRTL in [false, true] {
                // The plot opens at 605, five seconds after a sample and 55 before the next.
                try assertDrawn(entry, at: [610, 625, 655, 700], rightEdge: 1_205, window: 600, isRTL: isRTL)
                // Only the sample at 660 is in view.
                try assertDrawn(entry, at: [618, 634, 655], rightEdge: 675, window: 60, isRTL: isRTL)
            }
        }
    }

    @MainActor
    func testAPlotBetweenTwoSamplesIsCrossed() throws {
        for entry in connected(sparse, value: 300) {
            for isRTL in [false, true] {
                try assertDrawn(entry, at: [612, 625, 634, 648], rightEdge: 650, window: 40, isRTL: isRTL)
                // The sample at 600 is still within the 2 s a line always reads back.
                try assertDrawn(entry, at: [603, 625, 638], rightEdge: 641, window: 40, isRTL: isRTL)
            }
        }
    }

    @MainActor
    func testASeriesWhoseFirstSampleIsTheOnlyOneInViewIsDrawn() throws {
        // Panned back to where both series begin; the sparse one's next sample is past the right edge.
        let everySecond = (0...3_000).map { LivelinePoint(time: Double($0), value: Double($0 % 6)) }
        let content = LivelineChartContent.series([
            LivelineSeries(id: "every second", data: everySecond, value: 0, color: .red),
            LivelineSeries(id: "sparse", data: sparse, value: 300, color: .blue),
        ])
        for isRTL in [false, true] {
            try assertDrawn(("series", content), at: [4, 15, 26], rightEdge: 30, window: 30, isRTL: isRTL)
        }
    }

    @MainActor
    func testASeriesHasNoEndpointDotOutsideThePlot() throws {
        // The only sample within reach, at 600, is a second before the plot.
        let content = LivelineChartContent.series([LivelineSeries(id: "a", data: sparse, value: 300, color: .blue)])
        for isRTL in [false, true] {
            let (drawn, image) = try draw(
                content, frozenRightEdge: 641, now: 3_000, window: 40, fadeEffects: false, isRTL: isRTL
            )
            XCTAssertTrue(lineRows(image, drawn.layout, at: 600).isEmpty, "RTL \(isRTL)")
        }
    }

    @MainActor
    func testALineHoldsTheLiveValueAcrossAWindowWithoutSamples() throws {
        let data = [LivelinePoint(time: 0, value: 10), LivelinePoint(time: 10, value: 10)]
        for content in [
            .line(data: data, value: 12), .series([LivelineSeries(id: "a", data: data, value: 12, color: .blue)]),
        ] as [LivelineChartContent] {
            let (drawn, image) = try draw(content, now: 50, fadeEffects: false)
            XCTAssertGreaterThan(drawn.layout.leftEdge, 12)
            for time in [drawn.layout.leftEdge + 1, 35, 48] {
                let distance = lineRows(image, drawn.layout, at: time).map { abs(CGFloat($0) + 0.5 - drawn.layout.y(for: 12)) }.min()
                XCTAssertLessThan(distance ?? .infinity, 3, "t=\(time)")
            }
        }
    }

    @MainActor
    func testNothingIsDrawnPastTheLastSampleOfAPannedChart() throws {
        // Every sample is older than the window, and the live edge is out of view.
        let data = stride(from: 0.0, through: 600, by: 60).map { LivelinePoint(time: $0, value: $0 / 10) }
        for (name, content) in connected(data, value: 60) {
            let (drawn, image) = try draw(content, frozenRightEdge: 680, now: 700, window: 60, fadeEffects: false)
            for time in [622.0, 650, 678] {
                XCTAssertTrue(lineRows(image, drawn.layout, at: time).isEmpty, "\(name) at t=\(time)")
            }
        }
    }

    /// What `onHover` reports and the tooltip selects with the pointer at `time`.
    @MainActor
    private func hover(
        _ content: LivelineChartContent, at time: Double, rightEdge: Double, window: Double, lineMode: Bool = false,
        isRTL: Bool = false
    ) throws -> (point: LivelineHoverPoint?, tooltip: LivelineTooltipSelection?, layout: LivelineLayout) {
        let state = LivelineRenderState()
        _ = try draw(
            content, frozenRightEdge: rightEdge, now: 3_000, lineMode: lineMode, hoverTime: time, window: window,
            isRTL: isRTL, state: state
        )
        let snapshot = try XCTUnwrap(state.interactionSnapshot)
        let location = CGPoint(x: snapshot.layout.x(for: time), y: 100)
        return (
            LivelineHoverResolver.resolve(location: location, snapshot: snapshot),
            LivelineHoverResolver.resolveSelection(location: location, snapshot: snapshot),
            snapshot.layout
        )
    }

    @MainActor
    func testHoverFollowsTheStretchCarriedInFromBeforeThePlot() throws {
        for (name, content) in connected(sparse, value: 300) {
            let opening = try hover(content, at: 612, rightEdge: 1_205, window: 600)
            XCTAssertEqual(opening.tooltip?.hover.time, 660, "\(name): the tooltip left the samples in view")
            let crossing = try hover(content, at: 630, rightEdge: 650, window: 40)
            XCTAssertNotEqual(crossing.tooltip?.hover.time, 600, name)
            guard ["line", "series", "range"].contains(name) else {
                XCTAssertNil(crossing.point, "\(name) has no sample in view to select")
                continue
            }
            // A range reports its middle, half a unit below the top.
            let offset = name == "range" ? 0.5 : 0
            XCTAssertEqual(try XCTUnwrap(opening.point).value, 61.2 - offset, accuracy: 0.05, name)
            XCTAssertEqual(try XCTUnwrap(crossing.point).value, 63 - offset, accuracy: 0.05, name)
        }

        // A tooltip on a frequent series reads a sparse one off its line, not off its next sample.
        let frequent = stride(from: 0.0, through: 3_000, by: 10).map { LivelinePoint(time: $0, value: 100) }
        let mixed = LivelineChartContent.series([
            LivelineSeries(id: "frequent", data: frequent, value: 100, color: .red),
            LivelineSeries(id: "sparse", data: sparse, value: 300, color: .blue),
        ])
        let rows = try XCTUnwrap(hover(mixed, at: 630, rightEdge: 1_205, window: 600).tooltip).rows
        XCTAssertEqual(rows.map(\.label), ["frequent", "sparse"])
        XCTAssertEqual(rows.last?.value, LivelineChartConfiguration().formatValue(63))
    }

    @MainActor
    func testHoverNeverSelectsASampleJustBeforeThePlot() throws {
        for isRTL in [false, true] {
            for (name, content) in connected(sparse, value: 300) {
                // The plot opens at 601, a second after a sample and 59 before the next.
                let only = try hover(content, at: 603, rightEdge: 641, window: 40, isRTL: isRTL)
                XCTAssertTrue(only.tooltip?.rows.isEmpty ?? true, "\(name) has no sample in view to select, RTL \(isRTL)")
                if ["line", "series", "range"].contains(name) {
                    let value = name == "range" ? 59.8 : 60.3
                    for point in [only.point, only.tooltip?.hover] {
                        XCTAssertEqual(try XCTUnwrap(point).time, 603, accuracy: 0.01, name)
                        XCTAssertEqual(try XCTUnwrap(point).value, value, accuracy: 0.01, name)
                    }
                } else {
                    XCTAssertNil(only.point, name)
                    XCTAssertNil(only.tooltip, name)
                }
                // With one in view, that is the sample to select, however far the pointer is from it.
                let next = try hover(content, at: 603, rightEdge: 671, window: 70, isRTL: isRTL)
                XCTAssertEqual(next.tooltip?.hover.time, 660, "\(name), RTL \(isRTL)")
            }

            // Every 5 s, as the plot scrolls from one sample to the next.
            let data = stride(from: 0.0, through: 300, by: 5).map { LivelinePoint(time: $0, value: $0 / 10) }
            for (name, content) in connected(data, value: 30) {
                for rightEdge in stride(from: 130.0, to: 135, by: 0.5) {
                    let (point, tooltip, layout) = try hover(content, at: rightEdge - 29.9, rightEdge: rightEdge, window: 30, isRTL: isRTL)
                    let selected = try XCTUnwrap(tooltip)
                    XCTAssertFalse(selected.rows.isEmpty, name)
                    for x in [selected.anchor.x, selected.hover.x, try XCTUnwrap(point).x] {
                        XCTAssertGreaterThanOrEqual(x, layout.plotLeftX - 0.01, "\(name) up to \(rightEdge), RTL \(isRTL)")
                        XCTAssertLessThanOrEqual(x, layout.rightX + 0.01, "\(name) up to \(rightEdge), RTL \(isRTL)")
                    }
                }
            }
        }
    }

    /// Every chart that draws a separate mark for each sample, 10 high.
    private func discrete(at times: [Double]) -> [(name: String, content: LivelineChartContent)] {
        let data = times.map { LivelinePoint(time: $0, value: 10) }
        return [
            ("bars", .bars(data: data, style: .init())),
            ("scatter", .scatter(data: data, value: 10, style: .init())),
            ("lollipops", .lollipops(data: data, style: .init())),
            ("bubbles", .bubbles(data: times.map { .init(time: $0, value: 10, magnitude: 2) }, style: .init())),
            ("box plots", .boxPlots(
                data: times.map {
                    .init(time: $0, minimum: 8, lowerQuartile: 9, median: 10, upperQuartile: 11, maximum: 12)
                },
                style: .init()
            )),
            ("waterfall", .waterfall(data: data, style: .init())),
            ("error bars", .errorBars(data: times.map { .init(time: $0, value: 10, lower: 9, upper: 11) }, style: .init())),
            ("dumbbells", .dumbbells(data: times.map { .init(time: $0, start: 8, end: 10) }, style: .init())),
            ("stacked bars", .stackedBars(data: times.map { .init(time: $0, values: [4, 6]) }, style: .init())),
        ]
    }

    @MainActor
    func testHoverNeverSelectsAMarkJustBeforeThePlot() throws {
        for isRTL in [false, true] {
            // The plot opens at 100, a second after a mark that is not drawn.
            for (name, content) in discrete(at: [99, 105, 110]) {
                let (point, tooltip, _) = try hover(content, at: 100.5, rightEdge: 110, window: 10, isRTL: isRTL)
                XCTAssertEqual(point?.time, 105, "\(name) hover, RTL \(isRTL)")
                XCTAssertEqual(tooltip?.hover.time, 105, "\(name) tooltip, RTL \(isRTL)")
                // A waterfall still counts the change before the plot.
                XCTAssertEqual(tooltip?.hover.value, name == "waterfall" ? 20 : 10, name)
            }
            // A mark on the edge is drawn, so it can be selected.
            for (name, content) in discrete(at: [99, 100, 105]) {
                let (point, tooltip, _) = try hover(content, at: 100.5, rightEdge: 110, window: 10, isRTL: isRTL)
                XCTAssertEqual(point?.time, 100, "\(name) hover, RTL \(isRTL)")
                XCTAssertEqual(tooltip?.hover.time, 100, "\(name) tooltip, RTL \(isRTL)")
            }
            for (name, content) in discrete(at: [99]) {
                let (point, tooltip, _) = try hover(content, at: 100.5, rightEdge: 110, window: 10, isRTL: isRTL)
                XCTAssertNil(point, "\(name) has no mark in view to select, RTL \(isRTL)")
                XCTAssertNil(tooltip, "\(name) has no mark in view to select, RTL \(isRTL)")
            }
        }
    }

    @MainActor
    func testCandleTooltipsSelectOnlyWhatThePlotShows() throws {
        func content(_ times: [Double], width: Double, ticks: [Double] = []) -> LivelineChartContent {
            .candle(
                data: times.map { .init(time: $0, value: 10) }, value: 10,
                candles: times.map { .init(time: $0, open: 10, high: 12, low: 8, close: 10) },
                candleWidth: width, liveCandle: nil, lineData: ticks.map { .init(time: $0, value: 10) }, lineValue: nil
            )
        }
        for isRTL in [false, true] {
            // Ends at 99.5, before the plot opens at 100.
            let ended = try hover(content([98.5, 105, 109], width: 1), at: 100.5, rightEdge: 110, window: 10, isRTL: isRTL)
            XCTAssertEqual(ended.tooltip?.hover.time, 105.5, "RTL \(isRTL)")
            // Starts before the plot and reaches into it, so part of it is drawn.
            let entering = try hover(content([99, 105, 109], width: 4), at: 100.5, rightEdge: 110, window: 10, isRTL: isRTL)
            XCTAssertEqual(entering.tooltip?.hover.time, 101, "RTL \(isRTL)")

            let line = try hover(
                content([99, 105, 109], width: 4, ticks: [99, 105, 110]), at: 100.5, rightEdge: 110, window: 10,
                lineMode: true, isRTL: isRTL
            )
            XCTAssertEqual(line.tooltip?.hover.time, 105, "RTL \(isRTL)")
            XCTAssertEqual(try XCTUnwrap(line.point).time, 100.5, accuracy: 0.01, "the callback left the line, RTL \(isRTL)")
        }
    }

    @MainActor
    func testATooltipSelectsFromTheFirstSeriesWithASampleInThePlot() throws {
        // The first series has two samples just before the plot opens at 601, and none in it.
        let paused = [599.5, 600.5, 900].map { LivelinePoint(time: $0, value: 5) }
        let frequent = stride(from: 0.0, through: 3_000, by: 10).map { LivelinePoint(time: $0, value: 100) }
        let content = LivelineChartContent.series([
            LivelineSeries(id: "paused", data: paused, value: 5, color: .red),
            LivelineSeries(id: "frequent", data: frequent, value: 100, color: .blue),
        ])
        let tooltip = try XCTUnwrap(hover(content, at: 603, rightEdge: 641, window: 40).tooltip)
        XCTAssertEqual(tooltip.hover.time, 610)
        XCTAssertEqual(tooltip.rows.map(\.label), ["paused", "frequent"])
    }

    @MainActor
    func testTheGuideFollowsALineAcrossAWindowWithoutSamples() throws {
        let content = LivelineChartContent.line(data: sparse, value: 300)
        let hovered = try draw(content, frozenRightEdge: 650, now: 3_000, hoverTime: 640, window: 40)
        let idle = try draw(content, frozenRightEdge: 650, now: 3_000, window: 40)
        let x = Int(idle.drawn.layout.x(for: 640)), y = Int(idle.drawn.layout.padding.top) + 8
        let brightness = try [hovered, idle].map { try XCTUnwrap($0.image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)).brightnessComponent }
        XCTAssertGreaterThan(abs(brightness[0] - brightness[1]), 0.03)
    }

    /// Five bars in one lane, ten seconds apart and eight long.
    private let timelineItems = (0..<5).map {
        LivelineTimelineItem(id: "\($0)", label: "\($0)", start: Double($0) * 10, end: Double($0) * 10 + 8, lane: 0)
    }

    /// The default colors, one for each bar, and fewer than there are bars.
    private let timelineColors: [[Color]] = [[], [.red, .green, .blue, .orange, .purple], [.red, .green]]

    @MainActor
    func testTimelineBarsKeepTheirColorsWhenTheOldestLeavesTheWindow() throws {
        for colors in timelineColors {
            func color(ofBar index: Int, rightEdge: Double, window: Double, items: [LivelineTimelineItem]) throws -> [CGFloat] {
                let content = LivelineChartContent.timeline(data: items, style: .init(colors: colors, showsLabels: false))
                let (drawn, image) = try draw(content, frozenRightEdge: rightEdge, now: 100, window: window, fadeEffects: false)
                let x = Int(drawn.layout.x(for: Double(index) * 10 + 4))
                let y = Int(drawn.layout.padding.top + drawn.layout.chartHeight / 2)
                let pixel = try XCTUnwrap(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                return [pixel.redComponent, pixel.greenComponent, pixel.blueComponent]
            }
            func differs(_ lhs: [CGFloat], _ rhs: [CGFloat]) -> Bool {
                zip(lhs, rhs).contains { abs($0 - $1) > 0.02 }
            }
            let oldest = Array(timelineItems.prefix(4))
            let before = try (0..<4).map { try color(ofBar: $0, rightEdge: 39, window: 38, items: oldest) }
            for index in 1..<4 {
                XCTAssertTrue(differs(before[index - 1], before[index]), "bars \(index - 1) and \(index) look the same")
            }
            // Panned, on a shorter window, and with a newer bar pushing the oldest out.
            for (rightEdge, window, items) in [(47.0, 38.0, oldest), (39, 30, oldest), (49, 40, timelineItems)] {
                for index in 1..<4 {
                    let after = try color(ofBar: index, rightEdge: rightEdge, window: window, items: items)
                    XCTAssertFalse(
                        differs(before[index], after),
                        "bar \(index) went from \(before[index]) to \(after) at \(rightEdge), \(colors.count) colors"
                    )
                }
            }
        }
    }

    @MainActor
    func testTimelineTooltipsKeepTheirColorsWhenTheOldestLeavesTheWindow() throws {
        for colors in timelineColors {
            let content = LivelineChartContent.timeline(data: timelineItems, style: .init(colors: colors))
            func tooltips(rightEdge: Double) throws -> [String?: [LivelineTooltipRow]] {
                let layout = try XCTUnwrap(draw(content, frozenRightEdge: rightEdge, now: 100, window: 38).drawn.layout)
                let configuration = LivelineChartConfiguration()
                let snapshot = LivelineInteractionBuilder.snapshot(
                    content: content,
                    prepared: LivelineChartPreparer.prepare(
                        for: content, hiddenSeries: [], leftEdge: layout.leftEdge, rightEdge: layout.rightEdge, config: configuration
                    ),
                    layout: layout, palette: .resolve(accent: .blue, mode: .light, lineWidth: 2),
                    configuration: configuration, hiddenSeries: [], behavior: .none
                )
                return Dictionary(uniqueKeysWithValues: snapshot.targets.map { ($0.selection.heading, $0.selection.rows) })
            }
            let before = try tooltips(rightEdge: 39), after = try tooltips(rightEdge: 47)
            XCTAssertNotNil(before["0"])
            XCTAssertNil(after["0"], "the oldest bar is still in view")
            for label in ["1", "2", "3"] {
                let rows = try (before: XCTUnwrap(before[label]), after: XCTUnwrap(after[label]))
                XCTAssertEqual(rows.before.map(\.value), rows.after.map(\.value))
                XCTAssertEqual(rows.before.map(\.color), rows.after.map(\.color), "bar \(label), \(colors.count) colors")
            }
        }
    }

    @MainActor
    func testTimelineBarsOutOfViewDoNotDelayTheReveal() throws {
        // One color throughout, so only the bars' widths can differ.
        func shownPixels(_ items: [LivelineTimelineItem], frames: Int) throws -> Int {
            let content = LivelineChartContent.timeline(data: items, style: .init(colors: [.blue], showsLabels: false))
            let state = LivelineRenderState()
            var shown = 0
            for frame in 0..<frames {
                let (drawn, image) = try draw(
                    content, frozenRightEdge: 49, now: 100 + Double(frame) / 60, settles: false, state: state
                )
                let y = Int(drawn.layout.padding.top + drawn.layout.chartHeight / 2)
                shown = (0..<image.pixelsWide).filter { x in
                    guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                    return color.blueComponent - color.redComponent > 0.6
                }.count
            }
            return shown
        }
        let inView = Array(timelineItems.suffix(3))
        let partway = try shownPixels(inView, frames: 8)
        XCTAssertGreaterThan(partway, 0)
        XCTAssertLessThan(partway, try shownPixels(inView, frames: 60))
        XCTAssertLessThan(abs(try shownPixels(timelineItems, frames: 8) - partway), 4)
    }
}
#endif
