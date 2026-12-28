import SwiftUI
import XCTest
@testable import Liveline

final class LivelineCoreRegressionTests: XCTestCase {
    private let layout = LivelineLayout(
        size: CGSize(width: 320, height: 220),
        padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
        minValue: -20,
        maxValue: 20,
        leftEdge: 0,
        rightEdge: 10
    )

    private var palette: LivelinePalette {
        LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2)
    }

    func testOrderbookSizeAtIntegerBoundaryUsesSafeScientificFormatting() {
        let boundary = Double(Int.max)

        for size in [boundary, boundary.nextUp] {
            let formatted = LivelineRenderer.formatOrderSize(size)
            XCTAssertTrue(formatted.hasPrefix("$"))
            XCTAssertTrue(formatted.lowercased().contains("e"))
        }
        XCTAssertEqual(
            LivelineRenderer.formatOrderSize(boundary.nextDown),
            "$9223372036854774784"
        )
        XCTAssertEqual(LivelineRenderer.formatOrderSize(1.25), "$1.2")
        XCTAssertEqual(LivelineRenderer.formatOrderSize(0.25), "$0.25")
    }

    func testMixedSignStackTooltipPreservesSignsAndNetTotal() throws {
        let point = LivelineStackedPoint(time: 5, values: [10, -4])
        let content = LivelineChartContent.stackedBars(
            data: [point],
            style: LivelineStackedBarStyle()
        )
        var configuration = LivelineChartConfiguration(scrub: true, paused: true)
        configuration.formatValue = { String($0) }
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: layout.leftEdge,
            rightEdge: layout.rightEdge,
            config: configuration
        )

        let snapshot = LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: prepared,
            layout: layout,
            palette: palette,
            configuration: configuration,
            hiddenSeries: [],
            behavior: .discrete
        )
        let target = try XCTUnwrap(snapshot.targets.first)

        XCTAssertEqual(target.selection.rows.map(\.value), ["10.0", "-4.0", "6.0"])
        XCTAssertEqual(target.selection.hover.value, 6)
    }

    func testNormalizedMixedSignStackTooltipPreservesDirections() throws {
        let point = LivelineStackedPoint(time: 5, values: [10, -4])
        let content = LivelineChartContent.stackedAreas(
            data: [point],
            style: LivelineStackedAreaStyle(mode: .normalized)
        )
        var configuration = LivelineChartConfiguration(scrub: true, paused: true)
        configuration.formatValue = { String($0) }
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: layout.leftEdge,
            rightEdge: layout.rightEdge,
            config: configuration
        )
        let snapshot = LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: prepared,
            layout: layout,
            palette: palette,
            configuration: configuration,
            hiddenSeries: [],
            behavior: .discrete
        )
        let target = try XCTUnwrap(snapshot.targets.first)

        XCTAssertEqual(target.selection.rows.map(\.value), ["1.0", "-1.0", "0.0"])
        XCTAssertEqual(target.selection.hover.value, 0)
    }

    func testFirstInsufficientSeriesDoesNotBecomePrimary() throws {
        let content = LivelineChartContent.series([
            LivelineSeries(
                id: "empty",
                data: [],
                value: -999,
                color: .purple,
                label: "Empty"
            ),
            LivelineSeries(
                id: "insufficient",
                data: [LivelinePoint(time: 50, value: 999)],
                value: 999,
                color: .red,
                label: "Insufficient"
            ),
            LivelineSeries(
                id: "renderable",
                data: [
                    LivelinePoint(time: 4, value: 10),
                    LivelinePoint(time: 6, value: 20),
                ],
                value: 20,
                color: .blue,
                label: "Renderable"
            ),
        ])
        let configuration = LivelineChartConfiguration(scrub: true, paused: true)

        let semantics = content.semantics()
        XCTAssertEqual(semantics.currentValue, 20)
        XCTAssertEqual(semantics.latestTime, 6)

        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: layout.leftEdge,
            rightEdge: layout.rightEdge,
            config: configuration
        )
        XCTAssertEqual(prepared.primaryValue, 20)
        XCTAssertEqual(prepared.primaryVisible.map(\.value), [10, 20])
        XCTAssertFalse(prepared.rangePoints.contains { $0.value == 999 })

        let snapshot = LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: prepared,
            layout: layout,
            palette: palette,
            configuration: configuration,
            hiddenSeries: [],
            behavior: .interpolated
        )
        let target = try XCTUnwrap(snapshot.targets.first)
        XCTAssertEqual(target.selection.rows.map(\.label), ["Renderable"])
    }

    func testFirstSeriesNeedsTwoPointsInsideTheVisibleWindowToBecomePrimary() throws {
        let content = LivelineChartContent.series([
            LivelineSeries(
                id: "mostly-offscreen",
                data: [
                    LivelinePoint(time: -53, value: 500),
                    LivelinePoint(time: -52, value: 600),
                    LivelinePoint(time: -51, value: 700),
                    LivelinePoint(time: -50, value: 800),
                    LivelinePoint(time: 5, value: 999),
                ],
                value: 999,
                color: .red,
                label: "Mostly offscreen"
            ),
            LivelineSeries(
                id: "visible",
                data: [
                    LivelinePoint(time: 2, value: 10),
                    LivelinePoint(time: 3, value: 12),
                    LivelinePoint(time: 4, value: 10),
                    LivelinePoint(time: 5, value: 16),
                    LivelinePoint(time: 6, value: 20),
                ],
                value: 20,
                color: .blue,
                label: "Visible"
            ),
        ])
        let configuration = LivelineChartConfiguration(scrub: true, paused: true)
        let semantics = content.semantics(activeWindow: 10)
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: layout.leftEdge,
            rightEdge: layout.rightEdge,
            config: configuration
        )

        XCTAssertEqual(semantics.currentValue, 20)
        XCTAssertEqual(semantics.momentum, .up)
        XCTAssertEqual(prepared.primaryValue, 20)
        XCTAssertEqual(prepared.primaryVisible.map(\.value), [10, 12, 10, 16, 20])
        XCTAssertEqual(prepared.rangePoints.map(\.value), [10, 12, 10, 16, 20])

        let snapshot = LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: prepared,
            layout: layout,
            palette: palette,
            configuration: configuration,
            hiddenSeries: [],
            behavior: .interpolated
        )
        let target = try XCTUnwrap(snapshot.targets.first)
        XCTAssertEqual(target.selection.rows.map(\.label), ["Visible"])
    }

    func testSeriesSemanticsUsesTheSameBufferedWindowAsRendering() throws {
        let content = LivelineChartContent.series([
            LivelineSeries(
                id: "buffered-boundary",
                data: [
                    LivelinePoint(time: 69, value: 10),
                    LivelinePoint(time: 99, value: 20),
                ],
                value: 20,
                color: .red,
                label: "Buffered boundary"
            ),
            LivelineSeries(
                id: "strict-window",
                data: [
                    LivelinePoint(time: 90, value: 100),
                    LivelinePoint(time: 100, value: 120),
                ],
                value: 120,
                color: .blue,
                label: "Strict window"
            ),
        ])
        let window: TimeInterval = 30
        let rightEdge = 100 + window * LivelineRenderer.windowBufferNoBadge
        let leftEdge = rightEdge - window
        let configuration = LivelineChartConfiguration(window: window, scrub: true, paused: true)
        let semantics = content.semantics(activeWindow: window)
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: leftEdge,
            rightEdge: rightEdge,
            config: configuration
        )
        let bufferedLayout = LivelineLayout(
            size: layout.size,
            padding: layout.padding,
            minValue: layout.minValue,
            maxValue: 140,
            leftEdge: leftEdge,
            rightEdge: rightEdge
        )
        let snapshot = LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: prepared,
            layout: bufferedLayout,
            palette: palette,
            configuration: configuration,
            hiddenSeries: [],
            behavior: .interpolated
        )

        XCTAssertEqual(semantics.currentValue, 20)
        XCTAssertEqual(prepared.primaryValue, 20)
        XCTAssertEqual(prepared.primaryVisible.map(\.time), [69, 99])
        XCTAssertEqual(
            try XCTUnwrap(snapshot.targets.first).selection.rows.map(\.label),
            ["Buffered boundary", "Strict window"]
        )
    }

    func testSeriesMomentumUsesOnlyTheWindowButKeepsTheFullDomain() {
        // An outlier just outside the lookback must not flatten the rising tail.
        let cases: [(Int, LivelineMomentum)] = [(4, .flat), (5, .up), (20, .flat), (21, .up)]
        for (count, expected) in cases {
            var data = [LivelinePoint(time: 0, value: 1000)]
            for index in 0..<count {
                let value: Double = count >= 20 && index == 0 ? 1000 : Double(index)
                data.append(LivelinePoint(time: Double(100 + index), value: value))
            }
            let content = LivelineChartContent.series([
                LivelineSeries(id: "primary", data: data, value: 42, color: .blue),
                LivelineSeries(id: "other", data: [
                    LivelinePoint(time: -10, value: 1), LivelinePoint(time: 125, value: 2),
                ], value: 2, color: .red),
            ])

            let semantics = content.semantics(activeWindow: 30)
            XCTAssertEqual(semantics.momentum, expected, "visible count \(count)")
            XCTAssertEqual(semantics.currentValue, 42)
            XCTAssertEqual(semantics.earliestTime, -10)
            XCTAssertEqual(semantics.latestTime, 125)
            XCTAssertEqual(semantics.sampleCount, data.count)
        }
    }

    func testSeriesSemanticsFallsBackToFullHistoryWithoutAWindowedPrimary() {
        let history = [0, 1, 2, 3, 100].map { LivelinePoint(time: Double($0), value: -Double($0)) }
        let content = LivelineChartContent.series([
            LivelineSeries(id: "empty", data: [], value: 0, color: .blue),
            LivelineSeries(id: "sparse", data: history, value: -101, color: .red),
            LivelineSeries(id: "dense", data: [
                LivelinePoint(time: 99, value: 1), LivelinePoint(time: 100, value: 2),
            ], value: 2, color: .green),
        ])

        XCTAssertEqual(content.semantics(activeWindow: 10).currentValue, 2)
        for semantics in [
            content.semantics(),
            content.semantics(hiddenSeries: ["dense"], activeWindow: 10),
            content.semantics(hiddenSeries: ["empty", "sparse", "dense"], activeWindow: 10),
        ] {
            XCTAssertEqual(semantics.currentValue, -101)
            XCTAssertEqual(semantics.momentum, .down)
            XCTAssertEqual(semantics.sampleCount, history.count)
            XCTAssertEqual(semantics.identity.seriesIDs, ["empty", "sparse", "dense"])
        }
    }

    func testTimelineAndUnlabeledHeatmapUseGlobalLaneAndRowCounts() throws {
        let timeline = LivelineChartContent.timeline(
            data: [
                LivelineTimelineItem(id: "visible", label: "Visible", start: 1, end: 2, lane: 0),
                LivelineTimelineItem(id: "offscreen", label: "Offscreen", start: 20, end: 21, lane: 2),
            ],
            style: LivelineTimelineStyle()
        )
        let heatmap = LivelineChartContent.heatmap(
            data: [
                LivelineHeatmapCell(time: 1, row: 0, value: 0.25),
                LivelineHeatmapCell(time: 20, row: 2, value: 0.75),
            ],
            style: LivelineHeatmapStyle()
        )
        let labeledHeatmap = LivelineChartContent.heatmap(
            data: [
                LivelineHeatmapCell(time: 1, row: 0, value: 0.25),
                LivelineHeatmapCell(time: 20, row: 2, value: 0.75),
            ],
            style: LivelineHeatmapStyle(rowLabels: ["Top", "Middle", "Bottom"])
        )
        let configuration = LivelineChartConfiguration(scrub: true, paused: true)
        let shiftedLayout = LivelineLayout(
            size: layout.size,
            padding: layout.padding,
            minValue: layout.minValue,
            maxValue: layout.maxValue,
            leftEdge: 15,
            rightEdge: 25
        )

        func firstAnchor(
            for content: LivelineChartContent,
            layout targetLayout: LivelineLayout
        ) throws -> CGPoint {
            let prepared = LivelineChartPreparer.prepare(
                for: content,
                hiddenSeries: [],
                leftEdge: targetLayout.leftEdge,
                rightEdge: targetLayout.rightEdge,
                config: configuration
            )
            let snapshot = LivelineInteractionBuilder.snapshot(
                content: content,
                prepared: prepared,
                layout: targetLayout,
                palette: palette,
                configuration: configuration,
                hiddenSeries: [],
                behavior: .none
            )
            return try XCTUnwrap(snapshot.targets.first).selection.anchor
        }

        let rowHeight = layout.chartHeight / 3
        let expectedFirstRowCenter = layout.padding.top + rowHeight / 2
        let expectedTimelineTop = expectedFirstRowCenter
            - rowHeight * LivelineTimelineStyle().resolvedBarHeightRatio / 2
        let expectedLastRowCenter = expectedFirstRowCenter + rowHeight * 2
        let expectedLastTimelineTop = expectedTimelineTop + rowHeight * 2
        XCTAssertEqual(
            try firstAnchor(for: timeline, layout: layout).y,
            expectedTimelineTop,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try firstAnchor(for: timeline, layout: shiftedLayout).y,
            expectedLastTimelineTop,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try firstAnchor(for: heatmap, layout: layout).y,
            expectedFirstRowCenter,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try firstAnchor(for: heatmap, layout: shiftedLayout).y,
            expectedLastRowCenter,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try firstAnchor(for: labeledHeatmap, layout: layout).y,
            expectedFirstRowCenter,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try firstAnchor(for: labeledHeatmap, layout: shiftedLayout).y,
            expectedLastRowCenter,
            accuracy: 0.0001
        )
    }

    func testHeatmapRowCountTracksInteriorEditsAndEmptyData() {
        let state = LivelineRenderState()
        var cells = [
            LivelineHeatmapCell(time: 1, row: 0, value: 1),
            LivelineHeatmapCell(time: 2, row: 2, value: 2),
            LivelineHeatmapCell(time: 3, row: 1, value: 3),
        ]
        XCTAssertEqual(cells.livelineRowCount(rowLabels: [], state: state), 3)
        cells[1].row = 7
        XCTAssertEqual(cells.livelineRowCount(rowLabels: [], state: state), 8)
        cells[1].row = 0
        XCTAssertEqual(cells.livelineRowCount(rowLabels: [], state: state), 2)
        cells.removeAll()
        XCTAssertEqual(cells.livelineRowCount(rowLabels: [], state: state), 1)
        XCTAssertEqual(cells.livelineRowCount(rowLabels: ["A", "B"], state: state), 2)
    }

    func testHeatmapRangeAndHoverTrackLabelsAndOffscreenRows() throws {
        let state = LivelineRenderState()
        let configuration = LivelineChartConfiguration(scrub: true, paused: true)
        var cells = [
            LivelineHeatmapCell(time: 2, row: 0, value: 1),
            LivelineHeatmapCell(time: 20, row: 2, value: 2),
            LivelineHeatmapCell(time: 30, row: 1, value: 3),
        ]
        var layout = self.layout
        layout.isRTL = true

        func check(labels: [String], rows: Int) throws {
            let content = LivelineChartContent.heatmap(data: cells, style: .init(rowLabels: labels))
            let prepared = LivelineChartPreparer.prepare(
                for: content, hiddenSeries: [], leftEdge: layout.leftEdge, rightEdge: layout.rightEdge,
                config: configuration, state: state
            )
            XCTAssertEqual(prepared.rangeOverride, -0.5...(Double(rows) - 0.5))
            let snapshot = LivelineInteractionBuilder.snapshot(
                content: content, prepared: prepared, layout: layout, palette: palette,
                configuration: configuration, hiddenSeries: [], behavior: .none, state: state
            )
            XCTAssertEqual(snapshot.targets.count, 1)
            let selection = try XCTUnwrap(snapshot.targets.first?.selection)
            XCTAssertEqual(selection.anchor.x, layout.x(for: 2), accuracy: 0.0001)
            XCTAssertEqual(selection.anchor.y, layout.padding.top + layout.chartHeight / CGFloat(rows) / 2, accuracy: 0.0001)
            if let label = labels.first { XCTAssertEqual(selection.rows.first?.label, label) }
        }

        try check(labels: [], rows: 3)
        try check(labels: ["A", "B", "C", "D"], rows: 4)
        try check(labels: ["A"], rows: 3)
        try check(labels: ["Renamed"], rows: 3)
        cells[1].row = 5
        try check(labels: ["Renamed"], rows: 6)
    }

    func testOffscreenActivePointDoesNotExpandVisibleValueRange() {
        let prepared = LivelinePreparedChart(
            primaryVisible: [
                LivelinePoint(time: 2, value: 4),
                LivelinePoint(time: 8, value: 6),
            ],
            rangePoints: [
                LivelinePoint(time: 2, value: 4),
                LivelinePoint(time: 8, value: 6),
            ],
            rangeOverride: nil,
            primaryValue: 6
        )
        var configuration = LivelineChartConfiguration()
        configuration.activePoint = LivelineActivePoint(time: 50, value: 1_000)

        let unchanged = LivelineRenderer.rangeIncludingActivePoint(
            3...7,
            renderData: prepared,
            visibleTimeRange: 0...10,
            config: configuration
        )
        XCTAssertEqual(unchanged, 3...7)

        configuration.activePoint = LivelineActivePoint(time: 5, value: 1_000)
        let expanded = LivelineRenderer.rangeIncludingActivePoint(
            3...7,
            renderData: prepared,
            visibleTimeRange: 0...10,
            config: configuration
        )
        XCTAssertEqual(expanded, 3...1_000)
    }

    func testOffscreenFallbackCandleDoesNotDistortPopulatedVisibleRange() {
        let content = LivelineChartContent.candle(
            data: [
                LivelinePoint(time: 2, value: 10),
                LivelinePoint(time: 8, value: 12),
            ],
            value: 12,
            candles: [
                LivelineCandle(time: 100, open: 0, high: 1_000, low: -1_000, close: 0),
            ],
            candleWidth: 1,
            liveCandle: nil,
            lineData: [],
            lineValue: nil
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.rangePoints.map(\.value), [10, 12])
    }

    func testOffscreenLiveCandleCloseDoesNotDistortPopulatedVisibleRange() {
        let content = LivelineChartContent.candle(
            data: [
                LivelinePoint(time: 2, value: 10),
                LivelinePoint(time: 8, value: 12),
            ],
            value: 12,
            candles: [],
            candleWidth: 1,
            liveCandle: LivelineCandle(
                time: 100,
                open: 900,
                high: 1_000,
                low: 800,
                close: 900
            ),
            lineData: [],
            lineValue: nil
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.rangePoints.map(\.value), [10, 12])
        XCTAssertEqual(prepared.primaryValue, 12)
    }

    func testCandlesEndingBeforeViewportDoNotAffectVisibleRangeOrClose() {
        let content = LivelineChartContent.candle(
            data: [], value: 11,
            candles: [
                LivelineCandle(time: 2, open: 100, high: 150, low: 50, close: 110),
                LivelineCandle(time: 8, open: 10, high: 12, low: 10, close: 11),
            ],
            candleWidth: 2,
            liveCandle: LivelineCandle(time: 3, open: 850, high: 1_000, low: 800, close: 900),
            lineData: [], lineValue: nil
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content, hiddenSeries: [], leftEdge: 6, rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.rangePoints.map(\.value), [12, 10])
        XCTAssertEqual(prepared.primaryValue, 11)
    }

    func testLiveCorrectionReplacesOnlyFirstMatchingCandleInRange() {
        let content = LivelineChartContent.candle(
            data: [], value: 100,
            candles: [
                LivelineCandle(time: 5, open: 100, high: 150, low: 50, close: 110),
                LivelineCandle(time: 5, open: 100, high: 104, low: 98, close: 102),
                LivelineCandle(time: 6, open: 102, high: 103, low: 97, close: 101),
            ],
            candleWidth: 2,
            liveCandle: LivelineCandle(time: 5, open: 100, high: 105, low: 99, close: 104),
            lineData: [], lineValue: nil
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content, hiddenSeries: [], leftEdge: 6, rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.rangePoints.map(\.value), [105, 99, 104, 98, 103, 97])
        XCTAssertEqual(prepared.primaryValue, 104)
    }

    func testLiveCorrectionPreservesLineDataAndValue() {
        let content = LivelineChartContent.candle(
            data: [LivelinePoint(time: 2, value: 150)], value: 150,
            candles: [LivelineCandle(time: 2, open: 100, high: 150, low: 90, close: 150)],
            candleWidth: 1,
            liveCandle: LivelineCandle(time: 2, open: 100, high: 105, low: 99, close: 104),
            lineData: [LivelinePoint(time: 2, value: 101)], lineValue: 102
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content, hiddenSeries: [], leftEdge: 0, rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.rangePoints.map(\.value), [101, 105, 99])
        XCTAssertEqual(prepared.primaryValue, 102)
    }

    func testVisibleLiveCandleStillContributesItsRangeAndClose() {
        let content = LivelineChartContent.candle(
            data: [
                LivelinePoint(time: 2, value: 10),
                LivelinePoint(time: 8, value: 12),
            ],
            value: 12,
            candles: [],
            candleWidth: 1,
            liveCandle: LivelineCandle(
                time: 8,
                open: 12,
                high: 20,
                low: 6,
                close: 18
            ),
            lineData: [],
            lineValue: nil
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertTrue(prepared.rangePoints.contains { $0.value == 20 })
        XCTAssertTrue(prepared.rangePoints.contains { $0.value == 6 })
        XCTAssertEqual(prepared.primaryValue, 18)
    }

    func testOffscreenLiveCandleRemainsPrimaryWhenFallbackIsNeeded() {
        let liveCandle = LivelineCandle(
            time: 100,
            open: 900,
            high: 1_000,
            low: 800,
            close: 900
        )
        let content = LivelineChartContent.candle(
            data: [],
            value: 12,
            candles: [],
            candleWidth: 1,
            liveCandle: liveCandle,
            lineData: [],
            lineValue: nil
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.rangePoints.map(\.value), [1_000, 800])
        XCTAssertEqual(prepared.primaryValue, 900)
    }

    func testLastCandleStillContributesWhenVisibleWindowNeedsFallbackData() {
        let content = LivelineChartContent.candle(
            data: [],
            value: 12,
            candles: [
                LivelineCandle(time: 100, open: 10, high: 14, low: 8, close: 12),
            ],
            candleWidth: 1,
            liveCandle: nil,
            lineData: [],
            lineValue: nil
        )

        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.rangePoints.map(\.value), [14, 8])
    }

    // MARK: - Per-frame memoization

    func testBucketWidthMatchesUniqueSortedDeltaScan() {
        // The previous implementation deduplicated, sorted, and materialized the
        // deltas every frame. The single-pass scan must agree with it.
        func reference(_ times: [TimeInterval], ratio: CGFloat, minimum: CGFloat, maximum: CGFloat) -> CGFloat {
            let sorted = Array(Set(times)).sorted()
            let deltas = zip(sorted, sorted.dropFirst())
                .map { $1 - $0 }
                .filter { $0 > 0 }
            let fallbackCount = max(sorted.count, 8)
            let bucket = deltas.min()
                ?? (layout.rightEdge - layout.leftEdge) / Double(fallbackCount)
            let width = CGFloat(bucket / max(layout.rightEdge - layout.leftEdge, 0.001)) * layout.chartWidth
            return min(max(width * ratio, minimum), maximum)
        }

        let cases: [[TimeInterval]] = [
            [],
            [4],
            [4, 4, 4],
            [0, 1, 2, 3, 4],
            [0, 0.25, 3, 3.5, 9],
            [0, 1, 1, 2, 2, 3],
            Array(stride(from: 0.0, through: 9.0, by: 0.5)),
        ]

        for times in cases {
            for ratio in [CGFloat(0.2), 0.7, 1.0] {
                XCTAssertEqual(
                    LivelineRenderer.bucketWidth(
                        sortedTimes: times,
                        layout: layout,
                        ratio: ratio,
                        minimum: 1,
                        maximum: 48
                    ),
                    reference(times, ratio: ratio, minimum: 1, maximum: 48),
                    accuracy: 0.0001,
                    "times: \(times) ratio: \(ratio)"
                )
            }
        }
    }

    func testCandleHoverKeepsFirstTieAndFormatsOnlyNeighbours() {
        func candle(_ time: Double, _ close: Double) -> LivelineCandle {
            LivelineCandle(time: time, open: 2, high: 15, low: 0, close: close)
        }

        var configuration = LivelineChartConfiguration(scrub: true, paused: true)
        var calls = 0
        configuration.formatValue = { value in
            calls += 1
            return String(value)
        }
        let candles = [candle(0, 1), candle(3, 2), candle(3, 3), candle(5, 4), candle(8, 5)]
        for rtl in [false, true] {
            var layout = self.layout
            layout.isRTL = rtl
            let state = LivelineRenderState()
            func snapshot(
                _ settled: [LivelineCandle], live: LivelineCandle?, at location: CGPoint?
            ) -> LivelineInteractionSnapshot {
                let content = LivelineChartContent.candle(
                    data: [], value: 9, candles: settled, candleWidth: 2,
                    liveCandle: live, lineData: [], lineValue: nil
                )
                let prepared = LivelineChartPreparer.prepare(
                    for: content, hiddenSeries: [], leftEdge: layout.leftEdge, rightEdge: layout.rightEdge,
                    config: configuration, includesLiveValue: false, state: state
                )
                return LivelineInteractionBuilder.snapshot(
                    content: content, prepared: prepared, layout: layout, palette: palette,
                    configuration: configuration, hiddenSeries: [], behavior: content.semantics().capabilities.hoverBehavior,
                    targetLocation: location, state: state
                )
            }

            let revision = candle(3, 14)
            let full = snapshot(candles, live: revision, at: nil)
            XCTAssertEqual(full.targets.map { $0.selection.hover.value }, [1, 14, 3, 4, 5])
            let midpoint = CGPoint(x: layout.x(for: 5), y: 90)
            calls = 0
            let narrowed = snapshot(candles, live: revision, at: midpoint)
            XCTAssertEqual(calls, 8)
            let selection = LivelineHoverResolver.resolveSelection(location: midpoint, snapshot: narrowed)
            XCTAssertEqual(selection?.hover.time, 4)
            XCTAssertEqual(selection?.hover.value, 14)

            // Check the nearest representable positions on either side of the
            // tie, then revise the close and insert a new candle between them.
            for live in [revision, candle(3, 12), candle(4, 13)] {
                let reference = snapshot(candles, live: live, at: nil)
                XCTAssertEqual(
                    LivelineHoverResolver.resolveSelection(location: midpoint, snapshot: reference)?.hover.value,
                    live.close
                )
                for x in [midpoint.x.nextDown, midpoint.x, midpoint.x.nextUp] {
                    let probe = CGPoint(x: x, y: midpoint.y)
                    let targeted = snapshot(candles, live: live, at: probe)
                    XCTAssertEqual(
                        describe(LivelineHoverResolver.resolveSelection(location: probe, snapshot: targeted)),
                        describe(LivelineHoverResolver.resolveSelection(location: probe, snapshot: reference))
                    )
                }
            }

            // Panning back leaves one visible candle and the live update offscreen.
            let single = snapshot([candle(3, 2), candle(20, 6)], live: candle(21, 7), at: midpoint)
            XCTAssertEqual(single.targets.map { $0.selection.hover.value }, [2])
        }
    }

    func testHistogramHoverInvalidatesBinsForInteriorEditsAndRuleChanges() {
        let configuration = LivelineChartConfiguration(scrub: true, paused: true)
        let state = LivelineRenderState()
        var samples = [0.0, 2, 3, 7, 8]
        let probe = CGPoint(x: layout.plotLeftX + layout.chartWidth / 8, y: layout.y(for: 0.5))
        func hover(binCount: Int) -> LivelineHoverPoint? {
            let content = LivelineChartContent.histogram(values: samples, style: .init(binning: .count(binCount)))
            // Leave the previous bins in state until the pointer requests them.
            let prepared = LivelineChartPreparer.prepare(
                for: content, hiddenSeries: [], leftEdge: layout.leftEdge, rightEdge: layout.rightEdge,
                config: configuration
            )
            let snapshot = LivelineInteractionBuilder.snapshot(
                content: content, prepared: prepared, layout: layout, palette: palette,
                configuration: configuration, hiddenSeries: [], behavior: content.semantics().capabilities.hoverBehavior,
                targetLocation: probe, state: state
            )
            return LivelineHoverResolver.resolve(location: probe, snapshot: snapshot)
        }

        XCTAssertEqual(hover(binCount: 2)?.value, 3)
        samples[2] = 6 // Same count and endpoints, different first bin.
        XCTAssertEqual(hover(binCount: 2)?.value, 2)
        let rebinned = hover(binCount: 4)
        XCTAssertEqual(rebinned?.time, 1)
        XCTAssertEqual(rebinned?.value, 1)
    }

    func testHoverNarrowingKeepsTheSameResolvedSelection() {
        var configuration = LivelineChartConfiguration(scrub: true, paused: true)
        configuration.formatValue = { String(format: "%.1f", $0) }

        let points = (0..<24).map { LivelinePoint(time: Double($0) * 0.4, value: Double($0 % 7) - 3) }
        let contents: [LivelineChartContent] = [
            .candle(
                data: points, value: 0,
                candles: points.map { LivelineCandle(time: $0.time, open: 0, high: 4, low: -4, close: $0.value) },
                candleWidth: 0.4, liveCandle: nil, lineData: points, lineValue: nil
            ),
            .bars(data: points, style: LivelineBarStyle()),
            .scatter(data: points, value: points.last?.value ?? 0, style: LivelineScatterStyle()),
            .lollipops(data: points, style: LivelineLollipopStyle()),
            .waterfall(data: points, style: LivelineWaterfallStyle()),
            .boxPlots(
                data: points.map {
                    LivelineBoxPlotPoint(
                        time: $0.time,
                        minimum: $0.value - 3,
                        lowerQuartile: $0.value - 1,
                        median: $0.value,
                        upperQuartile: $0.value + 1,
                        maximum: $0.value + 3
                    )
                },
                style: LivelineBoxPlotStyle()
            ),
            .stackedBars(
                data: points.map { LivelineStackedPoint(time: $0.time, values: [$0.value, 2, 1]) },
                style: LivelineStackedBarStyle()
            ),
            .heatmap(
                data: points.flatMap { point in
                    (0..<3).map { LivelineHeatmapCell(time: point.time, row: $0, value: point.value + Double($0)) }
                },
                style: LivelineHeatmapStyle(rowLabels: ["A", "B", "C"])
            ),
        ]

        for content in contents {
            let prepared = LivelineChartPreparer.prepare(
                for: content,
                hiddenSeries: [],
                leftEdge: layout.leftEdge,
                rightEdge: layout.rightEdge,
                config: configuration
            )
            let behavior = content.semantics().capabilities.hoverBehavior

            func snapshot(targetLocation: CGPoint?) -> LivelineInteractionSnapshot {
                LivelineInteractionBuilder.snapshot(
                    content: content,
                    prepared: prepared,
                    layout: layout,
                    palette: palette,
                    configuration: configuration,
                    hiddenSeries: [],
                    behavior: behavior,
                    targetLocation: targetLocation
                )
            }

            let full = snapshot(targetLocation: nil)
            for step in 0...20 {
                let probe = CGPoint(
                    x: layout.plotLeftX + layout.chartWidth * CGFloat(step) / 20,
                    y: layout.padding.top + layout.chartHeight * 0.4
                )
                let narrowed = snapshot(targetLocation: probe)
                // The point of narrowing: an active hover formats a handful of
                // rows rather than one per visible datum.
                XCTAssertLessThan(narrowed.targets.count, full.targets.count)
                XCTAssertEqual(
                    describe(LivelineHoverResolver.resolveSelection(location: probe, snapshot: narrowed)),
                    describe(LivelineHoverResolver.resolveSelection(location: probe, snapshot: full)),
                    "probe: \(probe) targets: \(narrowed.targets.count)"
                )
            }

            // The idle snapshot still describes every visible datum.
            XCTAssertEqual(snapshot(targetLocation: nil).targets.count, full.targets.count)
        }
    }

    func testPaletteMemoReusesResolvedPalettesUntilInputsChange() {
        let state = LivelineRenderState()
        let first = state.palette(accent: .blue, mode: .dark, lineWidth: 2)
        let repeated = state.palette(accent: .blue, mode: .dark, lineWidth: 2)
        XCTAssertEqual(state.paletteBuildCount, 1)
        XCTAssertEqual(describe(repeated), describe(first))
        XCTAssertEqual(describe(first), describe(LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2)))

        // Every input `resolve` reads has to invalidate the memo.
        _ = state.palette(accent: .blue, mode: .light, lineWidth: 2)
        XCTAssertEqual(state.paletteBuildCount, 2)
        _ = state.palette(accent: .blue, mode: .dark, lineWidth: 3)
        XCTAssertEqual(state.paletteBuildCount, 3)
        let orange = state.palette(accent: .orange, mode: .dark, lineWidth: 2)
        XCTAssertEqual(state.paletteBuildCount, 4)
        XCTAssertEqual(describe(orange), describe(LivelinePalette.resolve(accent: .orange, mode: .dark, lineWidth: 2)))

        // Interleaving accents, as a multi-series chart does, must still hit.
        _ = state.palette(accent: .blue, mode: .dark, lineWidth: 2)
        _ = state.palette(accent: .orange, mode: .dark, lineWidth: 2)
        XCTAssertEqual(state.paletteBuildCount, 4)

        state.reconcile(identity: LivelineChartIdentity(kind: .series), anchorValue: 0, window: 60)
        _ = state.palette(accent: .blue, mode: .dark, lineWidth: 2)
        XCTAssertEqual(state.paletteBuildCount, 5)
    }

    func testAutomaticThemeResolvesAgainstColorSchemeAndExplicitModesIgnoreIt() {
        XCTAssertEqual(LivelineThemeMode.automatic.resolved(colorScheme: .light), .light)
        XCTAssertEqual(LivelineThemeMode.automatic.resolved(colorScheme: .dark), .dark)

        // An explicit mode is a promise, not a preference.
        XCTAssertEqual(LivelineThemeMode.light.resolved(colorScheme: .dark), .light)
        XCTAssertEqual(LivelineThemeMode.dark.resolved(colorScheme: .light), .dark)

        // Every public entry point follows the system unless a theme is pinned.
        XCTAssertEqual(LivelineChartConfiguration().theme, .automatic)
        XCTAssertEqual(LivelineChartConfiguration(style: .standard).theme, .automatic)
        XCTAssertEqual(LivelineChartConfiguration(window: 60, endpointDecorations: false).theme, .automatic)
        XCTAssertEqual(LivelineChartConfiguration(style: .standard, endpointDecorations: false).theme, .automatic)
        XCTAssertEqual(LivelineChartAppearance().theme, .automatic)
        XCTAssertEqual(LivelineChartAppearance(style: .standard).theme, .automatic)
        XCTAssertEqual(LivelineChartConfiguration(appearance: LivelineChartAppearance()).theme, .automatic)
        XCTAssertEqual(LivelineChartConfiguration(theme: .light).theme, .light)
        XCTAssertEqual(LivelineChartConfiguration(appearance: LivelineChartAppearance(theme: .dark)).theme, .dark)
    }

    func testAutomaticThemeProducesTheSamePaletteAsTheMatchingExplicitMode() {
        let state = LivelineRenderState()
        let automaticLight = state.palette(
            accent: .blue,
            mode: LivelineThemeMode.automatic.resolved(colorScheme: .light),
            lineWidth: 2
        )
        XCTAssertEqual(describe(automaticLight), describe(LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)))

        // A scheme flip has to reach the canvas, so it must miss the memo.
        let automaticDark = state.palette(
            accent: .blue,
            mode: LivelineThemeMode.automatic.resolved(colorScheme: .dark),
            lineWidth: 2
        )
        XCTAssertEqual(state.paletteBuildCount, 2)
        XCTAssertEqual(describe(automaticDark), describe(LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2)))
        XCTAssertNotEqual(describe(automaticLight), describe(automaticDark))
    }

    private func describe(_ selection: LivelineTooltipSelection?) -> String {
        guard let selection else { return "none" }
        let rows = selection.rows.map { "\($0.label)=\($0.value)" }.joined(separator: "|")
        return [
            selection.heading ?? "",
            rows,
            "\(selection.hover.time)",
            "\(selection.hover.value)",
            "\(selection.anchor.x),\(selection.anchor.y)",
        ].joined(separator: ";")
    }

    private func describe(_ palette: LivelinePalette) -> String {
        [
            "\(palette.lineWidth)",
            "\(palette.lineRGB?.red ?? -1),\(palette.lineRGB?.green ?? -1),\(palette.lineRGB?.blue ?? -1)",
            "\(palette.gridLabelRGB)",
            "\(palette.backgroundRGB)",
            "\(palette.line)",
            "\(palette.fillTop)",
            "\(palette.tooltipBackground)",
            "\(palette.timeLabel)",
        ].joined(separator: ";")
    }
}
