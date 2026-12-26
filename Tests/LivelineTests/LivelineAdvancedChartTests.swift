import Foundation
import SwiftUI
import XCTest

@testable import Liveline

final class LivelineAdvancedChartTests: XCTestCase {
    /// The finance renderers used to round `reveal` itself rather than the mark
    /// count, which snapped every in-flight frame to the full series and made the
    /// reveal animation a no-op. Pin the monotonic ramp so that cannot return.
    func testRevealedCountRampsWithProgressRatherThanSnappingToTheFullSeries() {
        XCTAssertEqual(LivelineRenderer.revealedCount(10, reveal: 0), 0)
        XCTAssertEqual(LivelineRenderer.revealedCount(10, reveal: 0.05), 1)
        XCTAssertEqual(LivelineRenderer.revealedCount(10, reveal: 0.5), 5)
        XCTAssertEqual(LivelineRenderer.revealedCount(10, reveal: 0.91), 10)
        XCTAssertEqual(LivelineRenderer.revealedCount(10, reveal: 1), 10)

        XCTAssertEqual(LivelineRenderer.revealedCount(0, reveal: 1), 0)
        XCTAssertEqual(
            LivelineRenderer.revealedCount(10, reveal: 1.4), 10,
            "An overshooting spring must never index past the series.")
        XCTAssertEqual(LivelineRenderer.revealedCount(10, reveal: -0.2), 0)

        let counts = stride(from: 0.0, through: 1.0, by: 0.05).map {
            LivelineRenderer.revealedCount(24, reveal: $0)
        }
        XCTAssertEqual(counts, counts.sorted(), "Marks may only ever be added as the reveal advances.")
        XCTAssertGreaterThan(
            Set(counts).count, 2, "A reveal that only ever reports 0 or the total is not animating.")
    }

    func testDistributionStatisticsAreFiniteDeterministicAndRobust() throws {
        XCTAssertEqual(LivelineAdvancedMath.quantile([1, 2, 3, 4], probability: 0.25), 1.75)
        XCTAssertEqual(LivelineAdvancedMath.quantile([.nan, 8, .infinity], probability: 2), 8)
        XCTAssertEqual(LivelineAdvancedMath.quantile([], probability: 0.5), 0)

        let profile = try XCTUnwrap(
            LivelineAdvancedMath.densityProfile(
                values: [1, 2, 2, 3, .nan, .infinity],
                bandwidth: nil,
                sampleCount: 8
            )
        )
        XCTAssertEqual(profile.samples.count, 24, "Density sampling keeps a useful visual floor.")
        XCTAssertEqual(profile.minimum, 1)
        XCTAssertEqual(profile.median, 2)
        XCTAssertEqual(profile.maximum, 3)
        XCTAssertGreaterThan(profile.peakDensity, 0)
        XCTAssertTrue(
            profile.samples.allSatisfy { $0.value.isFinite && $0.density.isFinite && $0.density >= 0 })
        XCTAssertEqual(
            profile,
            LivelineAdvancedMath.densityProfile(values: [1, 2, 2, 3], bandwidth: nil, sampleCount: 8)
        )
    }

    func testDensityWindowingStaysWithinItsDocumentedKernelError() throws {
        let values = [-30.0, -12, -8, -3, -1, 0, 0.5, 2, 5, 11, 28]
        let bandwidth = 1.25
        let profile = try XCTUnwrap(
            LivelineAdvancedMath.densityProfile(
                values: values,
                bandwidth: bandwidth,
                sampleCount: 80
            )
        )
        let magnitude = values.map(abs).max() ?? 1
        let scale = max(magnitude * 2, 1)
        let gaussianScale = scale
            / (Double(values.count) * bandwidth * sqrt(2 * Double.pi))
        let tolerance = profile.peakDensity * 0.000_000_2

        for sample in profile.samples {
            let expected = values.reduce(0.0) { sum, observation in
                let z = (sample.value - observation) / bandwidth
                return sum + exp(-0.5 * z * z)
            } * gaussianScale
            XCTAssertEqual(sample.density, expected, accuracy: tolerance)
        }
    }

    func testFinanceTransformsFollowTheirPublishedRecurrences() {
        let points = [
            LivelinePoint(time: 0, value: 100),
            LivelinePoint(time: 1, value: 103),
            LivelinePoint(time: 2, value: 101),
        ]
        let bricks = LivelineAdvancedMath.renkoBricks(points: points, brickSize: 1)
        XCTAssertEqual(bricks.map(\.close), [101, 102, 103, 102, 101])
        XCTAssertEqual(bricks.map(\.isRising), [true, true, true, false, false])
        XCTAssertEqual(bricks, LivelineAdvancedMath.renkoBricks(points: points, brickSize: 1))

        let transformed = LivelineAdvancedMath.heikinAshiCandles([
            LivelineCandle(time: 0, open: 10, high: 14, low: 8, close: 12),
            LivelineCandle(time: 1, open: 12, high: 16, low: 10, close: 14),
        ])
        XCTAssertEqual(transformed.count, 2)
        XCTAssertEqual(transformed[0].open, 11)
        XCTAssertEqual(transformed[0].close, 11)
        XCTAssertEqual(transformed[0].high, 14)
        XCTAssertEqual(transformed[0].low, 8)
        XCTAssertEqual(transformed[1].open, 11)
        XCTAssertEqual(transformed[1].close, 13)
        XCTAssertEqual(transformed[1].high, 16)
        XCTAssertEqual(transformed[1].low, 10)

        let columns = LivelineAdvancedMath.pointFigureColumns(
            points: [100, 103, 99, 104].enumerated().map {
                LivelinePoint(time: Double($0.offset), value: $0.element)
            },
            boxSize: 1,
            reversalBoxes: 3
        )
        XCTAssertEqual(columns.count, 3)
        XCTAssertEqual(columns.map(\.isRising), [true, false, true])
        XCTAssertEqual(columns.map(\.low), [101, 99, 100])
        XCTAssertEqual(columns.map(\.high), [103, 102, 104])
        XCTAssertEqual(columns.map(\.boxCount), [3, 4, 5])
    }

    func testMarketDepthSortsAndAccumulatesEachSideFromTheInsideOut() {
        let curve = LivelineAdvancedMath.marketDepthCurve([
            LivelineOrderBookLevel(price: 99, bidSize: 2),
            LivelineOrderBookLevel(price: 102, askSize: 2),
            LivelineOrderBookLevel(price: 100, bidSize: 1),
            LivelineOrderBookLevel(price: 101, askSize: 1.5),
        ])

        XCTAssertEqual(curve.bestBid, 100)
        XCTAssertEqual(curve.bestAsk, 101)
        XCTAssertEqual(curve.bids.map(\.time), [99, 100])
        XCTAssertEqual(curve.bids.map(\.value), [3, 1])
        XCTAssertEqual(curve.asks.map(\.time), [101, 102])
        XCTAssertEqual(curve.asks.map(\.value), [1.5, 3.5])

        let content = LivelineAdvancedChartContent.marketDepth(
            [
                LivelineOrderBookLevel(price: 100, bidSize: 1),
                LivelineOrderBookLevel(price: 102, askSize: 1),
            ], .init())
        XCTAssertEqual(
            content.prepared(leftEdge: 0, rightEdge: 1, configuration: .init()).primaryValue,
            101
        )
    }

    func testMarketDepthOverflowFallbackRemainsFiniteAndMonotonic() {
        let large = Double.greatestFiniteMagnitude * 0.75
        let curve = LivelineAdvancedMath.marketDepthCurve([
            LivelineOrderBookLevel(price: 99, bidSize: large * 0.5),
            LivelineOrderBookLevel(price: 100, bidSize: large),
            LivelineOrderBookLevel(price: 100, bidSize: large),
            LivelineOrderBookLevel(price: 101, askSize: large),
            LivelineOrderBookLevel(price: 101, askSize: large),
            LivelineOrderBookLevel(price: 102, askSize: large * 0.5),
        ])

        XCTAssertEqual(curve.bestBid, 100)
        XCTAssertEqual(curve.bestAsk, 101)
        XCTAssertTrue((curve.bids + curve.asks).allSatisfy {
            $0.time.isFinite && $0.value.isFinite && $0.value >= 0
        })
        XCTAssertGreaterThan(curve.bids[0].value, curve.bids[1].value)
        XCTAssertLessThan(curve.asks[0].value, curve.asks[1].value)
    }

    func testMarketDepthFastPathMatchesDirectDuplicatePriceAccumulation() {
        func reference(
            _ levels: [LivelineOrderBookLevel]
        ) -> (bids: [LivelinePoint], asks: [LivelinePoint], bestBid: Double?, bestAsk: Double?) {
            var sizesByPrice: [Double: (bid: Double, ask: Double)] = [:]
            for level in levels {
                let current = sizesByPrice[level.price] ?? (0, 0)
                sizesByPrice[level.price] = (
                    current.bid + level.bidSize,
                    current.ask + level.askSize
                )
            }
            let merged = sizesByPrice.map { price, sizes in
                LivelineOrderBookLevel(
                    price: price,
                    bidSize: sizes.bid,
                    askSize: sizes.ask
                )
            }.sorted { $0.price < $1.price }

            var bidTotal = 0.0
            var bids: [LivelinePoint] = []
            for level in merged.reversed() where level.bidSize > 0 {
                bidTotal += level.bidSize
                bids.append(LivelinePoint(time: level.price, value: bidTotal))
            }
            bids.reverse()

            var askTotal = 0.0
            var asks: [LivelinePoint] = []
            for level in merged where level.askSize > 0 {
                askTotal += level.askSize
                asks.append(LivelinePoint(time: level.price, value: askTotal))
            }
            return (
                bids,
                asks,
                merged.last(where: { $0.bidSize > 0 })?.price,
                merged.first(where: { $0.askSize > 0 })?.price
            )
        }

        for seed in 0..<25 {
            var levels: [LivelineOrderBookLevel] = []
            levels.reserveCapacity(250)
            for index in 0..<250 {
                let price = 90 + Double((index * 37 + seed * 13) % 23)
                let bidSize = (index + seed).isMultiple(of: 3)
                    ? Double((index * 17 + seed) % 19) + 0.25
                    : 0
                let askSize = (index * 2 + seed).isMultiple(of: 5)
                    ? Double((index * 11 + seed * 3) % 17) + 0.5
                    : 0
                levels.append(
                    LivelineOrderBookLevel(
                        price: price,
                        bidSize: bidSize,
                        askSize: askSize
                    )
                )
            }
            let expected = reference(levels)
            let actual = LivelineAdvancedMath.marketDepthCurve(levels)

            XCTAssertEqual(actual.bids, expected.bids, "seed: \(seed)")
            XCTAssertEqual(actual.asks, expected.asks, "seed: \(seed)")
            XCTAssertEqual(actual.bestBid, expected.bestBid, "seed: \(seed)")
            XCTAssertEqual(actual.bestAsk, expected.bestAsk, "seed: \(seed)")
        }
    }

    func testPublicModelsNormalizeUnsafeInputAndStylesStayWithinRenderableBounds() {
        XCTAssertEqual(
            LivelineDistributionSeries(id: "d", label: "D", values: [1, .nan, 2]).values, [1, 2])
        XCTAssertEqual(LivelineXYPoint(id: "p", x: .nan, y: .infinity, weight: -4).x, 0)
        XCTAssertEqual(LivelineXYPoint(id: "p", x: .nan, y: .infinity, weight: -4).y, 0)
        XCTAssertEqual(LivelineXYPoint(id: "p", x: .nan, y: .infinity, weight: -4).weight, 0)
        XCTAssertEqual(LivelineTernaryPoint(id: "t", label: "T", a: -1, b: .nan, c: 2).total, 2)
        XCTAssertEqual(LivelineOrderBookLevel(price: .nan, bidSize: -1, askSize: .infinity).price, 0)
        let task = LivelineGanttTask(
            id: "g", label: "G", start: .nan, end: 4, lane: -2, progress: .infinity)
        XCTAssertEqual(task.start, 0)
        XCTAssertEqual(task.end, 4)
        XCTAssertEqual(task.lane, 0)
        XCTAssertEqual(task.progress, 0)
        XCTAssertEqual(
            LivelineRankPoint(time: .infinity, rank: .nan), LivelineRankPoint(time: 0, rank: 0))

        let interval = LivelineCandleVolume(
            time: .nan,
            open: .nan,
            high: .infinity,
            low: -2,
            close: 3,
            volume: -.infinity
        )
        XCTAssertEqual(interval.time, 0)
        XCTAssertEqual(interval.open, 0)
        XCTAssertEqual(interval.high, 3)
        XCTAssertEqual(interval.low, -2)
        XCTAssertEqual(interval.close, 3)
        XCTAssertEqual(interval.volume, 0)

        XCTAssertEqual(LivelineHorizonStyle(bandCount: 100).resolvedBandCount, 6)
        XCTAssertEqual(LivelineHexbinStyle(binsAcross: 1).resolvedBinsAcross, 4)
        XCTAssertEqual(LivelineContourStyle(levelCount: 100).resolvedLevelCount, 16)
        XCTAssertEqual(LivelineWaffleStyle(columns: 0, rows: 100).resolvedColumns, 1)
        XCTAssertEqual(LivelineWaffleStyle(columns: 0, rows: 100).resolvedRows, 40)
        XCTAssertEqual(
            LivelinePointAndFigureStyle(boxSize: .nan, reversalBoxes: 100).resolvedBoxSize, 1)
        XCTAssertEqual(
            LivelinePointAndFigureStyle(boxSize: .nan, reversalBoxes: 100).resolvedReversalBoxes, 10)

        XCTAssertTrue(
            LivelineAdvancedChartContent.horizon([LivelinePoint(time: 0, value: 1)], .init()).isEmpty)
        XCTAssertTrue(
            LivelineAdvancedChartContent.contour(
                [
                    .init(id: "0", x: 0, y: 0, value: 0),
                    .init(id: "1", x: 0, y: 1, value: 1),
                    .init(id: "2", x: 0, y: 2, value: 2),
                    .init(id: "3", x: 0, y: 3, value: 3),
                ], .init()
            ).isEmpty)
    }

