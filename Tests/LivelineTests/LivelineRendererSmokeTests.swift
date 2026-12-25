#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import Liveline

final class LivelineRendererSmokeTests: XCTestCase {
    @MainActor
    func testEveryChartKindRendersAtPhoneWidthsInBothAppearances() throws {
        let points = [
            LivelinePoint(time: 1, value: 4),
            LivelinePoint(time: 2, value: 7),
            LivelinePoint(time: 3, value: 5),
        ]
        let stacked = [
            LivelineStackedPoint(time: 1, values: [2, 1]),
            LivelineStackedPoint(time: 2, values: [3, 2]),
            LivelineStackedPoint(time: 3, values: [1, 4]),
        ]
        let categories = [
            LivelineCategoryValue(id: "a", label: "Alpha", value: 6),
            LivelineCategoryValue(id: "b", label: "Beta", value: 4),
        ]
        let styles: [LivelineChartStyle] = [
            .standard,
            .dither(LivelineDitherStyle(bloom: .low, sparkleDensity: 0.02, animated: false)),
        ]
        let themes: [LivelineThemeMode] = [.automatic, .light, .dark]
        // Compact, standard and large phone widths.
        let widths: [CGFloat] = [320, 375, 430]
        // These draw only data-colored marks and fixed white labels.
        let themeIndependentKinds: Set = ["funnel", "hexbin", "treemap", "volumeProfile"]
        var defaults: [String: (light: [UInt8], dark: [UInt8])] = [:]
        for (style, theme) in styles.flatMap({ style in themes.map { (style, $0) } }) {
            var config = configuration
            config.style = style
            // `.automatic` stands for the untouched default, so pin only the others.
            if theme != .automatic { config.theme = theme }
            let views: [(String, AnyView)] = [
            ("line", AnyView(LivelineChart(data: points, value: 5, configuration: config))),
            ("bars", AnyView(LivelineChart(bars: points, configuration: config))),
            ("range", AnyView(LivelineChart(range: [
                LivelineRangePoint(time: 1, lower: 2, upper: 5),
                LivelineRangePoint(time: 2, lower: 4, upper: 8),
                LivelineRangePoint(time: 3, lower: 3, upper: 7),
            ], configuration: config))),
            ("scatter", AnyView(LivelineChart(scatter: points, configuration: config))),
            ("steps", AnyView(LivelineChart(steps: points, configuration: config))),
            ("lollipops", AnyView(LivelineChart(lollipops: points, configuration: config))),
            ("bubbles", AnyView(LivelineChart(bubbles: [
                LivelineBubblePoint(time: 1, value: 4, magnitude: 2),
                LivelineBubblePoint(time: 2, value: 7, magnitude: 6),
                LivelineBubblePoint(time: 3, value: 5, magnitude: 4),
            ], configuration: config))),
            ("boxPlots", AnyView(LivelineChart(boxPlots: [
                LivelineBoxPlotPoint(time: 1, minimum: 1, lowerQuartile: 2, median: 3, upperQuartile: 4, maximum: 5),
                LivelineBoxPlotPoint(time: 2, minimum: 2, lowerQuartile: 3, median: 5, upperQuartile: 7, maximum: 8),
            ], configuration: config))),
            ("waterfall", AnyView(LivelineChart(waterfall: points, configuration: config))),
            ("errorBars", AnyView(LivelineChart(errorBars: [
                LivelineErrorBarPoint(time: 1, value: 4, lower: 2, upper: 6),
                LivelineErrorBarPoint(time: 2, value: 6, lower: 3, upper: 8),
            ], configuration: config))),
            ("dumbbells", AnyView(LivelineChart(dumbbells: [
                LivelineDumbbellPoint(time: 1, start: 2, end: 5),
                LivelineDumbbellPoint(time: 2, start: 6, end: 3),
            ], configuration: config))),
            ("stackedBars", AnyView(LivelineChart(stackedBars: stacked, configuration: config))),
            ("stackedAreas", AnyView(LivelineChart(stackedAreas: stacked, configuration: config))),
            ("timeline", AnyView(LivelineChart(timeline: [
                LivelineTimelineItem(id: "one", label: "One", start: 1, end: 2.4, lane: 0),
                LivelineTimelineItem(id: "two", label: "Two", start: 2, end: 3, lane: 1),
            ], configuration: config))),
            ("heatmap", AnyView(LivelineChart(heatmap: [
                LivelineHeatmapCell(time: 1, row: 0, value: 0.2),
                LivelineHeatmapCell(time: 2, row: 0, value: 0.8),
                LivelineHeatmapCell(time: 1, row: 1, value: 0.6),
            ], configuration: config))),
            ("radar", AnyView(LivelineChart(radar: [
                LivelineRadarPoint(label: "A", value: 0.3),
                LivelineRadarPoint(label: "B", value: 0.8),
                LivelineRadarPoint(label: "C", value: 0.5),
            ], configuration: config))),
            ("donut", AnyView(LivelineChart(donut: categories, configuration: config))),
            ("gauge", AnyView(LivelineChart(gauge: 0.65, configuration: config))),
            ("funnel", AnyView(LivelineChart(funnel: categories, configuration: config))),
            ("histogram", AnyView(LivelineChart(
                histogram: [1, 2, 2, 3, 3, 3, 4, 4, 5, 9],
                configuration: config
            ))),
            ("bullet", AnyView(LivelineChart(
                bullet: LivelineBulletStyle(
                    measure: 72,
                    target: 80,
                    ranges: [
                        LivelineBulletRange(value: 50, label: "Poor"),
                        LivelineBulletRange(value: 75, label: "OK"),
                        LivelineBulletRange(value: 100, label: "Good"),
                    ]
                ),
                configuration: config
            ))),
            ("treemap", AnyView(LivelineChart(treemap: [
                LivelineTreemapNode(label: "Alpha", value: 6),
                LivelineTreemapNode(label: "Beta", children: [
                    LivelineTreemapNode(label: "Beta 1", value: 3),
                    LivelineTreemapNode(label: "Beta 2", value: 1),
                ]),
                LivelineTreemapNode(label: "Gamma", value: 2),
            ], configuration: config))),
            ("sunburst", AnyView(LivelineChart(sunburst: [
                LivelineSunburstNode(label: "Alpha", value: 6),
                LivelineSunburstNode(label: "Beta", children: [
                    LivelineSunburstNode(label: "Beta 1", value: 3),
                    LivelineSunburstNode(label: "Beta 2", value: 1),
                ]),
            ], configuration: config))),
            ("sankey", AnyView(LivelineChart(sankey: [
                LivelineSankeyLink(source: "Visits", target: "Signups", value: 40),
                LivelineSankeyLink(source: "Visits", target: "Bounced", value: 60),
                LivelineSankeyLink(source: "Signups", target: "Paid", value: 12),
            ], configuration: config))),
            ("ecdf", AnyView(LivelineChart(ecdf: [LivelineDistributionSeries(id: "a", label: "A", values: [1, 2, 2, 3, 5])], configuration: config))),
            ("stripPlot", AnyView(LivelineChart(stripPlot: [LivelineDistributionSeries(id: "a", label: "A", values: [1, 2, 2, 3, 5])], configuration: config))),
            ("violin", AnyView(LivelineChart(violin: [LivelineDistributionSeries(id: "a", label: "A", values: [1, 2, 2, 3, 5])], configuration: config))),
            ("ridgeline", AnyView(LivelineChart(ridgeline: [LivelineDistributionSeries(id: "a", label: "A", values: [1, 2, 2, 3, 5])], configuration: config))),
            ("calendarHeatmap", AnyView(LivelineChart(calendarHeatmap: [LivelineCalendarValue(date: Date(timeIntervalSince1970: 1_700_000_000), value: 4)], configuration: config))),
            ("gantt", AnyView(LivelineChart(gantt: [LivelineGanttTask(id: "a", label: "Build", start: 1, end: 3, lane: 0, progress: 0.5)], configuration: config))),
            ("chord", AnyView(LivelineChart(chord: [LivelineChordLink(source: "A", target: "B", value: 4)], configuration: config))),
            ("parallelCoordinates", AnyView(LivelineChart(parallelCoordinates: [LivelineParallelRecord(id: "a", label: "A", values: [1, 4, 2]), LivelineParallelRecord(id: "b", label: "B", values: [3, 2, 5])], configuration: config))),
            ("hexbin", AnyView(LivelineChart(hexbin: [LivelineXYPoint(id: "a", x: 1, y: 3), LivelineXYPoint(id: "b", x: 2, y: 4)], configuration: config))),
            ("bump", AnyView(LivelineChart(bump: [LivelineRankSeries(id: "a", label: "A", points: [LivelineRankPoint(time: 1, rank: 1), LivelineRankPoint(time: 3, rank: 2)])], configuration: config))),
            ("horizon", AnyView(LivelineChart(horizon: points, configuration: config))),
            ("marimekko", AnyView(LivelineChart(marimekko: [LivelineMarimekkoColumn(id: "a", label: "A", width: 2, segments: categories)], configuration: config))),
            ("polarArea", AnyView(LivelineChart(polarArea: categories, configuration: config))),
            ("network", AnyView(LivelineChart(networkNodes: [LivelineNetworkNode(id: "a", label: "A"), LivelineNetworkNode(id: "b", label: "B")], edges: [LivelineNetworkEdge(source: "a", target: "b")], configuration: config))),
            ("contour", AnyView(LivelineChart(contour: [LivelineContourSample(id: "00", x: 0, y: 0, value: 1), LivelineContourSample(id: "10", x: 1, y: 0, value: 2), LivelineContourSample(id: "01", x: 0, y: 1, value: 3), LivelineContourSample(id: "11", x: 1, y: 1, value: 4)], configuration: config))),
            ("ternary", AnyView(LivelineChart(ternary: [LivelineTernaryPoint(id: "a", label: "A", a: 3, b: 2, c: 1)], configuration: config))),
            ("waffle", AnyView(LivelineChart(waffle: categories, configuration: config))),
            ("volumeProfile", AnyView(LivelineChart(volumeProfile: [LivelinePriceVolume(price: 10, volume: 4), LivelinePriceVolume(price: 11, volume: 7)], configuration: config))),
            ("renko", AnyView(LivelineChart(renko: points, style: LivelineRenkoStyle(brickSize: 1), configuration: config))),
            ("heikinAshi", AnyView(LivelineChart(heikinAshi: [LivelineCandle(time: 1, open: 3, high: 6, low: 2, close: 5), LivelineCandle(time: 2, open: 5, high: 8, low: 4, close: 6)], configuration: config))),
            ("marketDepth", AnyView(LivelineChart(marketDepth: [LivelineOrderBookLevel(price: 9, bidSize: 4), LivelineOrderBookLevel(price: 11, askSize: 5)], configuration: config))),
            ("ohlcVolume", AnyView(LivelineChart(ohlcVolume: [LivelineCandleVolume(time: 1, open: 3, high: 6, low: 2, close: 5, volume: 8)], configuration: config))),
            ("pointAndFigure", AnyView(LivelineChart(pointAndFigure: points, style: LivelinePointAndFigureStyle(boxSize: 1), configuration: config))),
            ("candle", AnyView(LivelineChart(
                data: points,
                value: 5,
                candles: [
                    LivelineCandle(time: 1, open: 3, high: 6, low: 2, close: 5),
                    LivelineCandle(time: 2, open: 5, high: 8, low: 4, close: 6),
                ],
                candleWidth: 1,
                liveCandle: LivelineCandle(time: 3, open: 6, high: 7, low: 4, close: 5),
                lineData: points,
                configuration: config
            ))),
            ("series", AnyView(LivelineChart(series: [
                LivelineSeries(id: "a", data: points, value: 5, color: .blue, label: "A"),
                LivelineSeries(
                    id: "b",
                    data: points.map { LivelinePoint(time: $0.time, value: $0.value + 2) },
                    value: 7,
                    color: .orange,
                    label: "B"
                ),
            ], configuration: config))),
        ]

            XCTAssertEqual(views.count, LivelineChartKind.allCases.count)
            let styleName: String
            if case .standard = style { styleName = "standard" } else { styleName = "dither" }
            for (name, view) in views {
                // The default theme at every width; pinned themes at one.
                for width in theme == .automatic ? widths : [375] {
                    let size = CGSize(width: width, height: 220)
                    let tag = "\(name) \(styleName) \(theme) \(Int(width))pt"
                    let light = try timedPixels(view, size: size, colorScheme: .light)
                    let dark = try timedPixels(view, size: size, colorScheme: .dark)
                    for (scheme, pixels) in [("light", light), ("dark", dark)] {
                        let drawn = checkedDrawnBounds(pixels, width: Int(width))
                        XCTAssertGreaterThan(drawn.count, 50, "Nothing was drawn: \(tag) in \(scheme)")
                        XCTAssertTrue(
                            drawn.width > Int(width * 0.35) || drawn.height > 110,
                            "Content collapsed: \(tag) in \(scheme)"
                        )
                    }
                    let key = "\(name) \(styleName) \(Int(width))"
                    switch theme {
                    case .automatic:
                        defaults[key] = (light, dark)
                        if !themeIndependentKinds.contains(name) {
                            // Even one recolored label clears this; anti-aliasing noise stays under 5.
                            XCTAssertGreaterThan(checkedDifferentPixels(light, dark), 20,
                                                 "Default theme ignored the system appearance: \(tag)")
                        }
                    case .light, .dark:
                        XCTAssertLessThanOrEqual(checkedDifferentPixels(light, dark), 4,
                                                 "Pinned theme followed the system appearance: \(tag)")
                        let reference = try XCTUnwrap(defaults[key])
                        let matching = theme == .light ? (light, reference.light) : (dark, reference.dark)
                        XCTAssertLessThanOrEqual(checkedDifferentPixels(matching.0, matching.1), 4,
                                                 "Pinned theme differs from the default in that appearance: \(tag)")
                    }
                }
            }
        }
        print("PIXELSCAN renders \(renders) in \(renderSeconds)s; scans \(scans), mismatches \(mismatches);",
              "old bounds \(oldBounds)s diff \(oldDiff)s; new bounds \(newBounds)s diff \(newDiff)s")
    }

