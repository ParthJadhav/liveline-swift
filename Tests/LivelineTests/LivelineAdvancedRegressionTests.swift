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

    func testCandleMomentumUsesRecentClosesButKeepsTheFullViewport() {
        for count in [0, 1, 4, 5, 19, 20, 21, 600] {
            // The first close suppresses the trend at 20 samples and falls out at 21.
            let candles = (0..<count).map { index -> LivelineCandle in
                let value = index == 0 && count >= 19 ? 1_000 : Double(index)
                return .init(time: Double(index * 3 + 7), open: value, high: value + 4,
                             low: value, close: value + 1)
            }
            let series = LivelineHeikinAshiSeries(source: candles)
            let volumes = candles.map {
                LivelineCandleVolume(time: $0.time, open: $0.open, high: $0.high,
                                     low: $0.low, close: $0.close, volume: 10)
            }
            let cases: [(LivelineAdvancedChartContent, [LivelineCandle], Bool)] = [
                (.heikinAshi(series, .init()), series.candles, true),
                (.ohlcVolume(volumes, .init()), candles, false),
            ]
            for (content, history, cartesian) in cases {
                let semantics = content.semantics()
                let points = history.map { LivelinePoint(time: $0.time, value: $0.close) }
                XCTAssertEqual(semantics.momentum, LivelineMath.detectMomentum(points: points, lookback: 20))
                XCTAssertEqual(semantics.currentValue, points.last?.value ?? 0)
                XCTAssertEqual(semantics.earliestTime, points.first?.time)
                XCTAssertEqual(semantics.latestTime, points.last?.time)
                XCTAssertEqual(semantics.sampleCount, count)
                XCTAssertEqual(semantics.capabilities, LivelineChartCapabilities(
                    usesValueAxis: cartesian, usesCartesianGrid: cartesian,
                    usesTimeAxis: true, hoverBehavior: .none))
            }
        }
    }

    func testCandleSemanticsUseNormalizedHistoryBeforeTakingMomentum() {
        var candles = (1...24).reversed().map { time in
            LivelineCandle(time: Double(time), open: 10, high: 20, low: 0, close: 10)
        }
        candles.append(.init(time: 24, open: 10, high: 10, low: 0, close: 0))
        candles.append(.init(time: 25, open: 10, high: 10, low: 0, close: .nan))
        let heikin = LivelineAdvancedChartContent.heikinAshi(.init(source: candles), .init())
        var volumes = candles.dropLast().map {
            LivelineCandleVolume(time: $0.time, open: $0.open, high: $0.high,
                                 low: $0.low, close: $0.close, volume: 10)
        }
        // The last duplicate wins. OHLC replaces its invalid close with its open.
        volumes[volumes.count - 1].open = 2
        volumes[volumes.count - 1].close = .nan
        let ohlc = LivelineAdvancedChartContent.ohlcVolume(volumes, .init()).normalized()
        for content in [heikin, ohlc] {
            let semantics = content.semantics()
            XCTAssertEqual(semantics.earliestTime, 1)
            XCTAssertEqual(semantics.latestTime, 24)
            XCTAssertEqual(semantics.sampleCount, 24)
            XCTAssertEqual(semantics.momentum, .down)
        }
        XCTAssertEqual(heikin.semantics().currentValue, 5)
        XCTAssertEqual(ohlc.semantics().currentValue, 2)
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

    /// A full year is 53 columns. At phone widths the default 3 pt gap used to
    /// take more of each column than the day cell (about 2 pt cells at 320 pt).
    func testCalendarYearKeepsReadableCellsAtPhoneWidthsAndEveryDayInspectable() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let year = (0..<365).map {
            LivelineCalendarValue(
                date: calendar.date(byAdding: .day, value: $0, to: start)!, value: Double($0 % 9))
        }
        let palette = LivelinePalette.resolve(accent: .green, mode: .dark, lineWidth: 2)
        func geometry(
            width: CGFloat, height: CGFloat = 180, values: [LivelineCalendarValue]? = nil,
            spacing: CGFloat = 3
        ) throws -> (LivelineCalendarLayout, [LivelineInteractionTarget]) {
            let layout = LivelineLayout(
                size: CGSize(width: width, height: height),
                padding: .init(top: 12, right: 12, bottom: 12, left: 12),
                minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
            let style = LivelineCalendarHeatmapStyle(calendar: calendar, cellSpacing: spacing)
            let content = LivelineAdvancedChartContent.calendarHeatmap(values ?? year, style)
            return (
                try XCTUnwrap(
                    LivelineAdvancedLayout.calendar(
                        values: values ?? year, style: style, layout: layout, textScale: .standard)),
                LivelineAdvancedInteractionBuilder.targets(
                    content: content, layout: layout, palette: palette, configuration: .init(),
                    targetLocation: nil, textScale: .standard)
            )
        }

        // iPhone SE / mini inside a card, standard iPhone, Pro Max.
        for width: CGFloat in [320, 343, 375, 430] {
            let (grid, targets) = try geometry(width: width)
            XCTAssertEqual(grid.totalDays, 365)
            XCTAssertEqual(grid.weekCount, 53)
            XCTAssertGreaterThanOrEqual(grid.cell, 3.5, "width \(width)")
            XCTAssertGreaterThan(grid.spacing, 0, "days stay visibly separate at \(width)")
            XCTAssertLessThanOrEqual(grid.spacing * 3, grid.cell + 0.000_1, "width \(width)")
            XCTAssertEqual(targets.map(\.selection.hover.time), year.map { $0.date.timeIntervalSince1970 })
            var previous: CGRect?
            for (day, target) in targets.enumerated() {
                let rect = grid.rect(dayOffset: day)
                guard case .rect(let region) = target.region else { return XCTFail("day \(day)") }
                XCTAssertEqual(region, rect)
                XCTAssertTrue(grid.body.insetBy(dx: -0.001, dy: -0.001).contains(rect), "day \(day)")
                if let previous {
                    XCTAssertTrue(
                        previous.maxY < rect.minY || previous.maxX < rect.minX,
                        "day \(day) overlaps or reorders at \(width)")
                }
                previous = rect
            }
        }

        // Roomy layouts and short spans keep the requested gap.
        XCTAssertEqual(try geometry(width: 760, height: 240).0.spacing, 3)
        XCTAssertEqual(try geometry(width: 343, values: Array(year.prefix(98))).0.spacing, 3)
        // An explicit zero gap stays zero and gives the cell the whole pitch.
        let flush = try geometry(width: 320, spacing: 0).0
        XCTAssertEqual(flush.spacing, 0)
        XCTAssertEqual(flush.cell * 53, flush.body.width, accuracy: 0.000_1)
    }

    #if os(macOS)
    /// Some zones move their clocks at midnight, so one day a year starts at 01:00.
    @MainActor
    func testCalendarKeepsEveryDayWhenOneHasNoMidnight() throws {
        for zone in ["Africa/Cairo", "Asia/Beirut", "America/Santiago", "America/Havana"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            let newYear = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12)))
            let noons = (0..<730).compactMap { calendar.date(byAdding: .day, value: $0, to: newYear) }
            let short = try XCTUnwrap(
                noons.firstIndex { calendar.component(.hour, from: calendar.startOfDay(for: $0)) != 0 }, zone)

            // The day without a midnight comes first, in the middle, then last in a full year.
            for days in [short..<(short + 21), (short - 10)..<(short + 11), short..<(short + 366)] {
                let values = noons[days].enumerated().map { LivelineCalendarValue(date: $1, value: $0 == 3 ? 9 : 8) }
                try assertEveryDayIsDrawn(values, calendar: calendar, zone: zone)
            }
            let yearEnding = noons.map { calendar.date(byAdding: .day, value: -365, to: $0)! }[short..<(short + 366)]
            try assertEveryDayIsDrawn(
                yearEnding.map { LivelineCalendarValue(date: $0, value: 8) }, calendar: calendar, zone: zone)
        }
    }

    /// Khartoum moved its clocks from 12:00 to 13:00 on 15 January 2000, and the
    /// Japanese calendar started a new era on 1 May 2019.
    @MainActor
    func testCalendarKeepsEveryDayAcrossASkippedNoonAndANewEra() throws {
        let cases: [(Calendar.Identifier, String, DateComponents)] = [
            (.gregorian, "Africa/Khartoum", DateComponents(year: 2000, month: 1, day: 15, hour: 9)),
            (.gregorian, "Africa/Khartoum", DateComponents(year: 2000, month: 1, day: 5, hour: 9)),
            (.japanese, "Asia/Tokyo", DateComponents(year: 2019, month: 4, day: 25, hour: 9)),
            (.chinese, "Asia/Shanghai", DateComponents(year: 2025, month: 7, day: 1, hour: 9)),
            (.hebrew, "Asia/Jerusalem", DateComponents(year: 2026, month: 2, day: 20, hour: 9)),
        ]
        for (identifier, zone, start) in cases {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            var calendar = Calendar(identifier: identifier)
            calendar.timeZone = gregorian.timeZone
            let values = try (0..<60).map { offset in
                var day = start
                day.day = try XCTUnwrap(start.day) + offset
                return LivelineCalendarValue(date: try XCTUnwrap(gregorian.date(from: day)), value: 8)
            }
            try assertEveryDayIsDrawn(values, calendar: calendar, zone: "\(identifier) \(zone)")
        }
    }

    /// Samoa crossed the date line by skipping 30 December 2011.
    func testCalendarLeavesASkippedDayEmpty() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Apia"))
        func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9)))
        }
        let start = try date(2011, 12, 28)
        let days = (0...4).map { offset in
            LivelineAdvancedLayout.calendarDay(offset, from: start, calendar: calendar)
                .map { calendar.component(.day, from: $0) }
        }
        XCTAssertEqual(days, [28, 29, nil, 31, 1])
        XCTAssertEqual(LivelineAdvancedLayout.calendarDayOffset(from: start, to: try date(2011, 12, 31), calendar: calendar), 3)

        // A full year whose first day was skipped starts on the next one.
        let values = try [date(2011, 12, 29), date(2011, 12, 31), date(2012, 12, 29)]
            .map { LivelineCalendarValue(date: $0, value: 1) }
        XCTAssertEqual(
            LivelineAdvancedLayout.calendarValuesInSupportedSpan(values, calendar: calendar).map(\.date),
            values.dropFirst().map(\.date))
    }

    @MainActor
    private func assertEveryDayIsDrawn(
        _ values: [LivelineCalendarValue], calendar: Calendar, zone: String
    ) throws {
        let size = CGSize(width: 700, height: 140)
        let layout = LivelineLayout(
            size: size, padding: .init(top: 12, right: 12, bottom: 12, left: 12),
            minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1)
        let palette = LivelinePalette.resolve(accent: .green, mode: .light, lineWidth: 2)
        let style = LivelineCalendarHeatmapStyle(calendar: calendar)
        let grid = try XCTUnwrap(
            LivelineAdvancedLayout.calendar(values: values, style: style, layout: layout, textScale: .standard))
        XCTAssertEqual(grid.totalDays, values.count, zone)
        let targets = LivelineAdvancedInteractionBuilder.targets(
            content: .calendarHeatmap(values, style), layout: layout, palette: palette, configuration: .init(),
            targetLocation: nil, textScale: .standard)
        XCTAssertEqual(targets.map(\.selection.hover.time), values.map { $0.date.timeIntervalSince1970 }, zone)

        let renderer = ImageRenderer(content: Canvas { context, _ in
            LivelineRenderer.drawCalendarHeatmap(
                context: &context, values: values, style: style, layout: layout, palette: palette,
                reveal: 1, textScale: .standard, drawMarks: true, drawLabels: false)
        }.frame(width: size.width, height: size.height).background(Color.white))
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        for (day, target) in targets.enumerated() {
            let rect = grid.rect(dayOffset: day)
            guard case .rect(let region) = target.region else { return XCTFail("day \(day)") }
            XCTAssertEqual(region, rect, "\(zone) day \(day)")
            let color = try XCTUnwrap(image.colorAt(x: Int(rect.midX), y: Int(rect.midY))?.usingColorSpace(.deviceRGB))
            XCTAssertGreaterThan(color.saturationComponent, 0.4, "\(zone) day \(day) of \(values.count) looks empty")
        }
    }
    #endif
}