    /// Renko bricks, Heikin-Ashi candles, and point-and-figure columns are derived
    /// once, in the series type, and read by range preparation, drawing, hit
    /// testing, VoiceOver, and the audio graph. Pin that they all describe the
    /// same shapes — a reader that re-derives with its own parameters would drift
    /// silently, which is exactly what owning the derivation is meant to prevent.
    func testDerivedFinanceSeriesAreComputedOnceAndAgreeAcrossEveryReader() throws {
        let prices = [100.0, 103, 99, 104, 101].enumerated().map {
            LivelinePoint(time: Double($0.offset), value: $0.element)
        }
        let renkoStyle = LivelineRenkoStyle(brickSize: 1)
        let figureStyle = LivelinePointAndFigureStyle(boxSize: 1, reversalBoxes: 3)
        let candles = [
            LivelineCandle(time: 0, open: 10, high: 14, low: 8, close: 12),
            LivelineCandle(time: 1, open: 12, high: 16, low: 10, close: 14),
        ]

        let renko = LivelineRenkoSeries(points: prices, style: renkoStyle)
        let heikin = LivelineHeikinAshiSeries(source: candles)
        let figure = LivelinePointFigureSeries(points: prices, style: figureStyle)

        // The stored derivation matches the published transform exactly.
        XCTAssertEqual(
            renko.bricks,
            LivelineAdvancedMath.renkoBricks(
                points: prices, brickSize: renkoStyle.resolvedBrickSize))
        XCTAssertEqual(heikin.candles, LivelineAdvancedMath.heikinAshiCandles(candles))
        XCTAssertEqual(
            figure.columns,
            LivelineAdvancedMath.pointFigureColumns(
                points: prices,
                boxSize: figureStyle.resolvedBoxSize,
                reversalBoxes: figureStyle.resolvedReversalBoxes))
        XCTAssertFalse(renko.bricks.isEmpty)
        XCTAssertFalse(figure.columns.isEmpty)

        let cases: [(String, LivelineAdvancedChartContent, Int)] = [
            ("Renko", .renko(renko, renkoStyle), renko.bricks.count),
            ("Heikin-Ashi", .heikinAshi(heikin, LivelineHeikinAshiStyle()), heikin.candles.count),
            ("Point and figure", .pointAndFigure(figure, figureStyle), figure.columns.count),
        ]
        let configuration = LivelineChartConfiguration()
        for (name, content, derivedCount) in cases {
            XCTAssertEqual(
                content.accessibilityEntryCount, derivedCount,
                "\(name) VoiceOver count disagrees with the derived shapes")
            XCTAssertEqual(
                content.accessibilityEntries(
                    formatValue: configuration.formatValue, formatTime: configuration.formatTime
                ).count,
                derivedCount,
                "\(name) VoiceOver entries disagree with the derived shapes")

            let targets = LivelineAdvancedInteractionBuilder.targets(
                content: content,
                layout: LivelineLayout(
                    size: CGSize(width: 360, height: 240),
                    padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
                    minValue: 90,
                    maxValue: 110,
                    leftEdge: 0,
                    rightEdge: 5
                ),
                palette: LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2),
                configuration: configuration,
                targetLocation: nil,
                textScale: .standard
            )
            XCTAssertEqual(
                targets.count, derivedCount,
                "\(name) has a hover target per derived shape")

            // Normalization is a fixed point: the series already derived on init.
            guard case .advanced(let renormalized) = LivelineChartContent.advanced(content).normalized()
            else { return XCTFail("\(name) lost its advanced content through normalization") }
            XCTAssertEqual(
                renormalized.accessibilityEntryCount, derivedCount,
                "\(name) re-derived something different when normalized again")
        }
    }

    func testEveryAdvancedChartProvidesInspectableAccessibilityAndAudioGraphData() {
        let configuration = LivelineChartConfiguration(
            formatValue: { String(format: "%.1f", $0) },
            formatTime: { "T\(Int($0))" }
        )

        for fixture in Self.fixtures {
            let content = LivelineChartContent.advanced(fixture.content)
            let model = LivelineChartAccessibilityModel.make(
                content: content,
                semantics: content.semantics(),
                configuration: configuration,
                hiddenSeries: []
            )
            XCTAssertGreaterThan(
                model.entryCount, 0, "\(fixture.name) has no inspectable accessibility entries")
            XCTAssertFalse(model.label.isEmpty, "\(fixture.name) has no accessibility chart label")
            XCTAssertFalse(model.value(at: 0).isEmpty, "\(fixture.name) has no first accessibility value")

            let audio = LivelineAdvancedAudioGraph.make(content: fixture.content, visibleRange: nil)
            XCTAssertFalse(audio.series.isEmpty, "\(fixture.name) has no Audio Graph series")
            XCTAssertTrue(
                audio.series.contains { !$0.points.isEmpty },
                "\(fixture.name) has no sonifiable Audio Graph samples"
            )
        }
    }

    func testDerivedOrdinalFinanceChartsDoNotMisrepresentColumnsAsTime() {
        let renko = LivelineChartContent.advanced(Self.fixture(named: "Renko"))
        let pointAndFigure = LivelineChartContent.advanced(Self.fixture(named: "Point and figure"))
        let horizon = LivelineChartContent.advanced(Self.fixture(named: "Horizon"))
        XCTAssertFalse(renko.semantics().capabilities.usesTimeAxis)
        XCTAssertFalse(pointAndFigure.semantics().capabilities.usesTimeAxis)
        XCTAssertTrue(renko.semantics().capabilities.usesValueAxis)
        XCTAssertTrue(pointAndFigure.semantics().capabilities.usesValueAxis)
        XCTAssertTrue(horizon.semantics().capabilities.usesTimeAxis)
        XCTAssertFalse(horizon.semantics().capabilities.usesValueAxis)
    }

    func testAdvancedInteractionTargetsShareAccessibilityScaleGeometryWithRendering() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 360, height: 240),
            padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0,
            maxValue: 20,
            leftEdge: 0,
            rightEdge: 10
        )
        let palette = LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2)
        let scale = LivelineTextScale(factor: LivelineTextScale.maximumFactor)
        let style = LivelineTernaryStyle(axisLabels: ["Compute", "Storage", "Network"])
        let point = LivelineTernaryPoint(id: "balanced", label: "Balanced", a: 2, b: 3, c: 5)
        let geometry = LivelineAdvancedLayout.ternary(style: style, layout: layout, textScale: scale)
        let expected = geometry.point(point)
        let target = try XCTUnwrap(
            LivelineAdvancedInteractionBuilder.targets(
                content: .ternary([point], style),
                layout: layout,
                palette: palette,
                configuration: .init(),
                targetLocation: nil,
                textScale: scale
            ).first)

        XCTAssertEqual(target.selection.anchor.x, expected.x, accuracy: 0.001)
        XCTAssertEqual(target.selection.anchor.y, expected.y, accuracy: 0.001)

        let ohlcStyle = LivelineOHLCVolumeStyle(volumeHeightRatio: 0.3, paneSpacing: 8)
        let ohlc = [
            LivelineCandleVolume(time: 2, open: 8, high: 14, low: 4, close: 10, volume: 40),
            LivelineCandleVolume(time: 7, open: 10, high: 18, low: 6, close: 16, volume: 70),
        ]
        let ohlcTarget = try XCTUnwrap(
            LivelineAdvancedInteractionBuilder.targets(
                content: .ohlcVolume(ohlc, ohlcStyle),
                layout: layout,
                palette: palette,
                configuration: .init(),
                targetLocation: nil,
                textScale: scale
            ).last)
        let plot = LivelineRenderer.advancedPlotRect(layout)
        let priceHeight =
            plot.height - plot.height * ohlcStyle.resolvedVolumeHeightRatio
            - ohlcStyle.resolvedPaneSpacing
        let expectedY = LivelineRenderer.mapped(
            16, from: 4...18, to: (plot.minY + priceHeight, plot.minY))
        XCTAssertEqual(ohlcTarget.selection.anchor.y, expectedY, accuracy: 0.001)
    }

    /// A `Dictionary(uniqueKeysWithValues:)` over user-supplied identifiers traps
    /// on a repeat. Every advanced chart that keys data by an identifier the
    /// caller controls has to survive duplicates instead.
    func testAdvancedLayoutsToleratesDuplicateCallerSuppliedIdentifiers() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 360, height: 240),
            padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0,
            maxValue: 20,
            leftEdge: 0,
            rightEdge: 10
        )
        let scale = LivelineTextScale.standard

        let day = Date(timeIntervalSince1970: 1_700_000_000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let sameDay = [
            LivelineCalendarValue(date: day, value: 3),
            LivelineCalendarValue(date: day.addingTimeInterval(3600), value: 9),
        ]
        let byDay = LivelineAdvancedLayout.calendarValuesByDay(sameDay, calendar: calendar)
        XCTAssertEqual(byDay.count, 1, "Two readings on one civil day share a single cell.")
        XCTAssertEqual(byDay[calendar.startOfDay(for: day)]?.value, 9, "The later reading wins.")

        let repeatedTasks = [
            LivelineGanttTask(id: "build", label: "Build", start: 0, end: 4, lane: 0),
            LivelineGanttTask(id: "build", label: "Rebuild", start: 5, end: 9, lane: 1),
        ]
        let tasksByID = LivelineAdvancedLayout.ganttTasksByID(repeatedTasks)
        XCTAssertEqual(tasksByID.count, 1)
        XCTAssertEqual(tasksByID["build"]?.label, "Build")

        let repeatedNodes = [
            LivelineNetworkNode(id: "core", label: "Core", weight: 4),
            LivelineNetworkNode(id: "core", label: "Core copy", weight: 2),
            LivelineNetworkNode(id: "edge", label: "Edge", weight: 1),
        ]
        let network = try XCTUnwrap(
            LivelineAdvancedLayout.network(
                nodes: repeatedNodes,
                edges: [LivelineNetworkEdge(source: "core", target: "edge", value: 1)],
                style: LivelineNetworkStyle(),
                layout: layout,
                textScale: scale
            ))
        XCTAssertEqual(network.placements.count, 3, "Every node is still drawn and hoverable.")
        XCTAssertEqual(network.positionsByID.count, 2, "An edge resolves to one endpoint per id.")
        XCTAssertEqual(network.placements[0].connections, 1)
        XCTAssertEqual(network.placements[2].connections, 1)
    }

    /// The chart draws one hexagon per bin, so the hover targets have to describe
    /// bins as well — one target per raw point would leave hit regions scattered
    /// away from the marks and report a single sample instead of the bin total.
    func testHexbinMembershipFollowsSlopedEdgesBeforeProjection() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 480, height: 160),
            padding: .init(top: 0, right: 0, bottom: 0, left: 0),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let radius = 1.0 / 6
        for column in [1, 2] {
            let x = Double(column) * radius * 1.5
            let y = (column == 1 ? 1.5 : 2) * radius * sqrt(3.0)
            for dx in [-0.74, 0.74] {
                for dy in [-0.85, 0.85] {
                    let sample = LivelineXYPoint(
                        id: "sample", x: x + dx * radius, y: 1 - (y + dy * radius), weight: 7)
                    let geometry = try XCTUnwrap(LivelineAdvancedLayout.hexbin(
                        points: [.init(id: "min", x: 0, y: 0), .init(id: "max", x: 1, y: 1), sample],
                        style: .init(binsAcross: 4), layout: layout, textScale: .standard))
                    let cell = try XCTUnwrap(geometry.cells.first { $0.weight >= 7 })
                    XCTAssertEqual(cell.column, column + (dx > 0 ? 1 : -1))
                    XCTAssertTrue(geometry.path(for: cell).contains(CGPoint(
                        x: geometry.plot.minX + sample.x * geometry.plot.width,
                        y: geometry.plot.minY + (1 - sample.y) * geometry.plot.height)))
                }
            }
        }
    }

    func testHorizonBandsMeetAtSourceZeroCrossing() {
        let layout = LivelineLayout(
            size: CGSize(width: 300, height: 100),
            padding: .init(top: 0, right: 0, bottom: 0, left: 0),
            minValue: -3, maxValue: 3, leftEdge: 0, rightEdge: 1)
        let plot = LivelineRenderer.advancedPlotRect(layout)
        for end in [-3.0, -1.0] {
            let area = LivelineRenderer.horizonArea(
                points: [.init(time: 0, value: 3), .init(time: 1, value: end)],
                layout: layout, bandHeight: 1)
            let crossing = 3 / (3 - end)
            for positive in [true, false] {
                for band in 0..<3 {
                    let path = LivelineRenderer.horizonBand(area, plot: plot, band: band, positive: positive)
                    for t in [0.05, 0.30, crossing, 0.85, 0.99] {
                        let signed = (3 + t * (end - 3)) * (positive ? 1 : -1)
                        XCTAssertEqual(
                            path.contains(CGPoint(x: layout.x(for: t), y: plot.midY)),
                            signed > Double(band) + 0.5)
                    }
                }
            }
        }
    }

    func testNumericFingerprintsShareStorageAndDetectInteriorRevisions() {
        var values = (0..<1_000).map { index in
            LivelineCandleVolume(time: Double(index), open: 3, high: 5, low: 2, close: 4, volume: 10)
        }
        func key(_ data: [LivelineCandleVolume]) -> LivelineContentFingerprint {
            LivelineChartContent.advanced(.ohlcVolume(data, .init())).fingerprint
        }

        let original = key(values)
        guard case let .candlesWithVolume(samples)? = original.samples else {
            return XCTFail("Expected the original candle array")
        }
        XCTAssertTrue(samples.livelineSharesStorage(with: values))
        XCTAssertTrue(original.variants.isEmpty)
        XCTAssertEqual(original, key(values.map { $0 }))

        values[500].volume += 1
        XCTAssertNotEqual(original, key(values))
        XCTAssertEqual(samples[500].volume, 10)
        values[500].volume -= 1
        XCTAssertEqual(original, key(values))
    }

    func testPointFingerprintsDistinguishKindAndDerivedSeriesSettings() {
        let points = (0..<20).map { LivelinePoint(time: Double($0), value: Double($0)) }
        func renko(size: Double) -> LivelineContentFingerprint {
            let style = LivelineRenkoStyle(brickSize: size)
            return LivelineChartContent.advanced(.renko(.init(points: points, style: style), style)).fingerprint
        }
        let horizon = LivelineChartContent.advanced(.horizon(points, .init())).fingerprint
        XCTAssertNotEqual(horizon, renko(size: 1))
        XCTAssertNotEqual(renko(size: 1), renko(size: 2))
        XCTAssertEqual(renko(size: 1), renko(size: 1))
    }

    func testGanttAccessibilityCacheTracksTaskEditsAndDependencyVisibility() {
        let config = LivelineChartConfiguration()
        func read(_ tasks: [LivelineGanttTask], showsDependencies: Bool = true)
            -> (key: LivelineAccessibilityModelKey, model: LivelineChartAccessibilityModel)
        {
            let content = LivelineChartContent.advanced(.gantt(tasks, .init(showsDependencies: showsDependencies)))
            let semantics = content.semantics()
            let key = LivelineAccessibilityModelKey.make(
                content: content, semantics: semantics, configuration: config,
                hiddenSeries: [], includeEntries: true
            )
            let model = LivelineChartAccessibilityModel.make(
                content: content, semantics: semantics, configuration: config, hiddenSeries: []
            )
            return (key, model)
        }

        var tasks = [
            LivelineGanttTask(id: "plan", label: "Plan", start: 0, end: 1, lane: 0),
            LivelineGanttTask(id: "build", label: "Build", start: 1, end: 2, lane: 1, dependencyIDs: ["plan"]),
            LivelineGanttTask(id: "ship", label: "Ship", start: 2, end: 3, lane: 2, dependencyIDs: ["build"]),
        ]
        let original = read(tasks)
        XCTAssertEqual(read(tasks.map { $0 }).key, original.key)

        tasks[1].progress = 0.5
        let revised = read(tasks)
        XCTAssertNotEqual(revised.key, original.key)
        XCTAssertNotEqual(revised.model.entries[1].value, original.model.entries[1].value)

        tasks[1].label = "Compile"
        let renamed = read(tasks)
        XCTAssertNotEqual(renamed.key, revised.key)
        XCTAssertEqual(renamed.model.entries[1].label, "Compile")
        XCTAssertTrue(renamed.model.entries[2].value.contains("Compile"))

        tasks[2].dependencyIDs = ["plan"]
        let relinked = read(tasks)
        XCTAssertNotEqual(relinked.key, renamed.key)
        XCTAssertTrue(relinked.model.entries[2].value.contains("Plan"))
        let hidden = read(tasks, showsDependencies: false)
        XCTAssertNotEqual(hidden.key, relinked.key)
        XCTAssertFalse(hidden.model.entries[2].value.contains("Plan"))
    }

    func testFingerprintPreservesNestedRecordBoundaries() {
        func parallel(_ a: [Double], _ b: [Double]) -> LivelineContentFingerprint {
            LivelineChartContent.advanced(.parallelCoordinates([
                .init(id: "a", label: "A", values: a), .init(id: "b", label: "B", values: b),
            ], .init())).fingerprint
        }
        XCTAssertNotEqual(parallel([1, 2], [3, 4, 5]), parallel([1, 2, 3], [4, 5]))

        func gantt(_ first: [String], _ second: [String]) -> LivelineContentFingerprint {
            LivelineChartContent.advanced(.gantt([
                .init(id: "a", label: "A", start: 0, end: 2, lane: 0, dependencyIDs: first),
                .init(id: "b", label: "b", start: 1, end: 3, lane: 1, dependencyIDs: second),
            ], .init())).fingerprint
        }
        XCTAssertNotEqual(gantt(["b"], []), gantt([], ["b"]))

        func mekko(_ first: Int, _ second: Int) -> LivelineContentFingerprint {
            let segment = LivelineCategoryValue(id: "b", label: "b", value: 1)
            return LivelineChartContent.advanced(.marimekko([
                .init(id: "a", label: "A", width: 1, segments: Array(repeating: segment, count: first)),
                .init(id: "b", label: "b", width: 1, segments: Array(repeating: segment, count: second)),
            ], .init())).fingerprint
        }
        XCTAssertNotEqual(mekko(1, 2), mekko(2, 1))
    }

    func testHexbinTargetsDescribeDrawnBinsRatherThanRawPoints() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 360, height: 240),
            padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0,
            maxValue: 20,
            leftEdge: 0,
            rightEdge: 10
        )
        let style = LivelineHexbinStyle(binsAcross: 4)
        let points = (0..<24).map {
            LivelineXYPoint(id: "p\($0)", x: Double($0 % 3), y: Double($0 % 2), weight: 2)
        }
        let geometry = try XCTUnwrap(
            LivelineAdvancedLayout.hexbin(
                points: points, style: style, layout: layout, textScale: .standard))
        XCTAssertLessThan(geometry.cells.count, points.count, "Points aggregate into bins.")
        XCTAssertEqual(geometry.cells.map(\.count).reduce(0, +), points.count)
        XCTAssertEqual(
            geometry.cells.map { ($0.column, $0.row) }.map { [$0.0, $0.1] },
            geometry.cells.map { ($0.column, $0.row) }.sorted { $0 < $1 }.map { [$0.0, $0.1] },
            "Bin order is stable so identical input renders identically."
        )

        let targets = LivelineAdvancedInteractionBuilder.targets(
            content: .hexbin(points, style),
            layout: layout,
            palette: LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2),
            configuration: .init(),
            targetLocation: nil,
            textScale: .standard
        )
        XCTAssertEqual(targets.count, geometry.cells.count)
        for (target, cell) in zip(targets, geometry.cells) {
            XCTAssertEqual(target.selection.anchor.x, cell.center.x, accuracy: 0.001)
            XCTAssertEqual(target.selection.anchor.y, cell.center.y, accuracy: 0.001)
        }
    }

    /// A series with no finite observations produces no density profile and so is
    /// never drawn. Hit testing has to index the drawn profiles, not the caller's
    /// array, or every remaining violin's region slides one slot out of place.
    func testViolinTargetsFollowDrawnProfilesWhenASeriesHasNoFiniteValues() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 360, height: 240),
            padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0,
            maxValue: 20,
            leftEdge: 0,
            rightEdge: 10
        )
        let style = LivelineViolinStyle()
        let series = [
            LivelineDistributionSeries(id: "empty", label: "Empty", values: []),
            LivelineDistributionSeries(id: "real", label: "Real", values: [1, 2, 3, 4]),
        ]
        let geometry = LivelineAdvancedLayout.violin(
            series: series, style: style, layout: layout, textScale: .standard)
        XCTAssertEqual(geometry.profiles.count, 1)
        XCTAssertEqual(geometry.profiles[0].series.id, "real")

        let targets = LivelineAdvancedInteractionBuilder.targets(
            content: .violin(series, style),
            layout: layout,
            palette: LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2),
            configuration: .init(),
            targetLocation: nil,
            textScale: .standard
        )
        let target = try XCTUnwrap(targets.first)
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(
            target.selection.anchor.x, geometry.centerX(at: 0), accuracy: 0.001,
            "The region sits on the violin that is actually painted."
        )
        XCTAssertEqual(target.selection.heading, "Real")
    }

    func testMarimekkoDefaultGuttersAreUniformAndPixelAligned() {
        let style = LivelineMarimekkoStyle()
        XCTAssertEqual(style.resolvedColumnSpacing, 1)
        XCTAssertEqual(style.resolvedSegmentSpacing, 1)

        let columns = [
            LivelineMarimekkoColumn(
                id: "a", label: "A", width: 3,
                segments: [
                    .init(id: "one", label: "One", value: 2),
                    .init(id: "two", label: "Two", value: 1),
                ]),
            LivelineMarimekkoColumn(
                id: "b", label: "B", width: 2,
                segments: [
                    .init(id: "one", label: "One", value: 1),
                    .init(id: "two", label: "Two", value: 1),
                ]),
        ]
        let raw = LivelineVisualGeometry.marimekko(
            columns: columns,
            in: CGRect(x: 0.1, y: 0.2, width: 101, height: 103),
            columnSpacing: style.resolvedColumnSpacing,
            segmentSpacing: style.resolvedSegmentSpacing
        )
        let geometry = LivelineVisualGeometry.pixelAligned(raw, displayScale: 3)

        let columnGap = geometry[1].rect.minX - geometry[0].rect.maxX
        let segmentGap = geometry[0].segments[0].rect.minY - geometry[0].segments[1].rect.maxY
        XCTAssertEqual(columnGap, 1, accuracy: 0.000_1)
        XCTAssertEqual(segmentGap, columnGap, accuracy: 0.000_1)

        for rect in geometry.flatMap({ column in
            [column.rect] + column.segments.map(\.rect)
        }) {
            for edge in [rect.minX, rect.minY, rect.maxX, rect.maxY] {
                XCTAssertEqual(edge * 3, (edge * 3).rounded(), accuracy: 0.000_1)
            }
        }
    }

    func testMarimekkoGeometryBudgetsOnlyInternalGapsAndPreservesProportions() throws {
        let columns = [
            LivelineMarimekkoColumn(
                id: "a", label: "A", width: 46,
                segments: [
                    .init(id: "one", label: "One", value: 62),
                    .init(id: "two", label: "Two", value: 28),
                    .init(id: "three", label: "Three", value: 10),
                ]),
            LivelineMarimekkoColumn(
                id: "b", label: "B", width: 32,
                segments: [
                    .init(id: "one", label: "One", value: 45),
                    .init(id: "two", label: "Two", value: 55),
                ]),
            LivelineMarimekkoColumn(
                id: "c", label: "C", width: 22,
                segments: [.init(id: "one", label: "One", value: 100)]),
        ]
        let body = CGRect(x: 10, y: 20, width: 500, height: 240)
        let geometry = LivelineVisualGeometry.marimekko(
            columns: columns,
            in: body,
            columnSpacing: 3,
            segmentSpacing: 2
        )

        XCTAssertEqual(geometry.count, 3)
        XCTAssertEqual(geometry[0].rect.minX, body.minX, accuracy: 0.000_1)
        XCTAssertEqual(geometry[2].rect.maxX, body.maxX, accuracy: 0.000_1)
        XCTAssertEqual(geometry[1].rect.minX - geometry[0].rect.maxX, 3, accuracy: 0.000_1)
        XCTAssertEqual(geometry[2].rect.minX - geometry[1].rect.maxX, 3, accuracy: 0.000_1)
        XCTAssertEqual(
            geometry[0].rect.width / geometry[1].rect.width,
            CGFloat(46) / 32,
            accuracy: 0.000_1)
        XCTAssertEqual(
            geometry[1].rect.width / geometry[2].rect.width,
            CGFloat(32) / 22,
            accuracy: 0.000_1)

        let firstSegments = geometry[0].segments
        XCTAssertEqual(firstSegments[0].rect.maxY, body.maxY, accuracy: 0.000_1)
        XCTAssertEqual(firstSegments[2].rect.minY, body.minY, accuracy: 0.000_1)
        XCTAssertEqual(firstSegments[0].rect.minY - firstSegments[1].rect.maxY, 2, accuracy: 0.000_1)
        XCTAssertEqual(firstSegments[1].rect.minY - firstSegments[2].rect.maxY, 2, accuracy: 0.000_1)

        let layout = LivelineLayout(
            size: CGSize(width: 540, height: 280),
            padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0,
            maxValue: 100,
            leftEdge: 0,
            rightEdge: 1
        )
        let style = LivelineMarimekkoStyle(columnSpacing: 3, segmentSpacing: 2)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)
        let targets = LivelineAdvancedInteractionBuilder.targets(
            content: .marimekko(columns, style),
            layout: layout,
            palette: palette,
            configuration: .init(),
            targetLocation: nil,
            textScale: .init(factor: 1)
        )
        XCTAssertEqual(targets.count, 6)
        XCTAssertEqual(targets[0].selection.anchor.x, targets[1].selection.anchor.x, accuracy: 0.000_1)
        XCTAssertEqual(targets[3].selection.anchor.x, targets[4].selection.anchor.x, accuracy: 0.000_1)
        XCTAssertLessThan(targets[0].selection.anchor.x, targets[3].selection.anchor.x)
        XCTAssertLessThan(targets[3].selection.anchor.x, targets[5].selection.anchor.x)
    }

    func testContourGeometryIsDenseStitchedAndSafeForDuplicateCoordinates() {
        var samples = (0..<9).flatMap { y in
            (0..<9).map { x in
                let dx = Double(x) - 4
                let dy = Double(y) - 4
                return LivelineContourSample(
                    id: "\(x)-\(y)",
                    x: Double(x),
                    y: Double(y),
                    value: exp(-(dx * dx + dy * dy) / 5) * 100
                )
            }
        }
        samples.append(.init(id: "duplicate", x: 4, y: 4, value: 98))
        let geometry = LivelineVisualGeometry.contour(
            samples: samples,
            levelCount: 6,
            plot: CGRect(x: 10, y: 20, width: 320, height: 240),
            subdivisions: 8
        )

        XCTAssertEqual(geometry.fillCells.count, 64 * 64)
        XCTAssertTrue(geometry.fillCells.allSatisfy { $0.rect.width > 0 && $0.rect.height > 0 })
        XCTAssertEqual(Set(geometry.lines.map(\.level)), Set(1..<6))
        XCTAssertTrue(geometry.lines.allSatisfy { $0.points.count > 8 })
        XCTAssertTrue(geometry.lines.allSatisfy(\.isClosed))
        XCTAssertTrue(
            geometry.lines.flatMap(\.points).allSatisfy {
                $0.x.isFinite && $0.y.isFinite
                    && $0.x >= 10 && $0.x <= 330
                    && $0.y >= 20 && $0.y <= 260
            })
    }

    func testContourDenseSamplingMatchesCoordinateLookupOnNonuniformGrid() throws {
        let xs = [-3.0, -0.5, 2, 9]
        let ys = [-4.0, 1, 1.5, 8]
        let samples = ys.enumerated().flatMap { yIndex, y in
            xs.enumerated().map { xIndex, x in
                LivelineContourSample(
                    id: "\(xIndex)-\(yIndex)",
                    x: x,
                    y: y,
                    value: x * x - y * 1.7 + x * y * 0.25
                )
            }
        }
        let sampler = try XCTUnwrap(LivelineContourSampler(samples: samples))
        let subdivisions = 7
        let columnCount = (xs.count - 1) * subdivisions + 1
        let rowCount = (ys.count - 1) * subdivisions + 1

        for denseY in 0..<rowCount {
            let initialCellY = min(denseY / subdivisions, ys.count - 2)
            let initialLocalY = Double(denseY - initialCellY * subdivisions)
                / Double(subdivisions)
            let y = ys[initialCellY]
                + (ys[initialCellY + 1] - ys[initialCellY]) * initialLocalY
            let cellY = y >= ys[initialCellY + 1]
                ? min(initialCellY + 1, ys.count - 2)
                : initialCellY
            let localY = (y - ys[cellY]) / (ys[cellY + 1] - ys[cellY])

            for denseX in 0..<columnCount {
                let initialCellX = min(denseX / subdivisions, xs.count - 2)
                let initialLocalX = Double(denseX - initialCellX * subdivisions)
                    / Double(subdivisions)
                let x = xs[initialCellX]
                    + (xs[initialCellX + 1] - xs[initialCellX]) * initialLocalX
                let cellX = x >= xs[initialCellX + 1]
                    ? min(initialCellX + 1, xs.count - 2)
                    : initialCellX
                let localX = (x - xs[cellX]) / (xs[cellX + 1] - xs[cellX])

                XCTAssertEqual(
                    sampler.normalizedValue(
                        cellX: cellX,
                        cellY: cellY,
                        localX: localX,
                        localY: localY
                    ),
                    try XCTUnwrap(sampler.normalizedValue(x: x, y: y)),
                    accuracy: 0.000_000_000_001,
                    "dense coordinate: (\(denseX), \(denseY))"
                )
            }
        }
    }

    func testContourSaddlesResolveBothAmbiguousMasksFromTheCellCenter() {
        func topology(_ cornerValues: [Double]) -> Set<[Int]> {
            let coordinates = [(0.0, 0.0), (1, 0), (1, 1), (0, 1)]
            let samples = zip(coordinates, cornerValues).enumerated().map { index, pair in
                LivelineContourSample(
                    id: String(index),
                    x: pair.0.0,
                    y: pair.0.1,
                    value: pair.1
                )
            }
            let geometry = LivelineVisualGeometry.contour(
                samples: samples,
                levelCount: 2,
                plot: CGRect(x: 0, y: 0, width: 100, height: 100),
                subdivisions: 1
            )

            func edge(of point: CGPoint) -> Int {
                if abs(point.y - 100) < 0.000_001 { return 0 }
                if abs(point.x - 100) < 0.000_001 { return 1 }
                if abs(point.y) < 0.000_001 { return 2 }
                if abs(point.x) < 0.000_001 { return 3 }
                return -1
            }

            return Set(geometry.lines.map { line in
                [edge(of: line.points.first ?? .zero), edge(of: line.points.last ?? .zero)].sorted()
            })
        }

        XCTAssertEqual(topology([1, 0, 1, 0]), Set([[0, 1], [2, 3]]))
        XCTAssertEqual(topology([1, 0, 0.51, 0]), Set([[0, 3], [1, 2]]))
        XCTAssertEqual(topology([0, 1, 0, 1]), Set([[0, 3], [1, 2]]))
        XCTAssertEqual(topology([0, 1, 0, 0.51]), Set([[0, 1], [2, 3]]))
    }

    func testGanttDependencyIndexKeepsFirstMatchAcrossViewportsAndRefreshesAfterEdits() {
        var tasks = [
            LivelineGanttTask(id: "plan", label: "Plan", start: 0, end: 1, lane: 0),
            LivelineGanttTask(id: "build", label: "Build", start: 1, end: 2, lane: 1),
            LivelineGanttTask(id: "build", label: "Rebuild", start: 6, end: 7, lane: 2),
            LivelineGanttTask(
                id: "ship", label: "Ship", start: 8, end: 9, lane: 3,
                dependencyIDs: ["build", "missing", "plan"]),
        ]
        let state = LivelineRenderState()
        state.reconcile(identity: .init(kind: .gantt), anchorValue: 1, window: 5)
        var layout = LivelineLayout(
            size: CGSize(width: 360, height: 240),
            padding: LivelineResolvedPadding(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 4, leftEdge: 0, rightEdge: 5)
        XCTAssertEqual(
            LivelineAdvancedLayout.ganttTaskIndicesIntersectingViewport(tasks, layout: layout),
            [0, 1])
        let first = state.ganttTaskIndicesByID(tasks)
        XCTAssertEqual(first["build"], 1)

        layout.leftEdge = 5
        layout.rightEdge = 10
        XCTAssertEqual(
            LivelineAdvancedLayout.ganttTaskIndicesIntersectingViewport(tasks, layout: layout),
            [2, 3])
        let reused = state.ganttTaskIndicesByID(tasks)
        XCTAssertEqual(tasks[3].dependencyIDs.compactMap { reused[$0] }, [1, 0])
        XCTAssertEqual(state.ganttIndexBuildCount, 1)

        tasks[1].id = "prototype"
        let revised = state.ganttTaskIndicesByID(tasks)
        XCTAssertEqual(revised["prototype"], 1)
        XCTAssertEqual(revised["build"], 2)
        XCTAssertEqual(state.ganttIndexBuildCount, 2)

        state.reconcile(identity: .init(kind: .line), anchorValue: 1, window: 5)
        state.reconcile(identity: .init(kind: .gantt), anchorValue: 1, window: 5)
        _ = state.ganttTaskIndicesByID(tasks)
        XCTAssertEqual(state.ganttIndexBuildCount, 3)
    }

    func testContourGeometryCacheTracksDataStyleAndPlotChanges() {
        let samples = (0..<3).flatMap { y in
            (0..<3).map { x in
                LivelineContourSample(
                    id: "\(x)-\(y)",
                    x: Double(x),
                    y: Double(y),
                    value: Double(x * x + y)
                )
            }
        }
        let state = LivelineRenderState()
        let plot = CGRect(x: 10, y: 20, width: 240, height: 160)

        _ = state.contourGeometry(
            samples: samples, levelCount: 6, plot: plot, subdivisions: 8)
        _ = state.contourGeometry(
            samples: samples, levelCount: 6, plot: plot, subdivisions: 8)
        XCTAssertEqual(state.contourGeometryBuildCount, 1)

        var changed = samples
        changed[4].value += 0.25
        _ = state.contourGeometry(
            samples: changed, levelCount: 6, plot: plot, subdivisions: 8)
        XCTAssertEqual(state.contourGeometryBuildCount, 2)

        _ = state.contourGeometry(
            samples: changed,
            levelCount: 7,
            plot: plot.insetBy(dx: 1, dy: 1),
            subdivisions: 8
        )
        XCTAssertEqual(state.contourGeometryBuildCount, 3)
    }

    func testDirectLabelDistributionPreservesSpacingAndValueAxisSkipsLegendGutter() {
        let positions = LivelineVisualGeometry.distributedLabelPositions(
            [95, 95, 95],
            minimum: 0,
            maximum: 100,
            spacing: 20
        )
        XCTAssertEqual(positions, [60, 80, 100])

        let mixed = LivelineVisualGeometry.distributedLabelPositions(
            [90, 10, 12],
            minimum: 0,
            maximum: 100,
            spacing: 20
        )
        XCTAssertEqual(mixed[0], 90, accuracy: 0.000_1)
        XCTAssertEqual(mixed[1], 10, accuracy: 0.000_1)
        XCTAssertEqual(mixed[2], 30, accuracy: 0.000_1)

        let ltr = LivelineLayout(
            size: CGSize(width: 300, height: 200),
            padding: .init(top: 10, right: 50, bottom: 20, left: 10),
            minValue: 0,
            maxValue: 1,
            leftEdge: 0,
            rightEdge: 1,
            dataRightReserve: 32
        )
        XCTAssertEqual(ltr.valueAxisLabelX(offset: 6), 256, accuracy: 0.000_1)

        let rtl = LivelineLayout(
            size: CGSize(width: 300, height: 200),
            padding: .init(top: 10, right: 10, bottom: 20, left: 50),
            minValue: 0,
            maxValue: 1,
            leftEdge: 0,
            rightEdge: 1,
            dataLeftReserve: 32,
            isRTL: true
        )
        XCTAssertEqual(rtl.valueAxisLabelX(offset: 6), 44, accuracy: 0.000_1)
    }

    func testDenseAdvancedLayoutsKeepPositiveGeometryAndBoundSymbolWork() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 120, height: 90),
            padding: .init(top: 5, right: 5, bottom: 5, left: 5),
            minValue: 0, maxValue: 100, leftEdge: 0, rightEdge: 10)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let days = (0..<365).map { offset in
            LivelineCalendarValue(
                date: calendar.date(byAdding: .day, value: offset, to: start)!, value: Double(offset + 1))
        }
        let calendarGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.calendar(
                values: days,
                style: .init(calendar: calendar, cellSpacing: 8),
                layout: layout,
                textScale: .standard))
        XCTAssertGreaterThan(calendarGeometry.cell, 0)

        let waffle = LivelineAdvancedLayout.waffle(
            values: [.init(id: "all", label: "All", value: 1)],
            style: .init(columns: 40, rows: 40, spacing: 10, showsLegend: false),
            layout: layout,
            textScale: .standard)
        XCTAssertGreaterThan(waffle.cell, 0)

        let tasks = (0..<20).map {
            LivelineGanttTask(id: "\($0)", label: "Task", start: 0, end: 10, lane: $0)
        }
        let gantt = LivelineAdvancedLayout.gantt(
            tasks: tasks, style: .init(rowSpacing: 20), layout: layout, textScale: .standard)
        XCTAssertLessThan(gantt.rowSpacing, gantt.slot)
        XCTAssertGreaterThan(gantt.rect(for: tasks.last!, layout: layout).height, 0)

        let levels = (0..<80).map { LivelinePriceVolume(price: Double($0), volume: 1) }
        let volume = LivelineAdvancedLayout.volumeProfile(
            levels: levels, style: .init(barSpacing: 12), layout: layout, textScale: .standard)
        XCTAssertLessThan(volume.barSpacing, volume.slot)
        XCTAssertGreaterThan(volume.rect(at: 0).height, 0)

        let column = LivelinePointFigureColumn(
            index: 0, isRising: true, low: 0, high: 100, boxSize: 0.000_001)
        let figure = LivelineAdvancedLayout.pointAndFigure(
            columns: [column], style: .init(boxSize: 0.000_001, columnSpacing: 20),
            layout: layout, textScale: .standard)
        XCTAssertGreaterThan(figure.box, 0)
        XCTAssertLessThanOrEqual(figure.symbolIndices(for: column).count, 2_048)
    }

    func testChordGeometryPartitionsLinksAndHandlesLargeGapsAndSelfLinks() {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 10, right: 10, bottom: 10, left: 10),
            minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 1)
        let links = [
            LivelineChordLink(source: "A", target: "A", value: 2),
            LivelineChordLink(source: "A", target: "B", value: 3),
            LivelineChordLink(source: "A", target: "C", value: 1),
        ]
        let geometry = LivelineAdvancedLayout.chord(
            links: links, style: .init(gapDegrees: 12), layout: layout, textScale: .standard)
        XCTAssertEqual(geometry.arcs.map(\.label), ["A", "B", "C"])
        XCTAssertEqual(geometry.ribbons.count, links.count)
        let aEndpoints = geometry.ribbons.flatMap { ribbon -> [ClosedRange<Double>] in
            var result: [ClosedRange<Double>] = []
            if ribbon.link.source == "A" { result.append(ribbon.sourceStart...ribbon.sourceEnd) }
            if ribbon.link.target == "A" { result.append(ribbon.targetStart...ribbon.targetEnd) }
            return result
        }.sorted { $0.lowerBound < $1.lowerBound }
        for pair in zip(aEndpoints, aEndpoints.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.0.upperBound, pair.1.lowerBound + 0.000_001)
        }
        let first = geometry.arcs.first!.start
        let last = geometry.arcs.last!.end
        XCTAssertLessThanOrEqual(last - first, 2 * Double.pi + 0.000_001)
    }

    func testAggregatedMarksProduceOneMatchingHoverTarget() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 20, leftEdge: 0, rightEdge: 10)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let calendarTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .calendarHeatmap([
                .init(date: day, value: 2),
                .init(date: day.addingTimeInterval(3_600), value: 8),
            ], .init(calendar: calendar)),
            layout: layout, palette: palette, configuration: .init(),
            targetLocation: nil, textScale: .standard)
        XCTAssertEqual(calendarTargets.count, 1)
        XCTAssertEqual(calendarTargets[0].selection.hover.value, 8)

        let contour = [
            LivelineContourSample(id: "a", x: 0, y: 0, value: 2),
            LivelineContourSample(id: "b", x: 0, y: 0, value: 6),
            LivelineContourSample(id: "c", x: 1, y: 0, value: 1),
            LivelineContourSample(id: "d", x: 0, y: 1, value: 2),
            LivelineContourSample(id: "e", x: 1, y: 1, value: 3),
        ]
        let contourTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .contour(contour, .init()), layout: layout, palette: palette,
            configuration: .init(), targetLocation: nil, textScale: .standard)
        XCTAssertEqual(contourTargets.count, 4)
        XCTAssertEqual(contourTargets.first { $0.selection.hover.time == 0 }?.selection.hover.value, 4)
    }

    func testPolarAreaBoundsGapsAndPreservesAnnularAreaRatios() {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 10, right: 10, bottom: 10, left: 10),
            minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 1)
        let crowded = (0..<25).map {
            LivelineCategoryValue(id: "\($0)", label: "\($0)", value: 1)
        }
        let crowdedGeometry = LivelineAdvancedLayout.polarArea(
            values: crowded, style: .init(gapDegrees: 15), layout: layout, textScale: .standard)
        XCTAssertTrue(crowdedGeometry.wedges.allSatisfy { $0.sweep > 0 })

        let annular = LivelineAdvancedLayout.polarArea(
            values: [
                .init(id: "small", label: "Small", value: 1),
                .init(id: "large", label: "Large", value: 4),
            ], style: .init(innerRadiusRatio: 0.75, gapDegrees: 0),
            layout: layout, textScale: .standard)
        let areas = annular.wedges.map {
            Double($0.radius * $0.radius - annular.innerRadius * annular.innerRadius)
        }
        XCTAssertEqual(areas[0] / areas[1], 0.25, accuracy: 0.000_1)
    }

    func testBumpAndParallelTargetsFollowVisibleAndFinalGeometry() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 1, maxValue: 3, leftEdge: 2, rightEdge: 4)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)
        let rank = LivelineRankSeries(
            id: "team", label: "Falcons",
            points: (0...6).map { .init(time: Double($0), rank: Double($0 % 3 + 1)) })
        let bumpTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .bump([rank], .init()), layout: layout, palette: palette,
            configuration: .init(), targetLocation: nil, textScale: .standard)
        XCTAssertEqual(bumpTargets.count, 3)
        XCTAssertTrue(bumpTargets.allSatisfy { $0.selection.heading == "Falcons" })
        XCTAssertFalse(
            LivelineChartContent.advanced(.bump([rank], .init())).semantics().capabilities
                .usesCartesianGrid)

        var rtl = layout
        rtl.isRTL = true
        let ltrGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.bump(
                series: [rank], style: .init(), layout: layout, textScale: .standard))
        let rtlGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.bump(
                series: [rank], style: .init(), layout: rtl, textScale: .standard))
        XCTAssertEqual(
            ltrGeometry.x(time: 4) + rtlGeometry.x(time: 4),
            layout.plotLeftX + layout.rightX,
            accuracy: 0.001)

        let records = [
            LivelineParallelRecord(id: "short", label: "Short", values: [1, 2]),
            LivelineParallelRecord(id: "long", label: "Long", values: [1, 2, 3]),
        ]
        let parallel = try XCTUnwrap(
            LivelineAdvancedLayout.parallelCoordinates(
                records: records, layout: layout, textScale: .standard))
        let parallelTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .parallelCoordinates(records, .init()), layout: layout, palette: palette,
            configuration: .init(), targetLocation: nil, textScale: .standard)
        XCTAssertEqual(parallelTargets[0].selection.anchor.x, parallel.x(axis: 1), accuracy: 0.001)
    }

    func testParallelCoordinateRangesUseOnlyRecordsThatReachEachAxis() {
        let records = [
            LivelineParallelRecord(id: "empty", label: "Empty", values: []),
            LivelineParallelRecord(id: "short", label: "Short", values: [2]),
            LivelineParallelRecord(id: "long", label: "Long", values: [7, -4, 9, -3]),
            LivelineParallelRecord(id: "middle", label: "Middle", values: [3, -8, 9]),
        ]
        XCTAssertEqual(
            LivelineAdvancedLayout.parallelCoordinateRanges(records: records, axisCount: 5),
            [2...7, -8 ... -4, 9...9, -3 ... -3, 0...1])
        XCTAssertEqual(
            LivelineAdvancedLayout.parallelCoordinateRanges(records: records, axisCount: 1),
            [2...7])
        XCTAssertEqual(
            LivelineAdvancedLayout.parallelCoordinateRanges(records: [], axisCount: 0), [])
    }

    func testParallelCoordinateRangesPreserveTiesAndNormalizedValues() throws {
        let maximum = Double.greatestFiniteMagnitude
        let records = [
            LivelineParallelRecord(id: "a", label: "A", values: [-0.0, .nan, maximum, -2]),
            LivelineParallelRecord(id: "b", label: "B", values: [0, .infinity, -maximum, -.infinity]),
        ]
        let ranges = LivelineAdvancedLayout.parallelCoordinateRanges(records: records, axisCount: 4)
        XCTAssertEqual(ranges, [0...0, 0...0, -maximum...maximum, -2...0])
        let tied = try XCTUnwrap(ranges.first)
        XCTAssertEqual(tied.lowerBound.sign, .minus)
        XCTAssertEqual(tied.upperBound.sign, .minus)
    }

    func testTernaryAudioSharesTheCompositionScaleWithRelativeMagnitude() {
        let audio = LivelineAdvancedAudioGraph.make(content: .ternary([
            .init(id: "a", label: "A", a: 2, b: 8, c: 0, magnitude: 250_000),
            .init(id: "b", label: "B", a: 8, b: 2, c: 0, magnitude: 1_000_000),
            .init(id: "invalid", label: "Empty", a: 0, b: 0, c: 0, magnitude: 9_000_000),
        ], .init()), visibleRange: nil)
        XCTAssertEqual(audio.valueRange, 0...1)
        XCTAssertEqual(audio.series.first?.points.map(\.value), [0.2, 0.8])
        XCTAssertEqual(audio.series.last?.points.map(\.value), [0.25, 1])

        let zero = LivelineAdvancedAudioGraph.make(content: .ternary([
            .init(id: "a", label: "A", a: 1, b: 0, c: 0, magnitude: 0)
        ], .init()), visibleRange: nil)
        XCTAssertEqual(zero.series.last?.points.first?.value, 0)
    }

    func testTernarySelectionCoversLargeMarkersAndRetainsMinimumHitRadius() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 480, height: 320),
            padding: .init(top: 0, right: 0, bottom: 0, left: 0),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let targets = LivelineAdvancedInteractionBuilder.targets(
            content: .ternary([
                .init(id: "big", label: "Big", a: 1, b: 3, c: 1, magnitude: 100),
                .init(id: "small", label: "Small", a: 1, b: 1, c: 3, magnitude: 0),
            ], .init(pointSizeRange: 4...40)),
            layout: layout, palette: .resolve(accent: .blue, mode: .dark, lineWidth: 2),
            configuration: .init(), targetLocation: nil, textScale: .standard)
        let snapshot = LivelineInteractionSnapshot(
            layout: layout, points: [], behavior: .none, isEnabled: true, targets: targets)
        func selection(_ target: LivelineInteractionTarget, offset: CGFloat) -> String? {
            let center = target.selection.anchor
            return LivelineHoverResolver.resolveSelection(
                location: CGPoint(x: center.x + offset, y: center.y), snapshot: snapshot)?.heading
        }
        let large = try XCTUnwrap(targets.first)
        let small = try XCTUnwrap(targets.last)
        XCTAssertEqual(selection(large, offset: 15), "Big")
        XCTAssertNil(selection(large, offset: 21))
        XCTAssertEqual(selection(small, offset: 9), "Small")
        XCTAssertNil(selection(small, offset: 11))
    }

    func testNetworkAudioCountsEachEdgeOncePerEndpointOnTheFirstMatchingNode() throws {
        let network = LivelineAdvancedChartContent.network(
            [
                .init(id: "a", label: "Alpha"),
                .init(id: "a", label: "Copy"),
                .init(id: "b", label: "Beta"),
                .init(id: "c", label: "Isolated"),
            ],
            [
                .init(source: "a", target: "b", value: 2),
                .init(source: "a", target: "b", value: 3),
                .init(source: "a", target: "a", value: 4),
                .init(source: "missing", target: "b", value: 5),
                .init(source: "b", target: "missing", value: 0),
            ], .init())
        let audio = LivelineAdvancedAudioGraph.make(content: network, visibleRange: nil)
        let connections = try XCTUnwrap(
            audio.series.first { $0.name == LivelineStrings.labelConnections })
        XCTAssertEqual(connections.points.map(\.value), [3, 0, 4, 0])
        let flow = try XCTUnwrap(audio.series.first { $0.name == LivelineStrings.labelFlow })
        XCTAssertEqual(flow.points.map(\.value), [2, 3, 4, 5])
        let format = LivelineStrings.labelFlowRouteFormat
        let routes = [
            String(format: format, "Alpha", "Beta"),
            String(format: format, "Alpha", "Beta"),
            String(format: format, "Alpha", "Alpha"),
            String(format: format, "missing", "Beta"),
        ]
        XCTAssertEqual(flow.points.compactMap(\.category), routes)
        XCTAssertEqual(audio.categoryOrder, ["Alpha", "Copy", "Beta", "Isolated"] + routes)

        let normalized = LivelineAdvancedAudioGraph.make(
            content: network.normalized(), visibleRange: nil)
        let counts = normalized.series.first { $0.name == LivelineStrings.labelConnections }
        XCTAssertEqual(counts?.points.map(\.value), [2, 0, 2, 0])
    }

    func testFinancialAudioPreservesPricesThatRoundToTheSameLabel() {
        let profile = LivelineAdvancedChartContent.volumeProfile([
            .init(price: 100.001, volume: 5), .init(price: 100.002, volume: 7),
        ], .init())
        let depth = LivelineAdvancedChartContent.marketDepth([
            .init(price: 100.001, bidSize: 5), .init(price: 100.002, askSize: 7),
        ], .init())
        for content in [profile, depth] {
            let audio = LivelineAdvancedAudioGraph.make(
                content: content, visibleRange: nil, formatValue: { String(format: "$%.2f", $0) })
            XCTAssertEqual(audio.categoryOrder, ["$100.00 (100.001)", "$100.00 (100.002)"])
            XCTAssertEqual(audio.series.flatMap { $0.points.compactMap(\.category) }, audio.categoryOrder)
            XCTAssertEqual(audio.series.flatMap { $0.points.map(\.value) }, [5, 7])
        }
    }

    func testAdvancedAudioGraphMatchesRenderedDimensionsAndViewport() {
        let distributions = [
            LivelineDistributionSeries(id: "empty", label: "Empty", values: []),
            LivelineDistributionSeries(id: "real", label: "Real", values: [2, 3, 4]),
        ]
        let distributionAudio = LivelineAdvancedAudioGraph.make(
            content: .violin(distributions, .init()), visibleRange: nil)
        XCTAssertEqual(distributionAudio.categoryOrder, ["Real"])

        let ganttAudio = LivelineAdvancedAudioGraph.make(
            content: .gantt([
                .init(id: "overlap", label: "Overlap", start: 0, end: 8, lane: 0),
                .init(id: "outside", label: "Outside", start: 0, end: 1, lane: 1),
            ], .init()), visibleRange: 5...10)
        XCTAssertEqual(ganttAudio.series[0].points.count, 1)
        XCTAssertEqual(ganttAudio.series[0].points[0].time, 5)

        let marimekkoAudio = LivelineAdvancedAudioGraph.make(
            content: .marimekko([
                .init(
                    id: "one", label: "One", width: 2,
                    segments: [.init(id: "a", label: "A", value: 3)])
            ], .init()), visibleRange: nil)
        XCTAssertEqual(marimekkoAudio.series.map(\.name), [LivelineStrings.labelColumnWidth, "A"])

        let volumeAudio = LivelineAdvancedAudioGraph.make(
            content: .volumeProfile([
                .init(price: 100, volume: 0), .init(price: 101, volume: 5),
            ], .init()), visibleRange: nil, formatValue: { "P\(Int($0))" })
        XCTAssertEqual(volumeAudio.categoryOrder, ["P101"])

        let depthAudio = LivelineAdvancedAudioGraph.make(
            content: .marketDepth([.init(price: 99, bidSize: 2)], .init()),
            visibleRange: nil, formatValue: { "P\(Int($0))" })
        XCTAssertTrue(depthAudio.isCategorical)
        XCTAssertEqual(depthAudio.categoryOrder, ["P99"])

        let renkoStyle = LivelineRenkoStyle(brickSize: 1)
        let renkoAudio = LivelineAdvancedAudioGraph.make(
            content: .renko(
                .init(points: [.init(time: 0, value: 100), .init(time: 1, value: 103)], style: renkoStyle),
                renkoStyle), visibleRange: nil)
        XCTAssertTrue(renkoAudio.isCategorical)

        let ohlcAudio = LivelineAdvancedAudioGraph.make(
            content: .ohlcVolume([
                .init(time: 0, open: 10, high: 12, low: 9, close: 11, volume: 1_000_000)
            ], .init()), visibleRange: nil)
        XCTAssertTrue(ohlcAudio.series.contains { $0.name == LivelineStrings.labelVolume })
    }

    func testLatestReviewFindingsStayAlignedAcrossGeometryAndInspectionModes() throws {
        XCTAssertTrue(
            LivelineAdvancedMath.pointFigureColumns(
                points: [
                    .init(time: 0, value: 0),
                    .init(time: 1, value: Double.greatestFiniteMagnitude),
                ], boxSize: 0.000_001, reversalBoxes: 3
            ).isEmpty,
            "An unrepresentable box delta must not trap during chart construction."
        )

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let calendarContent = LivelineAdvancedChartContent.calendarHeatmap([
            .init(date: day, value: 2),
            .init(date: day.addingTimeInterval(3_600), value: 8),
        ], .init(calendar: calendar))
        XCTAssertEqual(calendarContent.accessibilityEntryCount, 1)
        XCTAssertEqual(
            calendarContent.accessibilityEntries(
                formatValue: { String($0) }, formatTime: { String($0) }
            ).map(\.value),
            ["8.0"]
        )

        let marimekko = LivelineAdvancedAudioGraph.make(
            content: .marimekko([
                .init(
                    id: "hidden", label: "Hidden", width: 0,
                    segments: [.init(id: "h", label: "H", value: 10)]),
                .init(
                    id: "visible", label: "Visible", width: 2,
                    segments: [.init(id: "v", label: "V", value: 3)]),
            ], .init()),
            visibleRange: nil
        )
        XCTAssertEqual(marimekko.categoryOrder, ["Visible"])
        XCTAssertTrue(marimekko.series.allSatisfy { series in
            series.points.allSatisfy { $0.category == "Visible" }
        })

        let compactMekko = LivelineVisualGeometry.marimekko(
            columns: [
                .init(
                    id: "a", label: "A", width: 1,
                    segments: [
                        .init(id: "a1", label: "A1", value: 1),
                        .init(id: "a2", label: "A2", value: 1),
                    ]),
                .init(
                    id: "b", label: "B", width: 1,
                    segments: [
                        .init(id: "b1", label: "B1", value: 1),
                        .init(id: "b2", label: "B2", value: 1),
                    ]),
            ],
            in: CGRect(x: 0, y: 0, width: 10, height: 10),
            columnSpacing: 16,
            segmentSpacing: 16
        )
        XCTAssertTrue(compactMekko.allSatisfy { $0.rect.width > 0 })
        XCTAssertTrue(compactMekko.flatMap(\.segments).allSatisfy { $0.rect.height > 0 })

        var rtlLayout = LivelineLayout(
            size: CGSize(width: 160, height: 120),
            padding: .init(top: 10, right: 10, bottom: 10, left: 10),
            minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 1)
        rtlLayout.isRTL = true
        let volumeLayout = LivelineAdvancedLayout.volumeProfile(
            levels: [.init(price: 100, volume: 5)],
            style: .init(showsValues: true), layout: rtlLayout, textScale: .standard)
        XCTAssertGreaterThan(volumeLayout.body.minX, volumeLayout.plot.minX)

        var denseBricks: [LivelineRenkoBrick] = []
        for index in 0..<100 {
            denseBricks.append(
                LivelineRenkoBrick(
                    time: Double(index), open: Double(index), close: Double(index + 1),
                    sourceHigh: Double(index + 1), sourceLow: Double(index)))
        }
        let denseRenkoStyle = LivelineRenkoStyle(brickSize: 1, brickSpacing: 12)
        let renko = LivelineAdvancedLayout.renko(
            bricks: denseBricks, style: denseRenkoStyle, layout: rtlLayout)
        XCTAssertLessThanOrEqual(renko.brickSpacing, renko.slot * 0.5)
        XCTAssertLessThanOrEqual(
            renko.rect(at: 99, layout: rtlLayout).maxX,
            renko.plot.maxX + 0.000_1)

        let ternaryPoint = LivelineTernaryPoint(
            id: "mix", label: "Mix", a: 1, b: 2, c: 3, magnitude: 42)
        let ternaryContent = LivelineAdvancedChartContent.ternary([ternaryPoint], .init())
        let ternaryEntry = try XCTUnwrap(
            ternaryContent.accessibilityEntries(
                formatValue: { String($0) }, formatTime: { String($0) }).first)
        XCTAssertTrue(ternaryEntry.value.contains("42"))
        let ternaryAudio = LivelineAdvancedAudioGraph.make(
            content: ternaryContent, visibleRange: nil)
        XCTAssertEqual(ternaryAudio.series.last?.name, LivelineStrings.labelRelativeMagnitude)
        XCTAssertEqual(ternaryAudio.series.last?.points.first?.value, 1)

        let depthContent = LivelineAdvancedChartContent.marketDepth([
            .init(price: 100, bidSize: 10),
            .init(price: 99, bidSize: 20),
        ], .init())
        let depthEntries = depthContent.accessibilityEntries(
            formatValue: { String($0) }, formatTime: { String($0) })
        XCTAssertEqual(depthEntries.count, 2)
        XCTAssertTrue(depthEntries.contains { $0.value.contains("30") })

        let repeatedPoints = (0..<12).map {
            LivelineXYPoint(id: "p\($0)", x: 1, y: 1, weight: 2)
        }
        let hexbinContent = LivelineAdvancedChartContent.hexbin(
            repeatedPoints, .init(binsAcross: 4))
        let hexbinEntries = hexbinContent.accessibilityEntries(
            formatValue: { String($0) }, formatTime: { String($0) })
        XCTAssertEqual(hexbinContent.accessibilityEntryCount, 1)
        XCTAssertEqual(hexbinEntries.count, 1)
        XCTAssertTrue(hexbinEntries[0].value.contains("12"))
        XCTAssertTrue(hexbinEntries[0].value.contains("24"))
    }

    func testTargetedAdvancedInteractionFormatsOnlyNearestTimedMarks() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 100, leftEdge: 0, rightEdge: 99)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)
        let points = (0..<100).map { LivelinePoint(time: Double($0), value: Double($0)) }
        let location = CGPoint(x: layout.x(for: 60), y: layout.y(for: 60))

        let horizon = LivelineAdvancedInteractionBuilder.targets(
            content: .horizon(points, .init()), layout: layout, palette: palette,
            configuration: .init(), targetLocation: location, textScale: .standard)
        XCTAssertEqual(horizon.count, 1)
        XCTAssertEqual(horizon[0].selection.hover.time, 60)

        let rank = LivelineRankSeries(
            id: "rank", label: "Rank",
            points: points.map { .init(time: $0.time, rank: $0.value) })
        // End labels reserve space, so a rank marker has its own X scale.
        let geometry = try XCTUnwrap(LivelineAdvancedLayout.bump(
            series: [rank], style: .init(), layout: layout, textScale: .standard))
        let bump = LivelineAdvancedInteractionBuilder.targets(
            content: .bump([rank], .init()),
            layout: layout, palette: palette, configuration: .init(),
            targetLocation: CGPoint(x: geometry.x(time: 60), y: geometry.y(rank: 60)), textScale: .standard)
        XCTAssertEqual(bump.count, 1)
        XCTAssertEqual(bump[0].selection.hover.time, 60)

        let candles = points.map {
            LivelineCandleVolume(
                time: $0.time, open: $0.value, high: $0.value + 1,
                low: $0.value - 1, close: $0.value, volume: 10)
        }
        let ohlc = LivelineAdvancedInteractionBuilder.targets(
            content: .ohlcVolume(candles, .init()), layout: layout, palette: palette,
            configuration: .init(), targetLocation: location, textScale: .standard)
        XCTAssertEqual(ohlc.count, 1)
        XCTAssertEqual(ohlc[0].selection.hover.time, 60)
    }

    func testNewestReviewFindingsAreBoundedMirroredAndAggregated() throws {
        let extremeTask = LivelineGanttTask(
            id: "extreme", label: "Extreme", start: 0, end: 1, lane: Int.max)
        XCTAssertEqual(extremeTask.lane, 10_000)
        let ganttContent = LivelineAdvancedChartContent.gantt([extremeTask], .init())
        let ganttPrepared = ganttContent.prepared(
            leftEdge: 0, rightEdge: 1, configuration: .init())
        XCTAssertEqual(ganttPrepared.rangeOverride?.upperBound, 10_000.5)

        let cumulativeRenko = LivelineAdvancedMath.renkoBricks(
            points: [
                .init(time: 0, value: 0),
                .init(time: 1, value: 6_000),
                .init(time: 2, value: 0),
            ],
            brickSize: 1
        )
        XCTAssertTrue(cumulativeRenko.isEmpty)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let recent = Date(timeIntervalSince1970: 1_900_000_000)
        let ancient = try XCTUnwrap(
            calendar.date(byAdding: .year, value: -100, to: recent))
        let calendarValues = [
            LivelineCalendarValue(date: ancient, value: 4),
            LivelineCalendarValue(date: recent, value: 8),
        ]
        let supported = LivelineAdvancedLayout.calendarValuesInSupportedSpan(
            calendarValues, calendar: calendar)
        XCTAssertEqual(supported.map(\.value), [8])
        XCTAssertEqual(LivelineCalendarValue(date: recent, value: -4).value, 0)

        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 10, leftEdge: 4, rightEdge: 6)
        let calendarGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.calendar(
                values: calendarValues, style: .init(calendar: calendar),
                layout: layout, textScale: .standard))
        XCTAssertLessThanOrEqual(
            calendarGeometry.totalDays, LivelineAdvancedLayout.maximumCalendarDays)

        let sparseRank = LivelineRankSeries(
            id: "sparse", label: "Sparse",
            points: [.init(time: 0, rank: 1), .init(time: 10, rank: 2)])
        let bump = try XCTUnwrap(
            LivelineAdvancedLayout.bump(
                series: [sparseRank], style: .init(), layout: layout, textScale: .standard))
        XCTAssertEqual(
            bump.visibleIndexRange(in: sparseRank.points, includingBoundaryPoints: true),
            0...1)
        XCTAssertNil(
            bump.visibleIndexRange(in: sparseRank.points, includingBoundaryPoints: false))

        let bricks = [
            LivelineRenkoBrick(time: 0, open: 0, close: 1, sourceHigh: 1, sourceLow: 0),
            LivelineRenkoBrick(time: 1, open: 1, close: 2, sourceHigh: 2, sourceLow: 1),
        ]
        let renkoStyle = LivelineRenkoStyle(brickSize: 1, brickSpacing: 2)
        let ltrRenko = LivelineAdvancedLayout.renko(
            bricks: bricks, style: renkoStyle, layout: layout)
        var rtlLayout = layout
        rtlLayout.isRTL = true
        let rtlRenko = LivelineAdvancedLayout.renko(
            bricks: bricks, style: renkoStyle, layout: rtlLayout)
        XCTAssertLessThan(
            ltrRenko.rect(at: 0, layout: layout).midX,
            ltrRenko.rect(at: 1, layout: layout).midX)
        XCTAssertGreaterThan(
            rtlRenko.rect(at: 0, layout: rtlLayout).midX,
            rtlRenko.rect(at: 1, layout: rtlLayout).midX)

        let duplicateNodes = [
            LivelineNetworkNode(id: "shared", label: "Owner"),
            LivelineNetworkNode(id: "shared", label: "Duplicate"),
            LivelineNetworkNode(id: "target", label: "Target"),
        ]
        let edge = LivelineNetworkEdge(source: "shared", target: "target", value: 2)
        let network = try XCTUnwrap(
            LivelineAdvancedLayout.network(
                nodes: duplicateNodes, edges: [edge], style: .init(),
                layout: layout, textScale: .standard))
        XCTAssertEqual(network.placements.map(\.connections), [1, 0, 1])

        let duplicateLevels = [
            LivelinePriceVolume(price: 100, volume: 6),
            LivelinePriceVolume(price: 100, volume: 6),
            LivelinePriceVolume(price: 101, volume: 10),
        ]
        let aggregated = LivelineAdvancedLayout.volumeProfileLevels(duplicateLevels)
        XCTAssertEqual(aggregated.map(\.price), [100, 101])
        XCTAssertEqual(aggregated.map(\.volume), [12, 10])
        let volumeContent = LivelineAdvancedChartContent.volumeProfile(
            duplicateLevels, .init())
        XCTAssertEqual(volumeContent.accessibilityEntryCount, 2)
        let volumeAudio = LivelineAdvancedAudioGraph.make(
            content: volumeContent, visibleRange: nil)
        XCTAssertEqual(volumeAudio.categoryOrder.count, 2)

        let tinyLayout = LivelineLayout(
            size: CGSize(width: 24, height: 24),
            padding: .init(top: 8, right: 8, bottom: 8, left: 8),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let chord = LivelineAdvancedLayout.chord(
            links: [.init(source: "A", target: "B", value: 1)],
            style: .init(), layout: tinyLayout, textScale: .init(factor: 3))
        XCTAssertGreaterThanOrEqual(chord.innerRadius, 0)
        XCTAssertGreaterThanOrEqual(chord.outerRadius, chord.innerRadius)
    }

    func testPostCIReviewFindingsShareRenderableGeometryAndDerivedData() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 10)
        let columns = [
            LivelinePointFigureColumn(index: 0, isRising: true, low: 1, high: 2, boxSize: 1),
            LivelinePointFigureColumn(index: 1, isRising: false, low: 0, high: 1, boxSize: 1),
        ]
        let ltrFigure = LivelineAdvancedLayout.pointAndFigure(
            columns: columns, style: .init(boxSize: 1), layout: layout, textScale: .standard)
        var rtlLayout = layout
        rtlLayout.isRTL = true
        let rtlFigure = LivelineAdvancedLayout.pointAndFigure(
            columns: columns, style: .init(boxSize: 1), layout: rtlLayout, textScale: .standard)
        XCTAssertLessThan(ltrFigure.x(column: columns[0]), ltrFigure.x(column: columns[1]))
        XCTAssertGreaterThan(rtlFigure.x(column: columns[0]), rtlFigure.x(column: columns[1]))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let calendarAudio = LivelineAdvancedAudioGraph.make(
            content: .calendarHeatmap([
                .init(date: day, value: 2),
                .init(date: day.addingTimeInterval(3_600), value: 8),
            ], .init(calendar: calendar)),
            visibleRange: nil)
        XCTAssertEqual(calendarAudio.series[0].points.map(\.value), [8])

        let repeatedPoints = (0..<4).map {
            LivelineXYPoint(id: "p\($0)", x: 1, y: 1, weight: 2)
        }
        let hexbinAudio = LivelineAdvancedAudioGraph.make(
            content: .hexbin(repeatedPoints, .init(binsAcross: 4)), visibleRange: nil)
        XCTAssertEqual(hexbinAudio.categoryOrder.count, 1)
        XCTAssertEqual(hexbinAudio.series[0].points.map(\.value), [4])
        XCTAssertEqual(hexbinAudio.series[1].points.map(\.value), [8])

        let visibleSegment = LivelineCategoryValue(id: "segment", label: "Segment", value: 4)
        let marimekko = LivelineAdvancedChartContent.marimekko([
            .init(id: "hidden", label: "Hidden", width: 0, segments: [visibleSegment]),
            .init(id: "visible", label: "Visible", width: 2, segments: [visibleSegment]),
        ], .init())
        XCTAssertEqual(marimekko.accessibilityEntryCount, 1)
        XCTAssertEqual(
            marimekko.accessibilityEntries(
                formatValue: { String($0) }, formatTime: { String($0) }).count,
            1)

        let contourSamples = [
            LivelineContourSample(id: "a", x: 0, y: 0, value: 2),
            LivelineContourSample(id: "b", x: 0, y: 0, value: 6),
            LivelineContourSample(id: "c", x: 1, y: 0, value: 1),
            LivelineContourSample(id: "d", x: 0, y: 1, value: 2),
            LivelineContourSample(id: "e", x: 1, y: 1, value: 3),
        ]
        let contourContent = LivelineAdvancedChartContent.contour(contourSamples, .init())
        XCTAssertEqual(contourContent.accessibilityEntryCount, 4)
        XCTAssertEqual(
            contourContent.accessibilityEntries(
                formatValue: { String($0) }, formatTime: { String($0) }).count,
            4)
        XCTAssertEqual(
            LivelineAdvancedAudioGraph.make(content: contourContent, visibleRange: nil)
                .categoryOrder.count,
            4)
        let denseGrid = (0..<10).flatMap { y in
            (0..<10).map { x in
                LivelineContourSample(
                    id: "\(x)-\(y)", x: Double(x), y: Double(y), value: Double(x + y))
            }
        }
        let compactContourLayout = LivelineLayout(
            size: CGSize(width: 30, height: 30),
            padding: .init(top: 5, right: 5, bottom: 5, left: 5),
            minValue: 0, maxValue: 20, leftEdge: 0, rightEdge: 9)
        XCTAssertEqual(
            LivelineAdvancedLayout.contour(
                samples: denseGrid, layout: compactContourLayout, textScale: .standard)?.subdivisions,
            1)

        let extremeTernary = LivelineTernaryPoint(
            id: "extreme", label: "Extreme",
            a: Double.greatestFiniteMagnitude, b: Double.greatestFiniteMagnitude, c: 0)
        XCTAssertTrue(extremeTernary.total.isFinite)
        XCTAssertEqual(extremeTernary.proportions.a, 0.5)
        XCTAssertEqual(extremeTernary.proportions.b, 0.5)
        let ternaryPoint = LivelineAdvancedLayout.ternary(
            style: .init(), layout: layout, textScale: .standard).point(extremeTernary)
        XCTAssertTrue(ternaryPoint.x.isFinite && ternaryPoint.y.isFinite)

        let nodes = [
            LivelineNetworkNode(id: "a", label: "Alpha"),
            LivelineNetworkNode(id: "b", label: "Beta"),
        ]
        let networkTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .network(nodes, [.init(source: "a", target: "b", value: 3)], .init()),
            layout: layout,
            palette: LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2),
            configuration: .init(), targetLocation: nil, textScale: .standard)
        XCTAssertEqual(networkTargets.count, 3)
        XCTAssertEqual(networkTargets[0].selection.heading, "Alpha to Beta")

        let singleBid = try XCTUnwrap(LivelineAdvancedLayout.marketDepth(
            levels: [.init(price: 80, bidSize: 5)], layout: layout, textScale: .standard))
        let depthPaths = try XCTUnwrap(singleBid.paths(for: .bid))
        XCTAssertTrue(depthPaths.area.contains(CGPoint(
            x: singleBid.plot.minX + 1, y: singleBid.plot.maxY - 1)))

        let residualBricks = LivelineAdvancedMath.renkoBricks(
            points: [.init(time: 0, value: 100), .init(time: 1, value: 103.5)],
            brickSize: 1)
        XCTAssertEqual(residualBricks.map(\.sourceHigh), [101, 102, 103.5])
        XCTAssertEqual(residualBricks.map(\.sourceLow), [100, 101, 102])
    }

    func testThirdReviewBatchUsesSharedDomainsBoundariesAndInspectionGeometry() throws {
        let renkoStyle = LivelineRenkoStyle(brickSize: 1)
        let renkoSeries = LivelineRenkoSeries(
            points: [
                .init(time: 0, value: 0),
                .init(time: 1, value: 10),
                .init(time: 100, value: 11),
            ],
            style: renkoStyle)
        let renkoPrepared = LivelineAdvancedChartContent.renko(renkoSeries, renkoStyle)
            .prepared(leftEdge: 99, rightEdge: 101, configuration: .init())
        XCTAssertLessThan(try XCTUnwrap(renkoPrepared.rangeOverride).lowerBound, 0)

        let hexbinPoints = [
            LivelineXYPoint(id: "a", x: 0, y: 0, weight: 1),
            LivelineXYPoint(id: "b", x: 0.2, y: 0.25, weight: 2),
            LivelineXYPoint(id: "c", x: 0.8, y: 0.75, weight: 3),
            LivelineXYPoint(id: "d", x: 1, y: 1, weight: 4),
        ]
        func hexbinLayout(width: CGFloat, height: CGFloat) -> LivelineHexbinLayout? {
            LivelineAdvancedLayout.hexbin(
                points: hexbinPoints, style: .init(binsAcross: 8),
                layout: LivelineLayout(
                    size: CGSize(width: width, height: height),
                    padding: .init(top: 5, right: 5, bottom: 5, left: 5),
                    minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1),
                textScale: .standard)
        }
        let wideHexbins = try XCTUnwrap(hexbinLayout(width: 480, height: 160))
        let tallHexbins = try XCTUnwrap(hexbinLayout(width: 160, height: 480))
        XCTAssertEqual(
            wideHexbins.cells.map { ($0.column, $0.row, $0.count) }.description,
            tallHexbins.cells.map { ($0.column, $0.row, $0.count) }.description)
        XCTAssertEqual(wideHexbins.cells.map(\.weight), tallHexbins.cells.map(\.weight))
        for hex in [wideHexbins, tallHexbins] {
            let cell = try XCTUnwrap(hex.cells.first)
            let bounds = hex.path(for: cell).boundingRect
            XCTAssertEqual(bounds.width / hex.plot.width, 2 / 12.0, accuracy: 0.0001)
            XCTAssertEqual(bounds.height / hex.plot.height, sqrt(3) / 12.0, accuracy: 0.0001)
        }

        let tinyLayout = LivelineLayout(
            size: CGSize(width: 24, height: 24),
            padding: .init(top: 8, right: 8, bottom: 8, left: 8),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let polar = LivelineAdvancedLayout.polarArea(
            values: [.init(id: "a", label: "A", value: 1)],
            style: .init(), layout: tinyLayout, textScale: .init(factor: 3))
        XCTAssertGreaterThanOrEqual(polar.innerRadius, 0)
        XCTAssertGreaterThanOrEqual(polar.outerRadius, polar.innerRadius)

        let parallelRecords = [
            LivelineParallelRecord(id: "record", label: "Record", values: [1, 2, 3])
        ]
        let baseLayout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 20, leftEdge: 0, rightEdge: 10)
        let ltrParallel = try XCTUnwrap(
            LivelineAdvancedLayout.parallelCoordinates(
                records: parallelRecords, layout: baseLayout, textScale: .standard))
        var rtlLayout = baseLayout
        rtlLayout.isRTL = true
        let rtlParallel = try XCTUnwrap(
            LivelineAdvancedLayout.parallelCoordinates(
                records: parallelRecords, layout: rtlLayout, textScale: .standard))
        XCTAssertLessThan(ltrParallel.x(axis: 0), ltrParallel.x(axis: 2))
        XCTAssertGreaterThan(rtlParallel.x(axis: 0), rtlParallel.x(axis: 2))

        let lowResolutionKey = LivelineAdvancedChartContent.hexbin(
            hexbinPoints, .init(binsAcross: 4)).accessibilityCacheDescriptor
        let highResolutionKey = LivelineAdvancedChartContent.hexbin(
            hexbinPoints, .init(binsAcross: 40)).accessibilityCacheDescriptor
        XCTAssertNotEqual(lowResolutionKey.variants, highResolutionKey.variants)

        let depth = LivelineAdvancedMath.marketDepthCurve([
            .init(price: 100, bidSize: 3, askSize: 2),
            .init(price: 100, bidSize: 4, askSize: 5),
            .init(price: 101, askSize: 1),
        ])
        XCTAssertEqual(depth.bids.count, 1)
        XCTAssertEqual(depth.bids[0].value, 7)
        XCTAssertEqual(depth.asks.map(\.value), [7, 8])

        let contourSamples = [
            LivelineContourSample(id: "00", x: 0, y: 0, value: 0),
            LivelineContourSample(id: "10", x: 1, y: 0, value: 10),
            LivelineContourSample(id: "01", x: 0, y: 1, value: 10),
            LivelineContourSample(id: "11", x: 1, y: 1, value: 20),
        ]
        let contourGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.contour(
                samples: contourSamples, layout: baseLayout, textScale: .standard))
        let contourTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .contour(contourSamples, .init()), layout: baseLayout,
            palette: LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2),
            configuration: .init(), targetLocation: CGPoint(
                x: contourGeometry.plot.midX, y: contourGeometry.plot.midY),
            textScale: .standard)
        XCTAssertEqual(contourTargets.count, 1)
        XCTAssertEqual(contourTargets[0].selection.hover.value, 10, accuracy: 0.000_1)

        let chordLinks = [
            LivelineChordLink(source: "A", target: "B", value: 2),
            LivelineChordLink(source: "B", target: "C", value: 3),
        ]
        let chordContent = LivelineAdvancedChartContent.chord(chordLinks, .init())
        XCTAssertEqual(chordContent.accessibilityEntryCount, 5)
        let chordEntries = chordContent.accessibilityEntries(
            formatValue: { String($0) }, formatTime: { String($0) })
        XCTAssertEqual(chordEntries.filter { $0.id.hasPrefix("chord-node-") }.count, 3)

        let sparseHorizon = [
            LivelinePoint(time: 0, value: 2),
            LivelinePoint(time: 10, value: 8),
        ]
        XCTAssertEqual(
            sparseHorizon.livelineVisibleIncludingBoundaryPoints(in: 4...6),
            sparseHorizon)

        var mutatedRank = LivelineRankPoint(time: 1, rank: 2)
        mutatedRank.time = .nan
        mutatedRank.rank = .infinity
        let normalizedBump = LivelineAdvancedChartContent.bump([
            .init(id: "rank", label: "Rank", points: [mutatedRank])
        ], .init()).normalized()
        guard case .bump(let normalizedSeries, _) = normalizedBump else {
            return XCTFail("Expected bump content")
        }
        XCTAssertEqual(normalizedSeries[0].points, [.init(time: 0, rank: 0)])
    }

    func testFourthReviewBatchCoversRenderedPathsAndExtremeFiniteInputs() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 10)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)

        let parallelRecords = [
            LivelineParallelRecord(id: "record", label: "Record", values: [1, 9, 2])
        ]
        let parallelGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.parallelCoordinates(
                records: parallelRecords, layout: layout, textScale: .standard))
        let parallelTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .parallelCoordinates(parallelRecords, .init()), layout: layout,
            palette: palette, configuration: .init(), targetLocation: nil,
            textScale: .standard)
        guard case .path(let parallelPath) = try XCTUnwrap(parallelTargets.first).region else {
            return XCTFail("Expected the rendered parallel polyline to be the hit region")
        }
        let parallelSegmentPoint = CGPoint(
            x: (parallelGeometry.x(axis: 0) + parallelGeometry.x(axis: 1)) / 2,
            y: (parallelGeometry.y(1, axis: 0) + parallelGeometry.y(9, axis: 1)) / 2)
        XCTAssertTrue(parallelPath.contains(parallelSegmentPoint))

        let depthLevels = [
            LivelineOrderBookLevel(price: 99, bidSize: 1),
            LivelineOrderBookLevel(price: 100, bidSize: 2),
        ]
        let depthGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.marketDepth(
                levels: depthLevels, layout: layout, textScale: .standard))
        let depthTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .marketDepth(depthLevels, .init()), layout: layout, palette: palette,
            configuration: .init(), targetLocation: nil, textScale: .standard)
        guard case .path(let depthPath) = try XCTUnwrap(depthTargets.last).region else {
            return XCTFail("Expected the rendered market-depth step to be the hit region")
        }
        let firstDepthPoint = depthGeometry.point(depthGeometry.curve.bids[0])
        let secondDepthPoint = depthGeometry.point(depthGeometry.curve.bids[1])
        let midX = (firstDepthPoint.x + secondDepthPoint.x) / 2
        XCTAssertTrue(depthPath.contains(CGPoint(x: midX, y: secondDepthPoint.y)))
        XCTAssertFalse(depthPath.contains(CGPoint(x: midX, y: firstDepthPoint.y)))

        let extremeHexbins = try XCTUnwrap(
            LivelineAdvancedLayout.hexbin(
                points: [
                    .init(id: "minimum", x: -Double.greatestFiniteMagnitude,
                          y: -Double.greatestFiniteMagnitude),
                    .init(id: "maximum", x: Double.greatestFiniteMagnitude,
                          y: Double.greatestFiniteMagnitude),
                ],
                style: .init(binsAcross: 12), layout: layout, textScale: .standard))
        XCTAssertEqual(extremeHexbins.cells.count, 2)
        XCTAssertTrue(extremeHexbins.cells.allSatisfy {
            $0.center.x.isFinite && $0.center.y.isFinite
        })

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var shifted = utc
        shifted.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 12 * 3_600))
        let calendarValues = [
            LivelineCalendarValue(date: Date(timeIntervalSince1970: 1_700_000_000), value: 1)
        ]
        let utcKey = LivelineAdvancedChartContent.calendarHeatmap(
            calendarValues, .init(calendar: utc)).accessibilityCacheDescriptor
        let shiftedKey = LivelineAdvancedChartContent.calendarHeatmap(
            calendarValues, .init(calendar: shifted)).accessibilityCacheDescriptor
        XCTAssertNotEqual(utcKey.identifiers, shiftedKey.identifiers)

        let extremeMekko = LivelineVisualGeometry.marimekko(
            columns: [
                .init(
                    id: "a", label: "A", width: .greatestFiniteMagnitude,
                    segments: [.init(id: "one", label: "One", value: .greatestFiniteMagnitude)]),
                .init(
                    id: "b", label: "B", width: .greatestFiniteMagnitude,
                    segments: [.init(id: "two", label: "Two", value: .greatestFiniteMagnitude)]),
            ],
            in: CGRect(x: 0, y: 0, width: 200, height: 100),
            columnSpacing: 0, segmentSpacing: 0)
        XCTAssertEqual(extremeMekko[0].rect.width, extremeMekko[1].rect.width, accuracy: 0.000_1)

        let extremeDensity = try XCTUnwrap(
            LivelineAdvancedMath.densityProfile(
                values: [-Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude],
                bandwidth: nil))
        XCTAssertTrue(extremeDensity.samples.allSatisfy {
            $0.value.isFinite && $0.density.isFinite
        })
        XCTAssertTrue(extremeDensity.lowerQuartile.isFinite)
        XCTAssertTrue(extremeDensity.median.isFinite)
        XCTAssertTrue(extremeDensity.upperQuartile.isFinite)

        let mekkoAudio = LivelineAdvancedAudioGraph.make(
            content: .marimekko([
                .init(
                    id: "column", label: "Column", width: 1,
                    segments: [
                        .init(id: "first", label: "Shared", value: 2),
                        .init(id: "second", label: "Shared", value: 3),
                    ])
            ], .init()),
            visibleRange: nil)
        XCTAssertEqual(mekkoAudio.series.map(\.name), [
            LivelineStrings.labelColumnWidth, "Shared", "Shared",
        ])
        XCTAssertEqual(mekkoAudio.series.dropFirst().compactMap { $0.points.first?.value }, [2, 3])

        let networkAudio = LivelineAdvancedAudioGraph.make(
            content: .network(
                [
                    .init(id: "a", label: "Alpha"),
                    .init(id: "b", label: "Beta"),
                ],
                [.init(source: "a", target: "b", value: 7)],
                .init()),
            visibleRange: nil)
        let flow = try XCTUnwrap(
            networkAudio.series.first { $0.name == LivelineStrings.labelFlow })
        XCTAssertEqual(flow.points.map(\.value), [7])
        XCTAssertEqual(flow.points.first?.category, "Alpha to Beta")
    }

    func testLatestReviewBatchMirrorsAdvancedGeometryAndKeepsCompactLayoutsReadable() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 10, leftEdge: 0, rightEdge: 10)
        var rtlLayout = layout
        rtlLayout.isRTL = true

        let hexbinPoints = [
            LivelineXYPoint(id: "left", x: 0, y: 0),
            LivelineXYPoint(id: "right", x: 10, y: 10),
        ]
        let ltrHexbin = try XCTUnwrap(
            LivelineAdvancedLayout.hexbin(
                points: hexbinPoints, style: .init(binsAcross: 8), layout: layout,
                textScale: .standard))
        let rtlHexbin = try XCTUnwrap(
            LivelineAdvancedLayout.hexbin(
                points: hexbinPoints, style: .init(binsAcross: 8), layout: rtlLayout,
                textScale: .standard))
        XCTAssertEqual(ltrHexbin.cells.count, rtlHexbin.cells.count)
        for (ltr, rtl) in zip(ltrHexbin.cells, rtlHexbin.cells) {
            XCTAssertEqual(ltr.column, rtl.column)
            XCTAssertEqual(
                ltr.center.x + rtl.center.x,
                ltrHexbin.plot.minX + ltrHexbin.plot.maxX,
                accuracy: 0.000_1)
        }

        let mekkoColumns = [
            LivelineMarimekkoColumn(
                id: "first", label: "First", width: 1,
                segments: [.init(id: "one", label: "One", value: 1)]),
            LivelineMarimekkoColumn(
                id: "second", label: "Second", width: 2,
                segments: [.init(id: "two", label: "Two", value: 2)]),
        ]
        let ltrMekko = LivelineAdvancedLayout.marimekko(
            columns: mekkoColumns, style: .init(), layout: layout, textScale: .standard)
        let rtlMekko = LivelineAdvancedLayout.marimekko(
            columns: mekkoColumns, style: .init(), layout: rtlLayout, textScale: .standard)
        for (ltr, rtl) in zip(ltrMekko.geometry, rtlMekko.geometry) {
            XCTAssertEqual(ltr.rect.width, rtl.rect.width, accuracy: 0.000_1)
            XCTAssertEqual(
                ltr.rect.midX + rtl.rect.midX,
                ltrMekko.body.minX + ltrMekko.body.maxX,
                accuracy: 0.000_1)
        }

        let contourSamples = (0..<2).flatMap { y in
            (0..<2).map { x in
                LivelineContourSample(
                    id: "\(x)-\(y)", x: Double(x), y: Double(y),
                    value: Double(x + y))
            }
        }
        let ltrContour = try XCTUnwrap(
            LivelineAdvancedLayout.contour(
                samples: contourSamples, layout: layout, textScale: .standard))
        let rtlContour = try XCTUnwrap(
            LivelineAdvancedLayout.contour(
                samples: contourSamples, layout: rtlLayout, textScale: .standard))
        XCTAssertEqual(
            ltrContour.point(x: 0, y: 0).x + rtlContour.point(x: 0, y: 0).x,
            ltrContour.plot.minX + ltrContour.plot.maxX,
            accuracy: 0.000_1)
        let rtlContourGeometry = LivelineVisualGeometry.contour(
            samples: contourSamples, levelCount: 4, plot: rtlContour.plot,
            subdivisions: rtlContour.subdivisions, isRTL: true)
        XCTAssertTrue(rtlContourGeometry.fillCells.allSatisfy { $0.rect.width > 0 })
        let contourState = LivelineRenderState()
        _ = contourState.contourGeometry(
            samples: contourSamples, levelCount: 4, plot: rtlContour.plot,
            subdivisions: rtlContour.subdivisions, isRTL: false)
        _ = contourState.contourGeometry(
            samples: contourSamples, levelCount: 4, plot: rtlContour.plot,
            subdivisions: rtlContour.subdivisions, isRTL: true)
        XCTAssertEqual(contourState.contourGeometryBuildCount, 2)

        let waffleValues = [
            LivelineCategoryValue(id: "large", label: "Large", value: 3),
            LivelineCategoryValue(id: "small", label: "Small", value: 1),
        ]
        let waffleStyle = LivelineWaffleStyle(
            columns: 2, rows: 2, spacing: 0, showsLegend: false)
        let ltrWaffle = LivelineAdvancedLayout.waffle(
            values: waffleValues, style: waffleStyle, layout: layout, textScale: .standard)
        let rtlWaffle = LivelineAdvancedLayout.waffle(
            values: waffleValues, style: waffleStyle, layout: rtlLayout, textScale: .standard)
        XCTAssertEqual(
            ltrWaffle.rect(cellIndex: 0).midX + rtlWaffle.rect(cellIndex: 0).midX,
            ltrWaffle.body.minX + ltrWaffle.body.maxX,
            accuracy: 0.000_1)

        let depthLevels = [
            LivelineOrderBookLevel(price: 99, bidSize: 3),
            LivelineOrderBookLevel(price: 101, askSize: 4),
        ]
        let ltrDepth = try XCTUnwrap(
            LivelineAdvancedLayout.marketDepth(
                levels: depthLevels, layout: layout, textScale: .standard))
        let rtlDepth = try XCTUnwrap(
            LivelineAdvancedLayout.marketDepth(
                levels: depthLevels, layout: rtlLayout, textScale: .standard))
        XCTAssertEqual(
            ltrDepth.x(price: 99) + rtlDepth.x(price: 99),
            ltrDepth.plot.minX + ltrDepth.plot.maxX,
            accuracy: 0.000_1)
        XCTAssertEqual(rtlDepth.bidBoundaryX, rtlDepth.plot.maxX)
        XCTAssertEqual(rtlDepth.askBoundaryX, rtlDepth.plot.minX)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let firstDay = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let calendarValues = (0..<15).map { offset in
            LivelineCalendarValue(
                date: calendar.date(byAdding: .day, value: offset, to: firstDay)!,
                value: Double(offset + 1))
        }
        let calendarStyle = LivelineCalendarHeatmapStyle(calendar: calendar)
        let ltrCalendar = try XCTUnwrap(
            LivelineAdvancedLayout.calendar(
                values: calendarValues, style: calendarStyle, layout: layout,
                textScale: .standard))
        let rtlCalendar = try XCTUnwrap(
            LivelineAdvancedLayout.calendar(
                values: calendarValues, style: calendarStyle, layout: rtlLayout,
                textScale: .standard))
        XCTAssertEqual(
            ltrCalendar.rect(dayOffset: 0).midX + rtlCalendar.rect(dayOffset: 0).midX,
            rtlCalendar.body.minX + ltrCalendar.body.maxX,
            accuracy: 0.000_1)
        XCTAssertGreaterThan(ltrCalendar.body.minX, rtlCalendar.body.minX)

        let tinyLayout = LivelineLayout(
            size: CGSize(width: 24, height: 24),
            padding: .init(top: 8, right: 8, bottom: 8, left: 8),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let compactNetwork = try XCTUnwrap(
            LivelineAdvancedLayout.network(
                nodes: [.init(id: "node", label: "Node")], edges: [], style: .init(),
                layout: tinyLayout, textScale: .init(factor: 3)))
        XCTAssertGreaterThanOrEqual(compactNetwork.plot.width, 1)
        XCTAssertGreaterThanOrEqual(compactNetwork.plot.height, 1)
        XCTAssertTrue(compactNetwork.placements.allSatisfy {
            $0.center.x.isFinite && $0.center.y.isFinite
        })
    }

    func testLatestReviewBatchKeepsDerivedDataAccessibleInteractiveAndInRange() throws {
        let maximum = Double.greatestFiniteMagnitude
        let transformed = LivelineAdvancedMath.heikinAshiCandles([
            LivelineCandle(time: 0, open: maximum, high: maximum, low: maximum, close: maximum),
            LivelineCandle(time: 1, open: maximum, high: maximum, low: maximum, close: maximum),
        ])
        XCTAssertEqual(transformed.count, 2)
        XCTAssertTrue(transformed.allSatisfy {
            $0.open.isFinite && $0.high.isFinite && $0.low.isFinite && $0.close.isFinite
        })
        XCTAssertGreaterThan(transformed[0].open, 0)
        XCTAssertEqual(transformed[0].open, transformed[0].close)

        let singleCellStyle = LivelineWaffleStyle(
            columns: 1, rows: 1, spacing: 0, showsLegend: false)
        let sparseWaffle = LivelineAdvancedChartContent.waffle([
            .init(id: "allocated", label: "Allocated", value: 999),
            .init(id: "unallocated", label: "Unallocated", value: 1),
        ], singleCellStyle)
        XCTAssertEqual(sparseWaffle.accessibilityEntryCount, 1)
        XCTAssertEqual(
            sparseWaffle.accessibilityEntries(
                formatValue: { String($0) }, formatTime: { String($0) }).map(\.label),
            ["Allocated"])
        XCTAssertEqual(
            LivelineAdvancedAudioGraph.make(content: sparseWaffle, visibleRange: nil).categoryOrder,
            ["Allocated"])

        let tasks = [
            LivelineGanttTask(id: "plan", label: "Plan", start: 0, end: 2, lane: 0),
            LivelineGanttTask(
                id: "build", label: "Build", start: 2, end: 6, lane: 1,
                dependencyIDs: ["plan"]),
        ]
        let ganttEntries = LivelineAdvancedChartContent.gantt(tasks, .init())
            .accessibilityEntries(formatValue: { String($0) }, formatTime: { String($0) })
        XCTAssertTrue(try XCTUnwrap(ganttEntries.first { $0.id == "build" }).value.contains("Plan"))
        let hiddenDependencyEntries = LivelineAdvancedChartContent.gantt(
            tasks, .init(showsDependencies: false)
        ).accessibilityEntries(formatValue: { String($0) }, formatTime: { String($0) })
        XCTAssertFalse(
            try XCTUnwrap(hiddenDependencyEntries.first { $0.id == "build" }).value.contains("Plan"))

        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 10, leftEdge: 4, rightEdge: 6)
        XCTAssertEqual(
            LivelineAdvancedLayout.ganttTaskIndicesIntersectingViewport(
                [
                    .init(id: "before", label: "Before", start: 0, end: 3, lane: 0),
                    .init(id: "visible", label: "Visible", start: 5, end: 7, lane: 1),
                    .init(id: "after", label: "After", start: 8, end: 9, lane: 2),
                ],
                layout: layout),
            [1])

        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)
        let interactiveValues = [
            LivelineCategoryValue(id: "large", label: "Large", value: 3),
            LivelineCategoryValue(id: "small", label: "Small", value: 1),
        ]
        let interactiveStyle = LivelineWaffleStyle(
            columns: 2, rows: 2, spacing: 0, showsLegend: false)
        let interactiveGeometry = LivelineAdvancedLayout.waffle(
            values: interactiveValues, style: interactiveStyle, layout: layout,
            textScale: .standard)
        let waffleTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .waffle(interactiveValues, interactiveStyle), layout: layout,
            palette: palette, configuration: .init(), targetLocation: nil,
            textScale: .standard)
        guard case .path(let largeRegion) = try XCTUnwrap(waffleTargets.first).region else {
            return XCTFail("Expected every allocated waffle cell to form the hit region")
        }
        for index in 0..<interactiveGeometry.allocations[0] {
            let rect = interactiveGeometry.rect(cellIndex: index)
            XCTAssertTrue(largeRegion.contains(CGPoint(x: rect.midX, y: rect.midY)))
        }

        let flatCandle = LivelineCandleVolume(
            time: 5, open: 100, high: 100, low: 100, close: 100, volume: 10)
        let flatGeometry = try XCTUnwrap(
            LivelineAdvancedLayout.ohlcVolume(
                values: [flatCandle], style: .init(), layout: layout))
        XCTAssertEqual(flatGeometry.priceY(100), flatGeometry.priceRect.midY, accuracy: 0.000_1)

        let pointFigureStyle = LivelinePointAndFigureStyle(boxSize: 1)
        let pointFigure = LivelinePointFigureSeries(
            points: [
                .init(time: 0, value: 100),
                .init(time: 1, value: 102),
                .init(time: 2, value: 104),
            ],
            style: pointFigureStyle)
        var configuration = LivelineChartConfiguration()
        configuration.referenceLine = LivelineReferenceLine(value: 200)
        let prepared = LivelineAdvancedChartContent.pointAndFigure(
            pointFigure, pointFigureStyle
        ).prepared(leftEdge: 0, rightEdge: 2, configuration: configuration)
        XCTAssertTrue(prepared.rangePoints.contains { $0.value == 200 })
        XCTAssertTrue(try XCTUnwrap(prepared.rangeOverride).contains(200))
    }

    func testAccessibilityAndPreparationRejectInvisibleOrMisleadingData() throws {
        let nodes = [
            LivelineNetworkNode(id: "a", label: "Alpha"),
            LivelineNetworkNode(id: "b", label: "Beta"),
        ]
        let content = LivelineAdvancedChartContent.network(
            nodes,
            [.init(source: "a", target: "b", value: 0), .init(source: "a", target: "b", value: 4)],
            .init()).normalized()
        guard case .network(_, let edges, _) = content else { return XCTFail("Expected network") }
        XCTAssertEqual(edges.count, 1)
        XCTAssertEqual(content.accessibilityEntryCount, 3)
        let accessibilityEntries = content.accessibilityEntries(
            formatValue: { String($0) }, formatTime: { String($0) })
        XCTAssertTrue(
            accessibilityEntries.contains {
                $0.label == "Alpha to Beta" && $0.value.contains("4")
            })

        let point = LivelineTernaryPoint(id: "t", label: "T", a: 1, b: 2, c: 3)
        let oldKey = LivelineAdvancedChartContent.ternary(
            [point], .init(axisLabels: ["A", "B", "C"])).accessibilityCacheDescriptor
        let newKey = LivelineAdvancedChartContent.ternary(
            [point], .init(axisLabels: ["X", "Y", "Z"])).accessibilityCacheDescriptor
        XCTAssertNotEqual(oldKey.identifiers, newKey.identifiers)

        let sparse = LivelineAdvancedChartContent.contour([
            .init(id: "0", x: 0, y: 0, value: 0),
            .init(id: "1", x: 1, y: 0, value: 1),
            .init(id: "2", x: 0, y: 1, value: 1),
        ], .init())
        XCTAssertTrue(sparse.isEmpty)
        XCTAssertFalse(
            sparse.prepared(leftEdge: 0, rightEdge: 1, configuration: .init()).hasData)

        let hugeRenkoStyle = LivelineRenkoStyle(brickSize: 0.000_001)
        let hugeRenko = LivelineRenkoSeries(
            points: [.init(time: 0, value: 0), .init(time: 1, value: 100)],
            style: hugeRenkoStyle)
        XCTAssertTrue(hugeRenko.bricks.isEmpty)
        XCTAssertTrue(LivelineAdvancedChartContent.renko(hugeRenko, hugeRenkoStyle).isEmpty)

        let wickPoints = [LivelinePoint(time: 0, value: 100), LivelinePoint(time: 1, value: 101.9)]
        let hiddenStyle = LivelineRenkoStyle(brickSize: 1, showsWicks: false)
        let shownStyle = LivelineRenkoStyle(brickSize: 1, showsWicks: true)
        let series = LivelineRenkoSeries(points: wickPoints, style: hiddenStyle)
        let hidden = LivelineAdvancedChartContent.renko(series, hiddenStyle)
            .prepared(leftEdge: 0, rightEdge: 2, configuration: .init())
        let shown = LivelineAdvancedChartContent.renko(series, shownStyle)
            .prepared(leftEdge: 0, rightEdge: 2, configuration: .init())
        XCTAssertEqual(hidden.rangePoints.map(\.value).max(), 101)
        XCTAssertEqual(shown.rangePoints.map(\.value).max(), 101.9)
    }

    func testDistributionProfilesShareOneDomainAndOneRenderStateCacheEntry() {
        let series = [
            LivelineDistributionSeries(id: "small", label: "Small", values: [0, 1]),
            LivelineDistributionSeries(id: "large", label: "Large", values: [100, 110]),
        ]
        let state = LivelineRenderState()
        let first = state.distributionProfiles(series: series, bandwidth: nil)
        let second = state.distributionProfiles(series: series, bandwidth: nil)
        XCTAssertEqual(first.map(\.profile), second.map(\.profile))
        XCTAssertEqual(state.distributionProfileBuildCount, 1)

        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 110, leftEdge: 0, rightEdge: 1)
        let geometry = LivelineAdvancedLayout.violin(
            series: series, style: .init(), layout: layout, textScale: .standard, profiles: first)
        XCTAssertLessThanOrEqual(geometry.valueDomain.lowerBound, 0)
        XCTAssertGreaterThanOrEqual(geometry.valueDomain.upperBound, 110)
    }

    func testNewestReviewFindingsPreserveCacheGeometryAndExtremeFiniteData() {
        let tasks = [
            LivelineGanttTask(id: "plan", label: "Plan", start: 0, end: 1, lane: 0),
            LivelineGanttTask(
                id: "ship", label: "Ship", start: 1, end: 2, lane: 1,
                dependencyIDs: ["plan"]),
        ]
        let visibleDependencies = LivelineAdvancedChartContent.gantt(
            tasks, .init(showsDependencies: true)).accessibilityCacheDescriptor
        let hiddenDependencies = LivelineAdvancedChartContent.gantt(
            tasks, .init(showsDependencies: false)).accessibilityCacheDescriptor
        XCTAssertNotEqual(visibleDependencies.variants, hiddenDependencies.variants)

        let waffleValues = [
            LivelineCategoryValue(
                id: "large", label: "Large", value: Double.greatestFiniteMagnitude),
            LivelineCategoryValue(id: "small", label: "Small", value: 1),
        ]
        let smallGrid = LivelineAdvancedChartContent.waffle(
            waffleValues, .init(columns: 1, rows: 1)).accessibilityCacheDescriptor
        let largeGrid = LivelineAdvancedChartContent.waffle(
            waffleValues, .init(columns: 10, rows: 10)).accessibilityCacheDescriptor
        XCTAssertNotEqual(smallGrid.variants, largeGrid.variants)
        XCTAssertEqual(
            LivelineRenderer.waffleAllocations(values: waffleValues, cellCount: 100),
            [100, 0])

        let body = CGRect(x: 10, y: 20, width: 200, height: 80)
        XCTAssertEqual(
            LivelineRenderer.horizontalRevealClip(in: body, reveal: 0.25, isRTL: false),
            CGRect(x: 10, y: 20, width: 50, height: 80))
        XCTAssertEqual(
            LivelineRenderer.horizontalRevealClip(in: body, reveal: 0.25, isRTL: true),
            CGRect(x: 160, y: 20, width: 50, height: 80))

        let emptyAdvanced: [LivelineAdvancedChartContent] = [
            .horizon([.init(time: 0, value: 1)], .init()),
            .parallelCoordinates(
                [.init(id: "record", label: "Record", values: [1])], .init()),
            .contour([
                .init(id: "00", x: 0, y: 0, value: 1),
                .init(id: "10", x: 1, y: 0, value: 2),
                .init(id: "01", x: 0, y: 1, value: 3),
            ], .init()),
        ]
        for advanced in emptyAdvanced {
            let content = LivelineChartContent.advanced(advanced)
            let model = LivelineChartAccessibilityModel.make(
                content: content,
                semantics: content.semantics(),
                configuration: .init(),
                hiddenSeries: [])
            XCTAssertEqual(model.entryCount, 0)
            XCTAssertTrue(model.entries.isEmpty)
        }

        let maximum = Double.greatestFiniteMagnitude
        let collapsed = LivelineAdvancedLayout.contourSamplesByCoordinate([
            .init(id: "first", x: 0, y: 0, value: maximum),
            .init(id: "second", x: 0, y: 0, value: maximum),
        ])
        XCTAssertEqual(collapsed.first?.value, maximum)

        let extremeContour = [
            LivelineContourSample(id: "00", x: 0, y: 0, value: -maximum),
            LivelineContourSample(id: "10", x: 1, y: 0, value: maximum),
            LivelineContourSample(id: "01", x: 0, y: 1, value: maximum),
            LivelineContourSample(id: "11", x: 1, y: 1, value: -maximum),
        ]
        let contourGeometry = LivelineVisualGeometry.contour(
            samples: extremeContour,
            levelCount: 7,
            plot: CGRect(x: 0, y: 0, width: 240, height: 160),
            subdivisions: 4)
        XCTAssertFalse(contourGeometry.fillCells.isEmpty)
        XCTAssertTrue(contourGeometry.fillCells.allSatisfy { (0..<7).contains($0.level) })

        let depth = LivelineAdvancedChartContent.marketDepth([
            .init(price: maximum / 2, bidSize: 1),
            .init(price: maximum, askSize: 1),
        ], .init())
        let midpoint = depth.prepared(
            leftEdge: 0, rightEdge: 1, configuration: .init()).primaryValue
        XCTAssertTrue(midpoint.isFinite)
        XCTAssertEqual(midpoint / maximum, 0.75, accuracy: 0.000_001)
    }

    func testPostMediaReviewFindingsKeepRenderingAndInspectionInSync() throws {
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 90, maxValue: 110, leftEdge: 0, rightEdge: 10)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)

        let ridgeline = LivelineAdvancedLayout.ridgeline(
            series: [.init(id: "ridge", label: "Ridge", values: [0, 5, 10])],
            style: .init(), layout: layout, textScale: .standard)
        XCTAssertEqual(
            ridgeline.x(value: 0, isRTL: false) + ridgeline.x(value: 0, isRTL: true),
            ridgeline.body.minX + ridgeline.body.maxX,
            accuracy: 0.000_1)

        let maximum = Double.greatestFiniteMagnitude
        XCTAssertEqual(LivelineScalar.mean([maximum, maximum]), maximum)
        let polarEntries = LivelineAdvancedChartContent.polarArea(
            [
                .init(id: "a", label: "A", value: maximum),
                .init(id: "b", label: "B", value: maximum),
            ], .init()
        ).accessibilityEntries(formatValue: { _ in "max" }, formatTime: { String($0) })
        XCTAssertEqual(polarEntries.count, 2)
        XCTAssertEqual(LivelineAdvancedMath.proportions([maximum, maximum]), [0.5, 0.5])
        XCTAssertTrue(polarEntries.allSatisfy {
            $0.value.contains("max") && !$0.value.lowercased().contains("nan")
                && !$0.value.lowercased().contains("inf")
        })

        var contourSamples: [LivelineContourSample] = []
        for y in 0..<4 {
            for x in 0..<4 {
                let spike = x == 2 && y == 1 ? 12 : 0
                contourSamples.append(
                    LivelineContourSample(
                        id: "\(x)-\(y)", x: Double(x), y: Double(y),
                        value: Double(x * x + y * 3 + spike)))
            }
        }
        let contourLayout = try XCTUnwrap(
            LivelineAdvancedLayout.contour(
                samples: contourSamples, layout: layout, textScale: .standard))
        let contourSampler = try XCTUnwrap(LivelineContourSampler(samples: contourSamples))
        let inspected = try XCTUnwrap(
            contourLayout.interpolatedSample(
                at: contourLayout.point(x: 1.35, y: 1.6), samples: contourSamples))
        XCTAssertEqual(
            inspected.value,
            try XCTUnwrap(contourSampler.value(x: 1.35, y: 1.6)),
            accuracy: 0.000_001)

        let tasks = [
            LivelineGanttTask(
                id: "task", label: "Task", start: 0, end: 4, lane: 0, progress: 0.75)
        ]
        let progressAudio = LivelineAdvancedAudioGraph.make(
            content: .gantt(tasks, .init(showsProgress: true)), visibleRange: nil)
        let noProgressAudio = LivelineAdvancedAudioGraph.make(
            content: .gantt(tasks, .init(showsProgress: false)), visibleRange: nil)
        XCTAssertTrue(progressAudio.series.contains { $0.name == LivelineStrings.labelProgress })
        XCTAssertFalse(noProgressAudio.series.contains { $0.name == LivelineStrings.labelProgress })

        let wickStyle = LivelineRenkoStyle(brickSize: 1, showsWicks: true)
        let wickSeries = LivelineRenkoSeries(
            points: [.init(time: 0, value: 100), .init(time: 1, value: 101.9)],
            style: wickStyle)
        let wickContent = LivelineAdvancedChartContent.renko(wickSeries, wickStyle)
        let wickTargets = LivelineAdvancedInteractionBuilder.targets(
            content: wickContent, layout: layout, palette: palette,
            configuration: .init(), targetLocation: nil, textScale: .standard)
        XCTAssertEqual(wickTargets.first?.selection.rows.map(\.label), [
            LivelineStrings.labelOpen, LivelineStrings.labelClose,
            LivelineStrings.labelHigh, LivelineStrings.labelLow,
        ])
        let wickAudio = LivelineAdvancedAudioGraph.make(content: wickContent, visibleRange: nil)
        XCTAssertEqual(wickAudio.series.map(\.name), [
            LivelineStrings.labelClose, LivelineStrings.labelHigh, LivelineStrings.labelLow,
        ])
        XCTAssertTrue(
            wickContent.accessibilityEntries(
                formatValue: { String($0) }, formatTime: { String($0) }
            ).first?.value.contains(LivelineStrings.labelHigh) == true)
        let hiddenWickKey = LivelineAdvancedChartContent.renko(
            wickSeries, .init(brickSize: 1, showsWicks: false)).accessibilityCacheDescriptor
        XCTAssertNotEqual(wickContent.accessibilityCacheDescriptor.variants, hiddenWickKey.variants)

        let bumpSeries = LivelineRankSeries(
            id: "rank", label: "Rank",
            points: [.init(time: 0, rank: 1), .init(time: 10, rank: 2)])
        let bumpTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .bump([bumpSeries], .init(showsPoints: false)),
            layout: layout, palette: palette, configuration: .init(),
            targetLocation: nil, textScale: .standard)
        XCTAssertTrue(bumpTargets.allSatisfy {
            if case .path = $0.region { return true }
            return false
        })

        let figureStyle = LivelinePointAndFigureStyle(boxSize: 1)
        let figureSeries = LivelinePointFigureSeries(
            points: [.init(time: 0, value: 100), .init(time: 1, value: 104)],
            style: figureStyle)
        let figureLayout = LivelineAdvancedLayout.pointAndFigure(
            columns: figureSeries.columns, style: figureStyle,
            layout: layout, textScale: .standard)
        let figureTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .pointAndFigure(figureSeries, figureStyle),
            layout: layout, palette: palette, configuration: .init(),
            targetLocation: nil, textScale: .standard)
        guard case .rect(let figureRegion) = try XCTUnwrap(figureTargets.first).region else {
            return XCTFail("Expected a rectangular point-and-figure target")
        }
        let column = try XCTUnwrap(figureSeries.columns.first)
        XCTAssertEqual(
            figureRegion.minY,
            min(figureLayout.y(column.high), figureLayout.y(column.low)) - figureLayout.box / 2,
            accuracy: 0.000_1)
        XCTAssertEqual(
            figureRegion.maxY,
            max(figureLayout.y(column.high), figureLayout.y(column.low)) + figureLayout.box / 2,
            accuracy: 0.000_1)
    }

    func testFinalReviewBatchKeepsExtremeAndCompactGeometryMeaningful() throws {
        let maximum = Double.greatestFiniteMagnitude
        let extremeTask = LivelineGanttTask(
            id: "extreme", label: "Extreme", start: -maximum, end: maximum, lane: 0)
        XCTAssertEqual(extremeTask.start, -LivelineScalar.maximumTimeMagnitude)
        XCTAssertEqual(extremeTask.end, LivelineScalar.maximumTimeMagnitude)
        XCTAssertTrue((extremeTask.end - extremeTask.start).isFinite)

        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0, maxValue: 10, leftEdge: 4, rightEdge: 6)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)
        let tasks = [
            LivelineGanttTask(id: "before", label: "Before", start: 0, end: 3, lane: 0),
            LivelineGanttTask(id: "visible", label: "Visible", start: 5, end: 7, lane: 1),
            LivelineGanttTask(id: "after", label: "After", start: 8, end: 9, lane: 2),
        ]
        let ganttTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .gantt(tasks, .init()), layout: layout, palette: palette,
            configuration: .init(), targetLocation: nil, textScale: .standard)
        XCTAssertEqual(ganttTargets.map(\.selection.heading), ["Visible"])

        let distributions = [
            LivelineDistributionSeries(id: "first", label: "First", values: [0, 1, 2]),
            LivelineDistributionSeries(id: "second", label: "Second", values: [2, 3, 4]),
        ]
        let ltrViolin = LivelineAdvancedLayout.violin(
            series: distributions, style: .init(), layout: layout, textScale: .standard)
        var rtlLayout = layout
        rtlLayout.isRTL = true
        let rtlViolin = LivelineAdvancedLayout.violin(
            series: distributions, style: .init(), layout: rtlLayout, textScale: .standard)
        XCTAssertLessThan(ltrViolin.centerX(at: 0), ltrViolin.centerX(at: 1))
        XCTAssertGreaterThan(rtlViolin.centerX(at: 0), rtlViolin.centerX(at: 1))
        XCTAssertEqual(
            ltrViolin.centerX(at: 0) + rtlViolin.centerX(at: 0),
            ltrViolin.plot.minX + ltrViolin.plot.maxX,
            accuracy: 0.000_1)

        let compactLayout = LivelineLayout(
            size: CGSize(width: 24, height: 24),
            padding: .init(top: 8, right: 8, bottom: 8, left: 8),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let ternary = LivelineAdvancedLayout.ternary(
            style: .init(), layout: compactLayout, textScale: .init(factor: 3))
        XCTAssertTrue([ternary.a, ternary.b, ternary.c].allSatisfy {
            $0.x.isFinite && $0.y.isFinite
        })

        let extremeLinks = [
            LivelineChordLink(source: "A", target: "B", value: maximum),
            LivelineChordLink(source: "A", target: "C", value: maximum),
        ]
        let nodeTotals = Dictionary(
            uniqueKeysWithValues: LivelineAdvancedLayout.chordNodeTotals(extremeLinks))
        let totalA = try XCTUnwrap(nodeTotals["A"])
        XCTAssertEqual(try XCTUnwrap(nodeTotals["B"]) / totalA, 0.5)
        XCTAssertEqual(try XCTUnwrap(nodeTotals["C"]) / totalA, 0.5)
        let chord = LivelineAdvancedLayout.chord(
            links: extremeLinks, style: .init(), layout: layout, textScale: .standard)
        let arcs = Dictionary(uniqueKeysWithValues: chord.arcs.map { ($0.label, $0.sweep) })
        let arcA = try XCTUnwrap(arcs["A"])
        XCTAssertEqual(try XCTUnwrap(arcs["B"]) / arcA, 0.5)
        XCTAssertEqual(try XCTUnwrap(arcs["C"]) / arcA, 0.5)

        let levels = LivelineAdvancedLayout.volumeProfileLevels([
            .init(price: 100, volume: maximum),
            .init(price: 100, volume: maximum),
            .init(price: 101, volume: maximum),
        ])
        XCTAssertEqual(levels.count, 2)
        XCTAssertEqual(levels[1].volume / levels[0].volume, 0.5)

        let renkoStyle = LivelineRenkoStyle(brickSize: 0)
        XCTAssertEqual(renkoStyle.resolvedBrickSize, 1)
        XCTAssertEqual(
            LivelineAdvancedMath.renkoBricks(
                points: [.init(time: 0, value: 100), .init(time: 1, value: 101.1)],
                brickSize: 0
            ).count,
            1)
        let figureStyle = LivelinePointAndFigureStyle(boxSize: -1)
        XCTAssertEqual(figureStyle.resolvedBoxSize, 1)
        XCTAssertEqual(
            LivelineAdvancedMath.pointFigureColumns(
                points: [.init(time: 0, value: 100), .init(time: 1, value: 101.1)],
                boxSize: -1, reversalBoxes: 3
            ).count,
            1)

        let records = [
            LivelineParallelRecord(id: "low", label: "Low", values: [0, 1_000]),
            LivelineParallelRecord(id: "high", label: "High", values: [1, 2_000]),
        ]
        let audio = LivelineAdvancedAudioGraph.make(
            content: .parallelCoordinates(records, .init()), visibleRange: nil)
        XCTAssertEqual(audio.valueRange, 0...1)
        XCTAssertEqual(audio.series[0].points.map(\.value), [0, 1])
        XCTAssertEqual(audio.series[1].points.map(\.value), [0, 1])
        XCTAssertEqual(LivelineScalar.unitPosition(0, in: -maximum...maximum), 0.5)
    }

    func testLateReviewBatchPreservesMarkGeometryWeightsAndReadingDirection() throws {
        let maximum = Double.greatestFiniteMagnitude
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: -4, maxValue: 4, leftEdge: 0, rightEdge: 1)
        let palette = LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2)

        let mappedMaximum = LivelineRenderer.mapped(
            maximum, from: -maximum...maximum, to: CGFloat(0)...CGFloat(100))
        XCTAssertTrue(mappedMaximum.isFinite)
        XCTAssertEqual(mappedMaximum, 100, accuracy: 0.000_1)

        let hexbin = try XCTUnwrap(
            LivelineAdvancedLayout.hexbin(
                points: [
                    .init(id: "dense-1", x: 0, y: 0, weight: maximum),
                    .init(id: "dense-2", x: 0, y: 0, weight: maximum),
                    .init(id: "sparse", x: 10, y: 10, weight: maximum),
                ],
                style: .init(binsAcross: 8),
                layout: layout,
                textScale: .standard))
        XCTAssertEqual(hexbin.cells.count, 2)
        let hexbinWeights = hexbin.cells.map(\.weight).sorted()
        XCTAssertEqual(hexbinWeights[1] / hexbinWeights[0], 2, accuracy: 0.000_1)

        let depth = LivelineAdvancedMath.marketDepthCurve([
            .init(price: 100, bidSize: maximum),
            .init(price: 99, bidSize: maximum),
            .init(price: 101, askSize: maximum),
            .init(price: 102, askSize: maximum),
        ])
        XCTAssertEqual(depth.bids[0].value / depth.bids[1].value, 2, accuracy: 0.000_1)
        XCTAssertEqual(depth.asks[1].value / depth.asks[0].value, 2, accuracy: 0.000_1)

        let chordTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .chord([.init(source: "A", target: "B", value: 50)], .init()),
            layout: layout,
            palette: palette,
            configuration: .init(formatValue: { String(Int($0)) }),
            targetLocation: nil,
            textScale: .standard)
        let nodeA = try XCTUnwrap(chordTargets.first { $0.selection.heading == "A" })
        XCTAssertEqual(nodeA.selection.rows.first?.value, "50")

        let legendPlot = CGRect(x: 20, y: 0, width: 280, height: 200)
        let ltrLegend = LivelineRenderer.waffleLegendHorizontalPlacement(
            in: legendPlot, offset: 24, isRTL: false)
        let rtlLegend = LivelineRenderer.waffleLegendHorizontalPlacement(
            in: legendPlot, offset: 24, isRTL: true)
        XCTAssertEqual(
            ltrLegend.markerX + 3.5 + rtlLegend.markerX + 3.5,
            legendPlot.minX + legendPlot.maxX,
            accuracy: 0.000_1)
        XCTAssertEqual(
            ltrLegend.textX + rtlLegend.textX,
            legendPlot.minX + legendPlot.maxX,
            accuracy: 0.000_1)
        XCTAssertEqual(ltrLegend.textAnchor.x, UnitPoint.leading.x)
        XCTAssertEqual(rtlLegend.textAnchor.x, UnitPoint.trailing.x)

        let horizonPoints = [
            LivelinePoint(time: 0, value: 0.5),
            LivelinePoint(time: 1, value: 4),
        ]
        let horizonTargets = LivelineAdvancedInteractionBuilder.targets(
            content: .horizon(horizonPoints, .init(bandCount: 2)),
            layout: layout,
            palette: palette,
            configuration: .init(),
            targetLocation: CGPoint(x: layout.x(for: 0), y: 0),
            textScale: .standard)
        let horizonTarget = try XCTUnwrap(horizonTargets.first)
        let horizonPlot = LivelineRenderer.advancedPlotRect(layout)
        XCTAssertEqual(
            horizonTarget.selection.anchor.y,
            horizonPlot.maxY - horizonPlot.height * 0.25,
            accuracy: 0.000_1)
    }

    func testNewestReviewBatchPreservesBumpScaleAccessibilityAndRenderCaches() throws {
        let maximum = Double.greatestFiniteMagnitude
        let bumpLayout = LivelineBumpLayout(
            body: CGRect(x: 20, y: 30, width: 280, height: 160),
            rankDomain: -maximum...maximum,
            lowerRankIsBetter: true,
            timeDomain: 0...1,
            isRTL: false)
        XCTAssertEqual(bumpLayout.y(rank: -maximum), bumpLayout.body.minY, accuracy: 0.000_1)
        XCTAssertEqual(bumpLayout.y(rank: maximum), bumpLayout.body.maxY, accuracy: 0.000_1)
        XCTAssertTrue(bumpLayout.y(rank: 0).isFinite)

        let parallel = LivelineAdvancedChartContent.parallelCoordinates(
            [
                .init(id: "empty", label: "Empty", values: []),
                .init(id: "visible", label: "Visible", values: [1, 2]),
            ],
            .init(axisLabels: ["Speed", "Cost"]))
        XCTAssertEqual(parallel.accessibilityEntryCount, 1)
        XCTAssertEqual(
            parallel.accessibilityEntries(
                formatValue: { String($0) },
                formatTime: { String($0) }
            ).map(\.id),
            ["visible"])

        let selfDrawnCartesian = LivelineChartCapabilities(
            usesValueAxis: true,
            usesCartesianGrid: false,
            usesTimeAxis: true,
            hoverBehavior: .discrete)
        XCTAssertTrue(
            LivelineRenderer.supportsPrimaryReferenceLine(
                kind: .candle, capabilities: selfDrawnCartesian))
        XCTAssertFalse(
            LivelineRenderer.supportsPrimaryReferenceLine(
                kind: .bump, capabilities: selfDrawnCartesian))

        let distributions = [
            LivelineDistributionSeries(id: "distribution", label: "Distribution", values: [1, 2, 3])
        ]
        let state = LivelineRenderState()
        let nanProfiles = state.distributionProfiles(series: distributions, bandwidth: .nan)
        let automaticProfiles = state.distributionProfiles(series: distributions, bandwidth: nil)
        XCTAssertEqual(nanProfiles.map(\.profile), automaticProfiles.map(\.profile))
        XCTAssertEqual(state.distributionProfileBuildCount, 1)

        let sharedTimes = [0.0, 1.0, 2.0]
        let bumpSeries = (0..<10).map { seriesIndex in
            LivelineRankSeries(
                id: "series-\(seriesIndex)",
                label: "Series \(seriesIndex)",
                points: sharedTimes.map {
                    LivelineRankPoint(time: $0, rank: Double(seriesIndex + 1))
                })
        }
        XCTAssertEqual(
            LivelineAdvancedChartContent.bump(bumpSeries, .init()).semantics().sampleCount,
            sharedTimes.count)
    }

    func testFinalReviewBatchPreservesDerivedExtremaAudioRangesAndCachedInspection() throws {
        let trailingWick = try XCTUnwrap(
            LivelineAdvancedMath.renkoBricks(
                points: [
                    .init(time: 0, value: 100),
                    .init(time: 1, value: 101),
                    .init(time: 2, value: 101.8),
                ],
                brickSize: 1
            ).last)
        XCTAssertEqual(trailingWick.sourceHigh, 101.8)
        XCTAssertEqual(trailingWick.sourceLow, 100)

        let clampedRank = LivelineRankPoint(
            time: Double.greatestFiniteMagnitude,
            rank: 1)
        XCTAssertEqual(clampedRank.time, LivelineScalar.maximumTimeMagnitude)

        let audio = LivelineAdvancedAudioGraph.make(
            content: .ohlcVolume(
                [
                    .init(time: 0, open: 100, high: 110, low: 90, close: 105, volume: 1_000_000),
                    .init(time: 1, open: 110, high: 120, low: 100, close: 115, volume: 2_000_000),
                ],
                .init()),
            visibleRange: nil)
        XCTAssertEqual(audio.valueRange, 0...1)
        XCTAssertTrue(audio.series.flatMap(\.points).allSatisfy { (0...1).contains($0.value) })
        XCTAssertEqual(
            try XCTUnwrap(audio.series.first { $0.name == LivelineStrings.labelVolume })
                .points.map(\.value),
            [0.5, 1])

        let distributions = [
            LivelineDistributionSeries(
                id: "distribution",
                label: "Distribution",
                values: Array(0..<1_000).map(Double.init))
        ]
        let state = LivelineRenderState()
        _ = state.distributionProfiles(series: distributions, bandwidth: nil)
        let content = LivelineChartContent.advanced(
            .violin(distributions, .init()))
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 240),
            padding: .init(top: 20, right: 20, bottom: 20, left: 20),
            minValue: 0,
            maxValue: 1_000,
            leftEdge: 0,
            rightEdge: 1)
        let configuration = LivelineChartConfiguration()
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: layout.leftEdge,
            rightEdge: layout.rightEdge,
            config: configuration,
            state: state)
        _ = LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: prepared,
            layout: layout,
            palette: LivelinePalette.resolve(accent: .blue, mode: .light, lineWidth: 2),
            configuration: configuration,
            hiddenSeries: [],
            behavior: .none,
            targetLocation: LivelineRenderer.plotCenter(layout),
            state: state)
        XCTAssertEqual(state.distributionProfileBuildCount, 1)
    }

    private static func fixture(named name: String) -> LivelineAdvancedChartContent {
        fixtures.first { $0.name == name }!.content
    }

    private static let fixtures: [(name: String, content: LivelineAdvancedChartContent)] = {
        let points = [
            LivelinePoint(time: 0, value: 100),
            LivelinePoint(time: 1, value: 103),
            LivelinePoint(time: 2, value: 99),
            LivelinePoint(time: 3, value: 104),
        ]
        let candles = [
            LivelineCandle(time: 0, open: 100, high: 104, low: 98, close: 102),
            LivelineCandle(time: 1, open: 102, high: 105, low: 99, close: 101),
        ]
        let categories = [
            LivelineCategoryValue(id: "a", label: "A", value: 60),
            LivelineCategoryValue(id: "b", label: "B", value: 40),
        ]
        return [
            ("Violin", .violin([.init(id: "d", label: "Desktop", values: [1, 2, 3])], .init())),
            ("Ridgeline", .ridgeline([.init(id: "d", label: "Desktop", values: [1, 2, 3])], .init())),
            (
                "Calendar heatmap",
                .calendarHeatmap(
                    [.init(date: Date(timeIntervalSince1970: 1), value: 2, label: "Day")], .init())
            ),
            (
                "Gantt",
                .gantt([.init(id: "g", label: "Build", start: 0, end: 2, lane: 0, progress: 0.5)], .init())
            ),
            ("Chord", .chord([.init(source: "A", target: "B", value: 2)], .init())),
            (
                "Parallel coordinates",
                .parallelCoordinates(
                    [.init(id: "p", label: "Plan", values: [1, 2, 3])],
                    .init(axisLabels: ["Speed", "Cost", "Safety"]))
            ),
            ("Hexbin", .hexbin([.init(id: "h", x: 1, y: 2, weight: 3, label: "Request")], .init())),
            (
                "Bump",
                .bump(
                    [
                        .init(
                            id: "r", label: "Rank", points: [.init(time: 0, rank: 2), .init(time: 1, rank: 1)])
                    ], .init())
            ),
            ("Horizon", .horizon(points, .init())),
            (
                "Marimekko",
                .marimekko([.init(id: "m", label: "Region", width: 2, segments: categories)], .init())
            ),
            ("Polar area", .polarArea(categories, .init())),
            (
                "Network",
                .network(
                    [.init(id: "a", label: "A"), .init(id: "b", label: "B")],
                    [.init(source: "a", target: "b")], .init())
            ),
            (
                "Contour",
                .contour(
                    [
                        .init(id: "0", x: 0, y: 0, value: 0), .init(id: "1", x: 1, y: 0, value: 1),
                        .init(id: "2", x: 0, y: 1, value: 1), .init(id: "3", x: 1, y: 1, value: 2),
                    ], .init())
            ),
            (
                "Ternary",
                .ternary(
                    [.init(id: "t", label: "T", a: 2, b: 3, c: 5)],
                    .init(axisLabels: ["Compute", "Storage", "Network"]))
            ),
            ("Waffle", .waffle(categories, .init())),
            ("Volume profile", .volumeProfile([.init(price: 100, volume: 5)], .init())),
            (
                "Renko",
                .renko(
                    LivelineRenkoSeries(points: points, style: .init(brickSize: 1)),
                    .init(brickSize: 1))
            ),
            ("Heikin-Ashi", .heikinAshi(LivelineHeikinAshiSeries(source: candles), .init())),
            (
                "Market depth",
                .marketDepth([.init(price: 99, bidSize: 2), .init(price: 101, askSize: 3)], .init())
            ),
            (
                "OHLC and volume",
                .ohlcVolume(
                    candles.enumerated().map { index, candle in
                        .init(
                            time: candle.time, open: candle.open, high: candle.high, low: candle.low,
                            close: candle.close, volume: Double(index + 1) * 10)
                    }, .init())
            ),
            (
                "Point and figure",
                .pointAndFigure(
                    LivelinePointFigureSeries(
                        points: points, style: .init(boxSize: 1, reversalBoxes: 2)),
                    .init(boxSize: 1, reversalBoxes: 2))
            ),
        ]
    }()
}