    /// A year of days at the narrowest phone width spans the plot in every
    /// style and theme, and Dither keeps the same marks Standard draws.
    @MainActor
    func testCalendarYearRendersAcrossTheCompactPlotInEveryStyleAndTheme() throws {
        let start = Date(timeIntervalSince1970: 1_767_225_600)
        let year = (0..<365).map {
            LivelineCalendarValue(date: start.addingTimeInterval(Double($0) * 86_400), value: Double($0 % 7 + 1))
        }
        let size = CGSize(width: 320, height: 180)
        for theme in [LivelineThemeMode.light, .dark] {
            var counts: [Int] = []
            for style in [LivelineChartStyle.standard, .dither(.init(bloom: .off, animated: false))] {
                var config = configuration
                config.style = style
                config.theme = theme
                let chart = AnyView(LivelineChart(calendarHeatmap: year, configuration: config))
                let drawn = checkedDrawnBounds(
                    try timedPixels(chart, size: size, colorScheme: .light), width: Int(size.width))
                XCTAssertGreaterThan(drawn.width, Int(size.width * 0.8), "\(theme) \(style)")
                counts.append(drawn.count)
            }
            XCTAssertGreaterThan(counts[1] * 2, counts[0], "Dither dropped calendar marks in \(theme)")
        }
    }

