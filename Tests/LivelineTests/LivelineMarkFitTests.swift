#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import Liveline

/// The newest mark is drawn whole, positive marks stand on the time axis, and
/// axis labels, chips and in-chart labels stay readable at the edges.
@available(macOS 13, *)
@MainActor
final class LivelineMarkFitTests: XCTestCase {
    private struct Drawn {
        var layout: LivelineLayout
        var state: LivelineRenderState
        var image: NSBitmapImageRep
    }

    private let times = stride(from: 0.0, through: 100, by: 8).map { $0 }

    private func draw(
        _ content: LivelineChartContent,
        frozenRightEdge: Double? = nil,
        window: Double = 60,
        size: CGSize = CGSize(width: 480, height: 260),
        fadeEffects: Bool = false,
        padding: LivelinePadding? = nil,
        isRTL: Bool = false,
        textScale: LivelineTextScale = .standard,
        easingFrom previous: LivelineRenderState? = nil
    ) throws -> Drawn {
        let state = previous ?? LivelineRenderState()
        let content = content.normalized()
        var config = LivelineChartConfiguration(theme: .light, style: .standard, fadeEffects: fadeEffects)
        if let padding { config.padding = padding }
        let view = Canvas { context, size in
            LivelineRenderer.draw(context: &context, state: state, input: .init(
                content: content, semantics: content.semantics(activeWindow: window), accent: .blue, configuration: config,
                motion: LivelineMotionPolicy(isPaused: false, requiresTimeline: false, settlesImmediately: previous == nil),
                activeWindow: window, frozenRightEdge: frozenRightEdge, hiddenSeries: [], hoverLocation: nil,
                timestamp: previous == nil ? 0 : 1.0 / 60, size: size, textScale: textScale, isRTL: isRTL
            ))
        }
        .frame(width: size.width, height: size.height)
        .background(Color.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        return Drawn(layout: try XCTUnwrap(state.interactionSnapshot?.layout), state: state, image: image)
    }

    private func color(_ image: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> (red: CGFloat, blue: CGFloat) {
        let color = image.colorAt(x: Int(x), y: Int(y))?.usingColorSpace(.deviceRGB)
        return (color?.redComponent ?? 0, color?.blueComponent ?? 0)
    }

    private var bars: LivelineChartContent {
        .bars(data: times.map { LivelinePoint(time: $0, value: 10 + $0) }, style: .init())
    }

    // MARK: Newest mark

    func testTheNewestMarkIsInsideThePlotInBothReadingDirections() throws {
        let marks: [(name: String, content: LivelineChartContent, ratio: CGFloat, maximum: CGFloat)] = [
            ("bars", bars, 0.72, 48),
            ("wide bars", .bars(data: times.map { LivelinePoint(time: $0, value: 10) }, style: .init(widthRatio: 1)), 1, 48),
            ("stacked bars", .stackedBars(data: times.map { .init(time: $0, values: [2, 3]) }, style: .init()), 0.72, 48),
            ("waterfall", .waterfall(data: times.map { .init(time: $0, value: 2) }, style: .init()), 0.62, 48),
            ("box plots", .boxPlots(data: times.map {
                .init(time: $0, minimum: 1, lowerQuartile: 2, median: 3, upperQuartile: 4, maximum: 5)
            }, style: .init()), 0.55, 40),
            ("heatmap", heatmap, 0.9, .greatestFiniteMagnitude),
        ]
        let newest = try XCTUnwrap(times.last)
        for mark in marks {
            for isRTL in [false, true] {
                let layout = try draw(mark.content, isRTL: isRTL).layout
                let visible = times.filter { layout.visibleRange.contains($0) }
                let width = LivelineRenderer.bucketWidth(sortedTimes: visible, layout: layout, ratio: mark.ratio, maximum: mark.maximum)
                let message = "\(mark.name), \(isRTL ? "right to left" : "left to right")"
                XCTAssertGreaterThanOrEqual(layout.x(for: newest) - width / 2, layout.plotLeftX, message)
                XCTAssertLessThanOrEqual(layout.x(for: newest) + width / 2, layout.rightX, message)
            }
        }
    }

    private var heatmap: LivelineChartContent {
        .heatmap(data: times.flatMap { time in (0..<3).map { .init(time: time, row: $0, value: time) } }, style: .init())
    }

    func testTheNewestHeatmapCellIsInsideThePlot() throws {
        guard case let .heatmap(cells, style) = heatmap else { return XCTFail("not a heatmap") }
        for isRTL in [false, true] {
            let layout = try draw(heatmap, isRTL: isRTL).layout
            let geometry = LivelineRenderer.heatmapGeometry(
                cells: cells.filter { layout.visibleRange.contains($0.time) }, style: style, layout: layout,
                palette: LivelineRenderState().palette(accent: .blue, mode: .light, lineWidth: 2), reveal: 1
            )
            let rect = try XCTUnwrap(geometry.marks.last?.rect)
            XCTAssertGreaterThanOrEqual(rect.minX, layout.plotLeftX)
            XCTAssertLessThanOrEqual(rect.maxX, layout.rightX)
        }
    }

    func testRoomCountsTheSamplesLeftAfterItMovesThePlot() throws {
        // Two close samples at the left edge scroll out once the room is made,
        // which widens every bar.
        let data = [48.5, 49] + stride(from: 56.0, through: 100, by: 11)
        let content = LivelineChartContent.bars(data: data.map { LivelinePoint(time: $0, value: 5) }, style: .init())
        let layout = try draw(content, window: 52).layout
        let visible = data.filter { layout.visibleRange.contains($0) }
        let width = LivelineRenderer.bucketWidth(sortedTimes: visible, layout: layout, ratio: 0.72, maximum: 48)
        XCTAssertGreaterThan(width, 20)
        XCTAssertLessThanOrEqual(layout.x(for: 100) + width / 2, layout.rightX)
    }

    func testRoomIsBoundedAndLeavesOtherEdgesAlone() throws {
        let sparse = LivelineChartContent.heatmap(
            data: [0.0, 50].map { .init(time: $0, row: 0, value: $0) }, style: .init()
        )
        XCTAssertEqual(try draw(sparse).layout.rightEdge, 50 + 60 / 8, accuracy: 1e-6)
        XCTAssertEqual(try draw(bars, frozenRightEdge: 70).layout.rightEdge, 70, accuracy: 1e-9)

        let points = times.map { LivelinePoint(time: $0, value: $0) }
        let scatter = LivelineChartContent.scatter(data: points, value: 1, style: .init())
        XCTAssertEqual(try draw(scatter).layout.rightEdge, 96 + 60 * 0.015, accuracy: 1e-6)
    }

    // MARK: Baseline

    private func contents(_ values: [Double]) -> [(String, LivelineChartContent)] {
        let points = zip(times, values).map { LivelinePoint(time: $0, value: $1) }
        let stacks = points.map { LivelineStackedPoint(time: $0.time, values: [$0.value]) }
        return [
            ("bars", .bars(data: points, style: .init())),
            ("lollipops", .lollipops(data: points, style: .init())),
            ("stacked bars", .stackedBars(data: stacks, style: .init())),
            ("stacked areas", .stackedAreas(data: stacks, style: .init())),
        ]
    }

    func testPositiveMarksStandOnTheTimeAxisWithAReadableZero() throws {
        for (name, content) in contents(times.map { 20 + $0 }) {
            let drawn = try draw(content)
            XCTAssertEqual(drawn.layout.minValue, 0, name)
            XCTAssertGreaterThan(drawn.layout.maxValue, 116, name)
            XCTAssertEqual(drawn.state.gridLabelAlphas[0], 1, name)
        }
        let histogram = try draw(.histogram(values: [1, 2, 2, 3, 3, 3, 4], style: .init()))
        XCTAssertEqual(histogram.state.gridLabelAlphas[0], 1)
    }

    func testMarksBelowTheBaselineKeepTheirMargin() throws {
        for (name, content) in contents(times.map { $0 - 70 }) {
            XCTAssertLessThan(try draw(content).layout.minValue, -36, name)
        }
        let points = times.map { LivelinePoint(time: $0, value: 20) }
        let centered = LivelineChartContent.stackedAreas(
            data: points.map { .init(time: $0.time, values: [$0.value]) }, style: .init(baseline: .centered)
        )
        XCTAssertLessThan(try draw(centered).layout.minValue, -10)
        let raised = LivelineChartContent.bars(data: points, style: .init(baseline: 30))
        XCTAssertLessThan(try draw(raised).layout.minValue, 20)
    }

    func testAZeroBarKeepsItsSliverOnTheTimeAxis() throws {
        let points = times.map { LivelinePoint(time: $0, value: $0 == 96 ? 0 : 10) }
        let drawn = try draw(.bars(data: points, style: .init()))
        let pixel = color(drawn.image, drawn.layout.x(for: 96), drawn.layout.bottomY - 0.5)
        XCTAssertGreaterThan(pixel.blue - pixel.red, 0.3)
    }

    func testAZeroStackedSegmentKeepsItsSliverOnTheTimeAxis() throws {
        let stacks = times.map { LivelineStackedPoint(time: $0, values: [$0 == 96 ? 0 : 10]) }
        let drawn = try draw(.stackedBars(data: stacks, style: .init(colors: [.blue])))
        let pixel = color(drawn.image, drawn.layout.x(for: 96), drawn.layout.bottomY - 0.5)
        XCTAssertGreaterThan(pixel.blue - pixel.red, 0.3)
    }

    func testANegativeStackedSegmentStaysBelowZeroWhileTheRangeCatchesUp() throws {
        /// Rows the red (negative) segment of the newest stack covers.
        func redRows(_ drawn: Drawn) -> [CGFloat] {
            let x = drawn.layout.x(for: 96)
            return stride(from: drawn.layout.padding.top + 0.5, to: drawn.layout.bottomY, by: 1).filter {
                let pixel = color(drawn.image, x, $0)
                return pixel.red - pixel.blue > 0.3
            }
        }
        func stacks(times: [Double], newest: [Double]) -> [LivelineStackedPoint] {
            times.map { .init(time: $0, values: $0 == 96 ? newest : [20, 30]) }
        }
        let colors: [Color] = [.blue, .blue, .red]
        let cases: [(name: String, times: [Double], before: [Double], after: [Double], content: ([LivelineStackedPoint]) -> LivelineChartContent)] = [
            ("positive to mixed", times, [20, 30], [20, 30, -40], { .stackedBars(data: $0, style: .init(colors: colors)) }),
            ("mixed to more negative", times, [20, 30, -5], [20, 30, -80], { .stackedBars(data: $0, style: .init(colors: colors)) }),
            ("one stacked area sample", [96], [20, 30], [20, 30, -40], { .stackedAreas(data: $0, style: .init(colors: colors)) }),
        ]
        for item in cases {
            let first = try draw(item.content(stacks(times: item.times, newest: item.before)))
            let content = item.content(stacks(times: item.times, newest: item.after))
            let easing = try draw(content, easingFrom: first.state)
            let zeroY = easing.layout.y(for: 0)
            XCTAssertGreaterThan(easing.layout.y(for: item.after[2]), easing.layout.bottomY + 20, "\(item.name): the range has not caught up")
            XCTAssertEqual(redRows(easing).filter { $0 < zeroY - 1 }, [], item.name)

            let settled = redRows(try draw(content))
            XCTAssertGreaterThan(settled.count, 40, "\(item.name): the segment is drawn once the range fits")
        }
    }

    // MARK: Axis ends

    func testAxisLabelsAreFullOrGoneWithoutFadeEffects() throws {
        let points = times.map { LivelinePoint(time: $0, value: sin($0)) }
        // Slide the ticks across both ends of the time axis.
        for offset in stride(from: 0.0, to: 10, by: 1) {
            let state = try draw(.line(data: points, value: 0.3), frozenRightEdge: 80 + offset).state
            XCTAssertFalse(state.timeAxisLabels.isEmpty)
            XCTAssertEqual(Set(state.timeAxisLabels.values.map(\.alpha)), [1], "offset \(offset)")
        }
    }

    func testAxisLabelsRampWithFadeEffects() throws {
        let layout = try draw(.line(data: times.map { LivelinePoint(time: $0, value: $0) }, value: 96)).layout
        for fadeEffects in [true, false] {
            let state = LivelineRenderState()
            let view = Canvas { context, _ in
                LivelineRenderer.drawTimeAxis(
                    context: &context, layout: layout, palette: LivelineRenderState().palette(accent: .blue, mode: .light, lineWidth: 2),
                    state: state, window: 60, formatTime: { "\($0)" }, timeZone: nil, textScale: .standard,
                    alpha: 1, fadeEffects: fadeEffects, deltaTime: 100_000
                )
            }
            _ = ImageRenderer(content: view.frame(width: 480, height: 260)).cgImage
            XCTAssertGreaterThan(state.timeAxisLabels.count, 3)
            for (time, label) in state.timeAxisLabels {
                let x = layout.x(for: time)
                let ramp = min(max(min(x - layout.plotLeftX, layout.rightX - x) / 50, 0), 1)
                XCTAssertEqual(label.alpha, fadeEffects ? Double(ramp) : 1, accuracy: 0.001, "t=\(time)")
            }
        }
    }

    // MARK: Labels in marks

    func testATimelineLabelFollowsTheVisiblePartOfItsBar() throws {
        let padding = LivelinePadding(top: 10, right: 20, bottom: 30, left: 20)
        // The first bar's middle has scrolled out; 14 of its 60 seconds are left.
        let content = LivelineChartContent.timeline(
            data: [
                .init(id: "a", label: "Name", start: -6, end: 54, lane: 0),
                .init(id: "b", label: "", start: 70, end: 100, lane: 1),
            ],
            style: .init()
        )
        for isRTL in [false, true] {
            let drawn = try draw(content, padding: padding, isRTL: isRTL)
            let layout = drawn.layout
            let y = layout.padding.top + layout.chartHeight / 4
            let edges = [layout.x(for: layout.leftEdge), layout.x(for: 54)].sorted()
            let text = stride(from: edges[0] + 3, to: edges[1] - 3, by: 1).filter { x in
                stride(from: y - 5, through: y + 5, by: 1).contains { color(drawn.image, x, $0).red > 0.75 }
            }
            XCTAssertGreaterThan(text.count, 8, "no label")
            let center = ((text.first ?? 0) + (text.last ?? 0)) / 2
            XCTAssertEqual(center, (edges[0] + edges[1]) / 2, accuracy: 2)
        }
    }

    func testRingNumbersGrowWithTheirRing() throws {
        func textHeight(_ content: LivelineChartContent, _ size: CGSize) throws -> Int {
            let image = try draw(content, size: size, padding: .init(top: 6, right: 6, bottom: 6, left: 6)).image
            let rows = (0..<image.pixelsHigh).filter { y in
                (image.pixelsWide / 2 - 14..<image.pixelsWide / 2 + 14).contains {
                    let pixel = color(image, CGFloat($0), CGFloat(y))
                    return pixel.red < 0.4 && pixel.blue < 0.4
                }
            }
            return rows.count
        }
        let small = CGSize(width: 130, height: 130), large = CGSize(width: 500, height: 500)
        let donut = LivelineChartContent.donut(data: [.init(id: "a", label: "", value: 88)], style: .init(showsLabels: false))
        XCTAssertLessThan(try textHeight(donut, small), 14)
        XCTAssertGreaterThan(try textHeight(donut, large), 19)
    }

    func testANumberThatWouldTouchItsRingIsLeftOut() throws {
        let small = CGSize(width: 200, height: 150), large = CGSize(width: 960, height: 540)
        func drawsANumber(
            _ content: LivelineChartContent, _ size: CGSize, _ textScale: LivelineTextScale = .standard
        ) throws -> Bool {
            let drawn = try draw(content, size: size, padding: .init(top: 6, right: 6, bottom: 6, left: 6), textScale: textScale)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            return stride(from: center.x - 24, to: center.x + 24, by: 1).contains { x in
                stride(from: center.y - 10, to: center.y + size.height * 0.2, by: 1).contains { y in
                    let pixel = color(drawn.image, x, y)
                    return pixel.red < 0.4 && pixel.blue < 0.4
                }
            }
        }
        func gauge(_ value: Double, sweep: Double = 240) -> LivelineChartContent {
            .gauge(value: value, range: 0...2_000_000, style: .init(
                startAngleDegrees: 270 - sweep / 2, sweepDegrees: sweep, trackOpacity: 0.1, showsTicks: false
            ))
        }
        func donut(_ value: Double, hole: CGFloat = 0.58) -> LivelineChartContent {
            .donut(data: [.init(id: "a", label: "", value: value)], style: .init(
                innerRadiusRatio: hole, colors: [.yellow], showsLabels: false
            ))
        }
        for (name, make) in [("gauge", { gauge($0) }), ("donut", { donut($0) })] as [(String, (Double) -> LivelineChartContent)] {
            XCTAssertTrue(try drawsANumber(make(72), small), name)
            XCTAssertFalse(try drawsANumber(make(1_234_567.89), small), name)
            XCTAssertTrue(try drawsANumber(make(1_234_567.89), large), name)
        }
        // Enlarged text goes back to its regular size before it is left out.
        XCTAssertTrue(try drawsANumber(gauge(72), small, LivelineTextScale(factor: 1.8)))
        // Nothing to touch: a short arc above the number, and a pie without a hole.
        XCTAssertTrue(try drawsANumber(gauge(1_234_567.89, sweep: 60), small))
        XCTAssertTrue(try drawsANumber(donut(1_234_567.89, hole: 0), small))
    }

    // MARK: Chips

    func testSeriesChipsAreSlimmerThanTheirTapTargets() throws {
        let points = times.map { LivelinePoint(time: $0, value: $0) }
        var config = LivelineChartConfiguration(theme: .light, paused: true)
        config.showValue = false
        config.windowStyle = .default
        let chart = LivelineChart(
            series: ["A", "B"].map { LivelineSeries(id: $0, data: points, value: 1, color: .blue, label: $0) },
            configuration: config
        )
        let size = CGSize(width: 320, height: 260)
        let host = NSHostingView(rootView: chart.frame(width: size.width, height: size.height).background(Color.white))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)

        // A column inside the first chip, left of its dot.
        let scale = CGFloat(image.pixelsHigh) / size.height
        let rows = stride(from: 0.5, to: 80, by: 1).filter { color(image, 18 * scale, $0 * scale).red < 0.97 }
        XCTAssertEqual(Double(rows.count), 32, accuracy: 1, "a 28 pt chip in a box 2 pt taller on each side")
    }
}
#endif