    /// Renders one settled frame at a pinned clock, as image export does, on a
    /// transparent canvas and returns premultiplied RGBA bytes.
    @MainActor
    private func renderedPixels(_ view: AnyView, size: CGSize, colorScheme: ColorScheme) throws -> [UInt8] {
        let renderer = ImageRenderer(
            content: view.frame(width: size.width, height: size.height)
                .environment(\.livelineSnapshotElapsedTime, 0)
                .environment(\.livelineRendersSettledFrame, true)
                .environment(\.colorScheme, colorScheme)
        )
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        let width = Int(size.width), height = Int(size.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(drawn, "Could not read the rendered pixels")
        return pixels
    }

    // TEMPORARY: compares the old and new scans and times each.
    private var renders = 0, scans = 0, mismatches = 0
    private var renderSeconds = 0.0, oldBounds = 0.0, newBounds = 0.0, oldDiff = 0.0, newDiff = 0.0

    @MainActor
    private func timedPixels(_ view: AnyView, size: CGSize, colorScheme: ColorScheme) throws -> [UInt8] {
        let start = ProcessInfo.processInfo.systemUptime
        let pixels = try renderedPixels(view, size: size, colorScheme: colorScheme)
        renderSeconds += ProcessInfo.processInfo.systemUptime - start
        renders += 1
        return pixels
    }

    private func checkedDrawnBounds(_ pixels: [UInt8], width: Int) -> (count: Int, width: Int, height: Int) {
        let start = ProcessInfo.processInfo.systemUptime
        let old = legacyDrawnBounds(pixels, width: width)
        let middle = ProcessInfo.processInfo.systemUptime
        let new = drawnBounds(pixels, width: width)
        newBounds += ProcessInfo.processInfo.systemUptime - middle
        oldBounds += middle - start
        scans += 1
        if old != new { mismatches += 1 }
        XCTAssertTrue(old == new, "PIXELSCAN bounds differ: \(old) \(new)")
        return new
    }

    private func checkedDifferentPixels(_ a: [UInt8], _ b: [UInt8]) -> Int {
        let start = ProcessInfo.processInfo.systemUptime
        let old = legacyDifferentPixels(a, b)
        let middle = ProcessInfo.processInfo.systemUptime
        let new = perceptiblyDifferentPixels(a, b)
        newDiff += ProcessInfo.processInfo.systemUptime - middle
        oldDiff += middle - start
        scans += 1
        if old != new { mismatches += 1 }
        XCTAssertEqual(old, new, "PIXELSCAN differences differ")
        return new
    }

    /// Pixels whose summed RGBA difference exceeds anti-aliasing noise.
    private func legacyDifferentPixels(_ a: [UInt8], _ b: [UInt8]) -> Int {
        guard a.count == b.count else { return max(a.count, b.count) / 4 }
        var count = 0
        for index in stride(from: 0, to: a.count, by: 4) where legacyPixelDistance(a, index, b, index) > 24 {
            count += 1
        }
        return count
    }

    /// Counts pixels that differ from the top-left pixel and measures the
    /// bounding box they cover.
    private func legacyDrawnBounds(_ pixels: [UInt8], width: Int) -> (count: Int, width: Int, height: Int) {
        var count = 0, minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
        for index in stride(from: 0, to: pixels.count, by: 4) where legacyPixelDistance(pixels, index, pixels, 0) > 12 {
            let x = (index / 4) % width, y = (index / 4) / width
            count += 1
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
        return count == 0 ? (0, 0, 0) : (count, maxX - minX, maxY - minY)
    }

    private func legacyPixelDistance(_ a: [UInt8], _ i: Int, _ b: [UInt8], _ j: Int) -> Int {
        abs(Int(a[i]) - Int(b[j])) + abs(Int(a[i + 1]) - Int(b[j + 1]))
            + abs(Int(a[i + 2]) - Int(b[j + 2])) + abs(Int(a[i + 3]) - Int(b[j + 3]))
    }

    /// Pixels whose summed RGBA difference exceeds anti-aliasing noise.
    private func perceptiblyDifferentPixels(_ a: [UInt8], _ b: [UInt8]) -> Int {
        guard a.count == b.count else { return max(a.count, b.count) / 4 }
        if memcmp(a, b, a.count) == 0 { return 0 }
        return a.withUnsafeBytes { aBytes in
            b.withUnsafeBytes { bBytes in
                guard let aBase = aBytes.baseAddress, let bBase = bBytes.baseAddress else { return 0 }
                let end = aBytes.count
                var count = 0, offset = 0
                while offset < end {
                    let aPixel = aBase.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                    let bPixel = bBase.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                    if aPixel != bPixel, pixelDistance(aPixel, bPixel) > 24 { count += 1 }
                    offset += 4
                }
                return count
            }
        }
    }

    /// Counts pixels that differ from the top-left pixel and measures the
    /// bounding box they cover.
    private func drawnBounds(_ pixels: [UInt8], width: Int) -> (count: Int, width: Int, height: Int) {
        pixels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, !bytes.isEmpty else { return (0, 0, 0) }
            let background = base.loadUnaligned(as: UInt32.self)
            let end = bytes.count / 4
            var count = 0, minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
            var index = 0
            while index < end {
                let pixel = base.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)
                if pixel != background, pixelDistance(pixel, background) > 12 {
                    let x = index % width, y = index / width
                    count += 1
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
                index += 1
            }
            return count == 0 ? (0, 0, 0) : (count, maxX - minX, maxY - minY)
        }
    }

    /// Summed per-channel difference. Scans call this only for unequal pixels:
    /// debug builds don't inline it, and most pixels are background.
    private func pixelDistance(_ a: UInt32, _ b: UInt32) -> Int {
        var distance = 0, shift: UInt32 = 0
        while shift < 32 {
            distance += abs(Int(a &>> shift & 0xff) - Int(b &>> shift & 0xff))
            shift += 8
        }
        return distance
    }

    /// The streamgraph baseline is opt-in: a default stacked-area chart must
    /// keep rendering exactly the pixels it rendered before the option existed,
    /// while `.centered` visibly moves the stack.
    @MainActor
    func testStackedAreaBaselineDefaultsToUnchangedZeroRendering() throws {
        let stacked = [
            LivelineStackedPoint(time: 1, values: [2, 1]),
            LivelineStackedPoint(time: 2, values: [3, 2]),
            LivelineStackedPoint(time: 3, values: [1, 4]),
        ]

        func render(_ style: LivelineStackedAreaStyle) throws -> Data {
            let renderer = ImageRenderer(
                content: ZStack {
                    Color.black
                    LivelineChart(stackedAreas: stacked, style: style, configuration: configuration)
                }
                .frame(width: 320, height: 220)
            )
            renderer.proposedSize = ProposedViewSize(width: 320, height: 220)
            renderer.scale = 1
            let image: NSImage = try XCTUnwrap(renderer.nsImage)
            return try XCTUnwrap(image.tiffRepresentation)
        }

        let implicit = try render(LivelineStackedAreaStyle())
        let explicitZero = try render(LivelineStackedAreaStyle(baseline: .zero))
        let centered = try render(LivelineStackedAreaStyle(baseline: .centered))

        XCTAssertEqual(implicit, explicitZero)
        XCTAssertNotEqual(implicit, centered)
    }

    @MainActor
    func testEveryDitherVariantRenders() throws {
        let styles: [LivelineDitherVariant] = [.gradient, .dotted, .hatched, .solid]
        for (index, variant) in styles.enumerated() {
            var config = configuration
            config.style = .dither(
                LivelineDitherStyle(
                    variant: variant,
                    bloom: .off,
                    sparkleDensity: 0.04,
                    animated: false
                )
            )
            let chart = LivelineChart(
                bars: [
                    LivelinePoint(time: 1, value: 4),
                    LivelinePoint(time: 2, value: 7),
                    LivelinePoint(time: 3, value: 5),
                ],
                configuration: config
            )
            let renderer = ImageRenderer(
                content: chart.frame(width: 240, height: 160)
            )
            renderer.proposedSize = ProposedViewSize(width: 240, height: 160)
            let image: NSImage = try XCTUnwrap(renderer.nsImage, "Failed to render dither variant \(index)")
            XCTAssertDrawsContent(image)
        }
    }

    @MainActor
    func testDitherTexturesBroadFillsWithoutCuttingThinStrokes() throws {
        let size = CGSize(width: 96, height: 72)
        let fillRect = CGRect(x: 8, y: 8, width: 34, height: 42)
        var strokePath = Path()
        strokePath.move(to: CGPoint(x: 52, y: 16))
        strokePath.addLine(to: CGPoint(x: 88, y: 54))

        func frame(dithered: Bool) throws -> [UInt8] {
            let renderer = ImageRenderer(
                content: Canvas { context, canvasSize in
                    context.fill(Path(fillRect), with: .color(.blue))
                    context.stroke(strokePath, with: .color(.blue), lineWidth: 2)

                    guard dithered else { return }
                    let layout = LivelineLayout(
                        size: canvasSize,
                        padding: LivelineResolvedPadding(top: 0, right: 0, bottom: 0, left: 0),
                        minValue: 0,
                        maxValue: 1,
                        leftEdge: 0,
                        rightEdge: 1
                    )
                    LivelineRenderer.drawDitherTexture(
                        context: &context,
                        state: LivelineRenderState(),
                        layout: layout,
                        color: .blue,
                        style: LivelineDitherStyle(
                            variant: .hatched,
                            bloom: .off,
                            cellSize: 2,
                            sparkleDensity: 0,
                            animated: false
                        ),
                        timestamp: 0
                    ) { mask in
                        mask.fill(Path(fillRect), with: .color(.white))
                        mask.stroke(strokePath, with: .color(.white), lineWidth: 2)
                    }
                }
                .frame(width: size.width, height: size.height)
            )
            renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
            renderer.scale = 1
            let image: CGImage = try XCTUnwrap(renderer.cgImage)
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let bitmap = try XCTUnwrap(CGContext(
                data: &pixels,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            bitmap.draw(image, in: CGRect(origin: .zero, size: size))
            return pixels
        }

        func changedChannels(
            from standard: [UInt8],
            to dithered: [UInt8],
            in region: CGRect
        ) -> Int {
            let minX = max(0, Int(region.minX))
            let maxX = min(Int(size.width), Int(region.maxX))
            let minY = max(0, Int(region.minY))
            let maxY = min(Int(size.height), Int(region.maxY))
            var count = 0
            for y in minY..<maxY {
                for x in minX..<maxX {
                    let offset = (y * Int(size.width) + x) * 4
                    for channel in 0..<4 where abs(Int(standard[offset + channel]) - Int(dithered[offset + channel])) > 16 {
                        count += 1
                    }
                }
            }
            return count
        }

        let standard = try frame(dithered: false)
        let dithered = try frame(dithered: true)
        XCTAssertGreaterThan(
            changedChannels(from: standard, to: dithered, in: fillRect.insetBy(dx: 5, dy: 5)),
            400,
            "Dither did not texture the broad fill interior"
        )
        XCTAssertEqual(
            changedChannels(
                from: standard,
                to: dithered,
                in: CGRect(x: 48, y: 12, width: 44, height: 46)
            ),
            0,
            "Dither must not punch holes into readability-critical strokes"
        )
    }

    @MainActor
    func testViolinRevealChangesOpacityWithoutNarrowingFinalGeometry() throws {
        let size = CGSize(width: 180, height: 160)
        let series = [
            LivelineDistributionSeries(
                id: "distribution", label: "Distribution",
                values: [1, 1.5, 2, 2.1, 2.2, 3, 4, 4.5, 5])
        ]
        let style = LivelineViolinStyle(showsLabels: false)
        let profiles = LivelineAdvancedLayout.distributionProfiles(series, bandwidth: style.bandwidth)
        let layout = LivelineLayout(
            size: size,
            padding: .init(top: 10, right: 10, bottom: 10, left: 10),
            minValue: 0,
            maxValue: 6,
            leftEdge: 0,
            rightEdge: 1
        )
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)

        func alphaBounds(reveal: Double) throws -> CGRect {
            let renderer = ImageRenderer(
                content: Canvas { context, _ in
                    LivelineRenderer.drawViolins(
                        context: &context,
                        series: series,
                        style: style,
                        layout: layout,
                        palette: palette,
                        profiles: profiles,
                        reveal: reveal,
                        textScale: .standard,
                        drawMarks: true,
                        drawLabels: false
                    )
                }
                .frame(width: size.width, height: size.height)
            )
            renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let bitmap = try XCTUnwrap(CGContext(
                data: &pixels,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            bitmap.draw(image, in: CGRect(origin: .zero, size: size))

            var minimumX = image.width
            var maximumX = -1
            var minimumY = image.height
            var maximumY = -1
            for y in 0..<image.height {
                for x in 0..<image.width where pixels[(y * image.width + x) * 4 + 3] > 2 {
                    minimumX = min(minimumX, x)
                    maximumX = max(maximumX, x)
                    minimumY = min(minimumY, y)
                    maximumY = max(maximumY, y)
                }
            }
            XCTAssertGreaterThanOrEqual(maximumX, minimumX)
            XCTAssertGreaterThanOrEqual(maximumY, minimumY)
            return CGRect(
                x: minimumX,
                y: minimumY,
                width: maximumX - minimumX + 1,
                height: maximumY - minimumY + 1
            )
        }

        let partial = try alphaBounds(reveal: 0.4)
        let settled = try alphaBounds(reveal: 1)
        XCTAssertEqual(partial.minX, settled.minX, accuracy: 1)
        XCTAssertEqual(partial.maxX, settled.maxX, accuracy: 1)
        XCTAssertEqual(partial.minY, settled.minY, accuracy: 1)
        XCTAssertEqual(partial.maxY, settled.maxY, accuracy: 1)
    }

    @MainActor
    func testContainerStyleOverrideRendersNestedChart() throws {
        let chart = LivelineChart(
            bars: [
                LivelinePoint(time: 1, value: 4),
                LivelinePoint(time: 2, value: 7),
                LivelinePoint(time: 3, value: 5),
            ],
            configuration: configuration
        )
        .livelineChartStyle(
            .dither(
                LivelineDitherStyle(
                    variant: .hatched,
                    bloom: .off,
                    animated: false
                )
            )
        )

        let renderer = ImageRenderer(content: chart.frame(width: 240, height: 160))
        renderer.proposedSize = ProposedViewSize(width: 240, height: 160)
        let image: NSImage = try XCTUnwrap(renderer.nsImage)
        XCTAssertDrawsContent(image)
    }

    @MainActor
    func testContainerStyleOverrideNormalizesInvalidDitherValues() throws {
        let chart = LivelineChart(
            bars: [
                LivelinePoint(time: 1, value: 4),
                LivelinePoint(time: 2, value: 7),
            ],
            configuration: configuration
        )
        .livelineChartStyle(
            .dither(
                LivelineDitherStyle(
                    cellSize: 0,
                    intensity: .infinity,
                    sparkleDensity: -.infinity,
                    animationSpeed: .nan,
                    maximumFramesPerSecond: 0,
                    animated: false
                )
            )
        )

        let renderer = ImageRenderer(content: chart.frame(width: 240, height: 160))
        renderer.proposedSize = ProposedViewSize(width: 240, height: 160)
        let image: NSImage = try XCTUnwrap(renderer.nsImage)
        XCTAssertDrawsContent(image)
    }

    @MainActor
    func testStructuredTooltipOverlayRendersAboveChartContent() throws {
        let renderer = ImageRenderer(
            content: Canvas { context, size in
                let layout = LivelineLayout(
                    size: size,
                    padding: LivelineResolvedPadding(top: 10, right: 10, bottom: 10, left: 10),
                    minValue: 0,
                    maxValue: 10,
                    leftEdge: 0,
                    rightEdge: 10
                )
                let palette = LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2)
                LivelineRenderer.drawTooltipSelection(
                    context: &context,
                    layout: layout,
                    palette: palette,
                    selection: LivelineTooltipSelection(
                        hover: LivelineHoverPoint(time: 5, value: 6, x: 120, y: 80),
                        heading: "Jun",
                        rows: [
                            LivelineTooltipRow(label: "Desktop", value: "158", color: .blue),
                            LivelineTooltipRow(label: "Mobile", value: "70", color: .purple),
                        ],
                        anchor: CGPoint(x: 120, y: 80)
                    ),
                    configuration: LivelineChartConfiguration(),
                    textScale: .standard,
                    alpha: 1
                )
            }
            .frame(width: 240, height: 160)
            .background(Color.black)
        )
        renderer.proposedSize = ProposedViewSize(width: 240, height: 160)
        let image: NSImage = try XCTUnwrap(renderer.nsImage)
        XCTAssertDrawsContent(image)
    }

    @MainActor
    func testExtremeFiniteValuesRenderWithoutOverflow() throws {
        let chart = LivelineChart(
            data: [
                LivelinePoint(time: -.greatestFiniteMagnitude, value: -.greatestFiniteMagnitude),
                LivelinePoint(time: .greatestFiniteMagnitude, value: .greatestFiniteMagnitude),
            ],
            value: .greatestFiniteMagnitude,
            configuration: LivelineChartConfiguration(
                window: .greatestFiniteMagnitude,
                badge: false,
                pulse: false,
                paused: true,
                referenceLine: LivelineReferenceLine(value: -.greatestFiniteMagnitude),
                formatValue: { _ in "extreme" },
                formatTime: { _ in "time" }
            )
        )
        let renderer = ImageRenderer(
            content: ZStack {
                Color.black
                chart
            }
            .frame(width: 320, height: 220)
        )
        renderer.proposedSize = ProposedViewSize(width: 320, height: 220)
        renderer.scale = 1
        let image: NSImage = try XCTUnwrap(renderer.nsImage)
        XCTAssertDrawsContent(image)
    }

    @MainActor
    func testHoverOnlyConfigurationDrawsTheTooltipThroughTheRealRenderPath() throws {
        let points = (0..<24).map { LivelinePoint(time: Double($0), value: 4 + Double($0 % 5)) }
        let content = LivelineChartContent.line(data: points, value: 6).normalized()
        let size = CGSize(width: 320, height: 220)

        func rawPixels(of image: CGImage) throws -> Data {
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let context = try XCTUnwrap(CGContext(
                data: &bytes,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return Data(bytes)
        }

        func frame(hoverLocation: CGPoint?, scrub: Bool, showsTooltipOnHover: Bool) throws -> Data {
            var configuration = LivelineChartConfiguration(
                window: 24,
                badge: false,
                pulse: false,
                scrub: scrub,
                paused: true,
                randomSeed: 7
            )
            configuration.showsTooltipOnHover = showsTooltipOnHover
            configuration = configuration.normalizedForRendering()

            let state = LivelineRenderState()
            let semantics = content.semantics()
            let renderer = ImageRenderer(
                content: ZStack {
                    Color.black
                    Canvas { context, canvasSize in
                        // Settle the reveal animation so only the hover state
                        // differs between the frames being compared.
                        for step in 0..<40 {
                            var pass = context
                            LivelineRenderer.draw(
                                context: &pass,
                                state: state,
                                input: LivelineRenderInput(
                                    content: content,
                                    semantics: semantics,
                                    accent: .blue,
                                    configuration: configuration,
                                    motion: LivelineMotionPolicy(
                                        isPaused: true,
                                        requiresTimeline: false,
                                        settlesImmediately: true,
                                        minimumInterval: 1.0 / 60.0
                                    ),
                                    activeWindow: 24,
                                    hiddenSeries: [],
                                    hoverLocation: hoverLocation,
                                    timestamp: 1_000 + Double(step) / 60,
                                    size: canvasSize
                                )
                            )
                        }
                    }
                }
                .frame(width: size.width, height: size.height)
            )
            renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
            renderer.scale = 1
            let cgImage: CGImage = try XCTUnwrap(renderer.cgImage)
            return try rawPixels(of: cgImage)
        }

        // Repeated ImageRenderer passes carry a little antialiasing jitter that
        // has nothing to do with hover, so count only channel changes far above
        // that floor. Drawn tooltip chrome is opaque and clears it easily.
        func repaintedSamples(_ lhs: Data, _ rhs: Data) -> Int {
            zip(lhs, rhs).count { abs(Int($0) - Int($1)) > 48 }
        }

        let probe = CGPoint(x: size.width * 0.55, y: size.height * 0.5)

        // Each comparison moves exactly one variable: the pointer. The opt-in is
        // held constant within a pair, so any repaint can only be the tooltip.
        let optedInIdle = try frame(hoverLocation: nil, scrub: false, showsTooltipOnHover: true)
        let optedInHovered = try frame(hoverLocation: probe, scrub: false, showsTooltipOnHover: true)
        XCTAssertGreaterThan(
            repaintedSamples(optedInIdle, optedInHovered),
            500,
            "hover-only chart did not draw a tooltip"
        )

        let optedOutIdle = try frame(hoverLocation: nil, scrub: false, showsTooltipOnHover: false)
        let optedOutHovered = try frame(hoverLocation: probe, scrub: false, showsTooltipOnHover: false)
        XCTAssertEqual(
            repaintedSamples(optedOutIdle, optedOutHovered),
            0,
            "pointer drew a tooltip while the opt-in was off"
        )
    }

    @MainActor
    func testReducedMotionSettlesCompleteCandlePresentationThroughRendererInput() throws {
        let points = [
            LivelinePoint(time: 1, value: 10),
            LivelinePoint(time: 2, value: 14),
        ]
        let live = LivelineCandle(time: 2, open: 10, high: 16, low: 9, close: 14)
        let content = LivelineChartContent.candle(
            data: points,
            value: 14,
            candles: [],
            candleWidth: 1,
            liveCandle: live,
            lineData: points,
            lineValue: 14
        )
        var configuration = self.configuration
        configuration.lineMode = true
        configuration.grid = false
        configuration.paused = false

        func render(
            state: LivelineRenderState,
            settlesImmediately: Bool
        ) throws {
            let renderer = ImageRenderer(
                content: Canvas { context, size in
                    var context = context
                    LivelineRenderer.draw(
                        context: &context,
                        state: state,
                        input: LivelineRenderInput(
                            content: content,
                            semantics: content.semantics(),
                            accent: .blue,
                            configuration: configuration,
                            motion: LivelineMotionPolicy(
                                isPaused: false,
                                requiresTimeline: !settlesImmediately,
                                settlesImmediately: settlesImmediately,
                                minimumInterval: 1 / 60
                            ),
                            activeWindow: 10,
                            hiddenSeries: [],
                            hoverLocation: nil,
                            timestamp: 1_000,
                            size: size
                        )
                    )
                }
                .frame(width: 320, height: 220)
            )
            renderer.proposedSize = ProposedViewSize(width: 320, height: 220)
            _ = try XCTUnwrap(renderer.nsImage)
        }

        let reducedState = LivelineRenderState()
        try render(state: reducedState, settlesImmediately: true)
        XCTAssertEqual(reducedState.candleLineModeProgress, 1)
        XCTAssertEqual(reducedState.candleLineDensityProgress, 1)
        XCTAssertEqual(reducedState.candleDisplayLive?.high, live.high)
        XCTAssertEqual(reducedState.candleDisplayLive?.low, live.low)
        XCTAssertEqual(reducedState.candleDisplayLive?.close, live.close)
        XCTAssertEqual(reducedState.candleLiveBirthAlpha, 1)
        XCTAssertEqual(reducedState.candleLineSmoothClose, live.close)
        XCTAssertEqual(reducedState.candleLineTickSmooth, 14)

        let animatedState = LivelineRenderState()
        try render(state: animatedState, settlesImmediately: false)
        XCTAssertLessThan(animatedState.candleLineModeProgress, 1)
        XCTAssertLessThan(animatedState.candleLineDensityProgress, 1)
        XCTAssertEqual(animatedState.candleDisplayLive?.close, live.open)
        XCTAssertLessThan(animatedState.candleLiveBirthAlpha, 1)
    }

    @MainActor
    func testGaugeUpdatesUseTheSharedMotionPolicy() throws {
        for style in [LivelineChartStyle.standard, .dither()] {
            let state = LivelineRenderState()
            var timestamp: TimeInterval = 1_000
            func render(
                _ value: Double, paused: Bool = false, reduced: Bool = false,
                still: Bool = false, animated: Bool = true
            ) throws -> Double {
                let content = LivelineChartContent.gauge(value: value, range: 0...1, style: LivelineGaugeStyle())
                let semantics = content.semantics()
                var config = LivelineChartConfiguration()
                config.style = style
                config.fadeEffects = animated
                config.paused = paused
                var label: Double?
                config.formatValue = { label = $0; return "Gauge" }
                let motion = LivelineMotionPolicy.resolve(
                    configuration: config, capabilities: semantics.capabilities,
                    reduceMotion: reduced, rendersSettledFrame: still
                )
                timestamp += 1.0 / 60
                let renderer = ImageRenderer(content: Canvas { context, size in
                    var context = context
                    LivelineRenderer.draw(
                        context: &context, state: state,
                        input: LivelineRenderInput(
                            content: content, semantics: semantics, accent: .blue, configuration: config,
                            motion: motion, activeWindow: 10, hiddenSeries: [], hoverLocation: nil,
                            timestamp: timestamp, size: size
                        )
                    )
                }.frame(width: 320, height: 220))
                renderer.proposedSize = ProposedViewSize(width: 320, height: 220)
                _ = try XCTUnwrap(renderer.nsImage)
                return try XCTUnwrap(label)
            }

            // Start with a fully revealed gauge so only value updates are measured.
            XCTAssertEqual(try render(0.2, still: true), 0.2, accuracy: 0.0001)
            let first = try render(0.8)
            let second = try render(0.8)
            XCTAssertGreaterThan(first, 0.2)
            XCTAssertGreaterThan(second, first)
            XCTAssertLessThan(second, 0.8)
            XCTAssertEqual(try render(0.9, paused: true), second, accuracy: 0.0001)
            XCTAssertEqual(try render(0.9, reduced: true), 0.9, accuracy: 0.0001)
            XCTAssertEqual(try render(0.3, still: true), 0.3, accuracy: 0.0001)
            XCTAssertEqual(try render(0.6, animated: false), 0.6, accuracy: 0.0001)
        }
    }

    @MainActor
    func testRepeatFramesReuseMeasuredTextAndResolvedPalettes() throws {
        let content = LivelineChartContent.series([
            LivelineSeries(
                id: "revenue",
                data: (0..<20).map { LivelinePoint(time: Double($0), value: Double($0 % 5) + 1) },
                value: 3,
                color: .green,
                label: "Revenue"
            ),
            LivelineSeries(
                id: "cost",
                data: (0..<20).map { LivelinePoint(time: Double($0), value: Double($0 % 3) + 1) },
                value: 2,
                color: .red,
                label: "Cost"
            ),
        ])
        let semantics = content.semantics()
        var configuration = LivelineChartConfiguration(window: 20, badge: false, pulse: false, paused: true)
        configuration.seriesLegendSide = .trailing
        configuration = configuration.normalizedForRendering()

        @MainActor
        func render(frames: Int) -> LivelineRenderState {
            let state = LivelineRenderState()
            let size = CGSize(width: 320, height: 200)
            let renderer = ImageRenderer(
                content: Canvas { context, canvasSize in
                    for step in 0..<frames {
                        var pass = context
                        LivelineRenderer.draw(
                            context: &pass,
                            state: state,
                            input: LivelineRenderInput(
                                content: content,
                                semantics: semantics,
                                accent: .blue,
                                configuration: configuration,
                                motion: LivelineMotionPolicy(
                                    isPaused: true,
                                    requiresTimeline: false,
                                    settlesImmediately: true,
                                    minimumInterval: 1.0 / 60.0
                                ),
                                activeWindow: 20,
                                hiddenSeries: [],
                                hoverLocation: nil,
                                timestamp: 1_000 + Double(step) / 60,
                                size: canvasSize
                            )
                        )
                    }
                }
                .frame(width: size.width, height: size.height)
            )
            renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
            _ = renderer.nsImage

            return state
        }

        // Palettes and the legend gutter are resolved once per distinct input,
        // so drawing more frames resolves nothing more.
        let state = render(frames: 8)
        let firstFrames = render(frames: 2)
        XCTAssertEqual(state.paletteBuildCount, firstFrames.paletteBuildCount)
        XCTAssertEqual(state.legendGutterMeasureCount, firstFrames.legendGutterMeasureCount)
        XCTAssertFalse(state.timeAxisLabels.isEmpty)
        XCTAssertTrue(state.timeAxisLabels.values.contains { $0.measuredWidth != nil })
    }

    @MainActor
    func testTextScaleReachesCanvasTextAndLeavesStandardSizesUntouched() throws {
        let content = LivelineChartContent.line(
            data: (0..<20).map { LivelinePoint(time: Double($0), value: Double($0 % 5) + 1) },
            value: 1
        )
        let semantics = content.semantics()
        let configuration = LivelineChartConfiguration(
            window: 20,
            badge: true,
            pulse: false,
            fadeEffects: false,
            paused: true
        )
        .normalizedForRendering()

        func render(_ textScale: LivelineTextScale) throws -> Data {
            let state = LivelineRenderState()
            let renderer = ImageRenderer(
                content: Canvas { context, size in
                    var pass = context
                    LivelineRenderer.draw(
                        context: &pass,
                        state: state,
                        input: LivelineRenderInput(
                            content: content,
                            semantics: semantics,
                            accent: .blue,
                            configuration: configuration,
                            motion: LivelineMotionPolicy(
                                isPaused: true,
                                requiresTimeline: false,
                                settlesImmediately: true,
                                minimumInterval: 1.0 / 60.0
                            ),
                            activeWindow: 20,
                            hiddenSeries: [],
                            hoverLocation: nil,
                            timestamp: 1_000,
                            size: size,
                            textScale: textScale
                        )
                    )
                }
                .frame(width: 320, height: 200)
                .background(Color.black)
            )
            renderer.proposedSize = ProposedViewSize(width: 320, height: 200)
            let image: NSImage = try XCTUnwrap(renderer.nsImage)
            return try XCTUnwrap(image.tiffRepresentation)
        }

        let standard = try render(.standard)
        // The default input and an explicit standard scale must be the same
        // pixels, which is what keeps the deterministic snapshots stable.
        XCTAssertEqual(try render(LivelineTextScale.resolve(.large)), standard)
        XCTAssertNotEqual(try render(LivelineTextScale.resolve(.accessibility5)), standard)
    }

    @MainActor
    func testRightToLeftMirrorsTheFrameAndLeavesLeftToRightUntouched() throws {
        let content = LivelineChartContent.line(
            data: (0..<20).map { LivelinePoint(time: Double($0), value: Double($0 % 5) + 1) },
            value: 1
        )
        let semantics = content.semantics()
        let configuration = LivelineChartConfiguration(
            window: 20,
            badge: true,
            pulse: false,
            fadeEffects: false,
            paused: true
        )
        .normalizedForRendering()

        func render(isRTL: Bool) throws -> Data {
            let state = LivelineRenderState()
            let renderer = ImageRenderer(
                content: Canvas { context, size in
                    var pass = context
                    LivelineRenderer.draw(
                        context: &pass,
                        state: state,
                        input: LivelineRenderInput(
                            content: content,
                            semantics: semantics,
                            accent: .blue,
                            configuration: configuration,
                            motion: LivelineMotionPolicy(
                                isPaused: true,
                                requiresTimeline: false,
                                settlesImmediately: true,
                                minimumInterval: 1.0 / 60.0
                            ),
                            activeWindow: 20,
                            hiddenSeries: [],
                            hoverLocation: nil,
                            timestamp: 1_000,
                            size: size,
                            isRTL: isRTL
                        )
                    )
                }
                .frame(width: 320, height: 200)
                .background(Color.black)
            )
            renderer.proposedSize = ProposedViewSize(width: 320, height: 200)
            let image: NSImage = try XCTUnwrap(renderer.nsImage)
            return try XCTUnwrap(image.tiffRepresentation)
        }

        let leftToRight = try render(isRTL: false)
        // The default input and an explicit left-to-right flag are the same
        // pixels, which is what keeps the deterministic snapshots stable.
        XCTAssertEqual(leftToRight, try renderDefaultDirection(content: content, semantics: semantics, configuration: configuration))
        XCTAssertNotEqual(try render(isRTL: true), leftToRight)
    }

    @MainActor
    private func renderDefaultDirection(
        content: LivelineChartContent,
        semantics: LivelineChartSemantics,
        configuration: LivelineChartConfiguration
    ) throws -> Data {
        let state = LivelineRenderState()
        let renderer = ImageRenderer(
            content: Canvas { context, size in
                var pass = context
                LivelineRenderer.draw(
                    context: &pass,
                    state: state,
                    input: LivelineRenderInput(
                        content: content,
                        semantics: semantics,
                        accent: .blue,
                        configuration: configuration,
                        motion: LivelineMotionPolicy(
                            isPaused: true,
                            requiresTimeline: false,
                            settlesImmediately: true,
                            minimumInterval: 1.0 / 60.0
                        ),
                        activeWindow: 20,
                        hiddenSeries: [],
                        hoverLocation: nil,
                        timestamp: 1_000,
                        size: size
                    )
                )
            }
            .frame(width: 320, height: 200)
            .background(Color.black)
        )
        renderer.proposedSize = ProposedViewSize(width: 320, height: 200)
        let image: NSImage = try XCTUnwrap(renderer.nsImage)
        return try XCTUnwrap(image.tiffRepresentation)
    }

    private var configuration: LivelineChartConfiguration {
        LivelineChartConfiguration(
            window: 10,
            badge: false,
            pulse: false,
            endpointDecorations: true,
            fadeEffects: false,
            momentum: .up,
            scrub: false,
            degen: LivelineDegenOptions(scale: 0.1),
            paused: true,
            orderbook: LivelineOrderbookData(
                bids: [LivelineOrderbookLevel(price: 4, size: 2)],
                asks: [LivelineOrderbookLevel(price: 6, size: 3)]
            ),
            activePoint: LivelineActivePoint(time: 2, pulse: false),
            randomSeed: 42
        )
    }
}
#endif
