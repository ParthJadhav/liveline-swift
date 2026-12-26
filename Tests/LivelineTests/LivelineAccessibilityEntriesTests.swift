import Foundation
import XCTest
@testable import Liveline

final class LivelineAccessibilityEntriesTests: XCTestCase {
    private let sizes = [0, 1, 7, 240]

    func testEveryKindReadsTheSameEntriesInAnyOrder() {
        let configuration = LivelineChartConfiguration(
            formatValue: { String(format: "%.2f", $0) },
            formatTime: { "T\($0)" }
        )
        for kind in LivelineChartKind.allCases {
            for size in sizes {
                let name = "\(kind) with \(size) samples"
                let content = Self.content(kind, count: size).normalized()
                let model = Self.model(content, configuration)
                let entries = Array(model.entries)

                XCTAssertEqual(entries.count, model.entryCount, name)
                if size == 240 { XCTAssertFalse(entries.isEmpty, name) }

                let summaryOnly = Self.model(content, configuration, includeEntries: false)
                XCTAssertTrue(summaryOnly.entries.isEmpty, name)
                XCTAssertEqual(summaryOnly.entryCount, model.entryCount, name)
                XCTAssertEqual(summaryOnly.summary, model.summary, name)

                // Jumping backwards through a fresh model never reads a
                // neighbor's text or a stale one.
                let reversed = Self.model(content, configuration)
                for index in entries.indices.reversed() {
                    XCTAssertEqual(reversed.entries[index], entries[index], "\(name), entry \(index)")
                    XCTAssertEqual(
                        reversed.value(at: index),
                        "\(entries[index].label), \(entries[index].value), \(index + 1) of \(entries.count)",
                        "\(name), entry \(index)"
                    )
                }
                XCTAssertEqual(reversed.value(at: entries.count), reversed.value(at: nil), name)
                XCTAssertEqual(reversed.value(at: -1), reversed.value(at: nil), name)
            }
        }
    }

    func testBuildingAndSpeakingFormatsOnlyTheSpokenEntry() {
        var calls = 0
        let configuration = LivelineChartConfiguration(
            formatValue: { calls += 1; return String($0) },
            formatTime: { calls += 1; return String($0) }
        )
        for kind in LivelineChartKind.allCases {
            let content = Self.content(kind, count: 1_000).normalized()
            let semantics = content.semantics()
            calls = 0
            let model = LivelineChartAccessibilityModel.make(
                content: content, semantics: semantics, configuration: configuration, hiddenSeries: [])
            XCTAssertLessThanOrEqual(calls, 1, "\(kind) formats entries while building")

            let selected = model.entryCount / 2
            let spoken = model.value(at: selected)
            // One summary value, then at most six numbers and a time.
            XCTAssertLessThanOrEqual(calls, 8, "\(kind) formats entries nobody asked for")

            // Re-evaluating the view or returning to this entry reuses its text.
            let callsAfterSpeaking = calls
            XCTAssertEqual(model.value(at: selected), spoken)
            XCTAssertEqual(calls, callsAfterSpeaking, "\(kind) formats the selected entry again")
            _ = model.value(at: 0)
            let callsAfterMoving = calls
            XCTAssertEqual(model.value(at: selected), spoken)
            XCTAssertEqual(calls, callsAfterMoving, "\(kind) reformats a previously visited entry")
        }
    }

    func testEntriesMatchAnEagerReference() {
        let configuration = LivelineChartConfiguration(
            formatValue: { "v\(Int($0))" },
            formatTime: { "t\(Int($0))" }
        )
        let points = (0..<40).map { LivelinePoint(time: Double($0), value: Double($0 * 3)) }
        func pointEntries(_ points: [LivelinePoint], prefix: String? = nil) -> [LivelineAccessibilityEntry] {
            points.enumerated().map { index, point in
                LivelineAccessibilityEntry(
                    id: "\(prefix ?? "point")-\(point.time)-\(index)",
                    label: (prefix.map { "\($0), " } ?? "") + "t\(Int(point.time))",
                    value: "v\(Int(point.value))"
                )
            }
        }

        XCTAssertEqual(
            Array(Self.model(.line(data: points, value: 1), configuration).entries), pointEntries(points))

        let series = ["a", "b", "c"].map {
            LivelineSeries(id: $0, data: points, value: 1, color: .blue, label: $0.uppercased())
        } + [LivelineSeries(id: "empty", data: [], value: 0, color: .red)]
        let hidden = Self.model(.series(series), configuration, hiddenSeries: ["b"])
        XCTAssertEqual(
            Array(hidden.entries), pointEntries(points, prefix: "A") + pointEntries(points, prefix: "C"))
        XCTAssertEqual(hidden.entryCount, 80)
        XCTAssertTrue(
            Self.model(.series(series), configuration, hiddenSeries: ["a", "b", "c"]).entries.isEmpty)

        func candleEntries(_ candles: [LivelineCandle]) -> [LivelineAccessibilityEntry] {
            candles.enumerated().map { index, candle in
                LivelineAccessibilityEntry(
                    id: "candle-\(candle.time)-\(index)",
                    label: "t\(Int(candle.time))",
                    value: "Open v\(Int(candle.open)), high v\(Int(candle.high)), "
                        + "low v\(Int(candle.low)), close v\(Int(candle.close))"
                )
            }
        }
        let candles = (0..<20).map {
            LivelineCandle(time: Double($0), open: 10, high: 14, low: 8, close: Double($0))
        }
        func candleContent(_ candles: [LivelineCandle], live: LivelineCandle?) -> LivelineChartContent {
            .candle(
                data: points, value: 1, candles: candles, candleWidth: 1,
                liveCandle: live, lineData: points, lineValue: nil)
        }
        let live = LivelineCandle(time: 20, open: 11, high: 15, low: 9, close: 12)
        XCTAssertEqual(
            Array(Self.model(candleContent(candles, live: live), configuration).entries),
            candleEntries(candles + [live]))
        XCTAssertEqual(
            Array(Self.model(candleContent([], live: nil), configuration).entries), pointEntries(points))

        var lineMode = configuration
        lineMode.lineMode = true
        XCTAssertEqual(
            Array(Self.model(candleContent(candles, live: live), lineMode).entries), pointEntries(points))

        var loading = configuration
        loading.loading = true
        let loadingModel = Self.model(.line(data: points, value: 1), loading)
        XCTAssertTrue(loadingModel.isLoading)
        XCTAssertTrue(loadingModel.entries.isEmpty)
        XCTAssertEqual(loadingModel.entryCount, 0)
    }

    func testSpokenEntryKeepsItsWordingWhileAFormatterChanges() {
        var unit = "km"
        let configuration = LivelineChartConfiguration(
            formatValue: { "\(Int($0)) \(unit)" },
            formatTime: { "T\(Int($0))" }
        )
        let points = (0..<3).map { LivelinePoint(time: Double($0), value: Double($0)) }
        let content = LivelineChartContent.line(data: points, value: 2)
        let state = LivelineRenderState()
        let model = Self.cachedModel(content, configuration, state: state)

        XCTAssertEqual(model.value(at: 1), "T1, 1 km, 2 of 3")
        XCTAssertTrue(model.summary.contains("2 km"))
        unit = "mi"
        XCTAssertEqual(model.value(at: 1), "T1, 1 km, 2 of 3")
        XCTAssertEqual(model.value(at: 2), "T2, 2 mi, 3 of 3")
        XCTAssertEqual(model.value(at: 1), "T1, 1 km, 2 of 3")

        // The next view update probes the same closures again. A change of
        // units invalidates the summary and the previously visited entries.
        let refreshed = Self.cachedModel(content, configuration, state: state)
        XCTAssertEqual(state.accessibilityModelBuildCount, 2)
        XCTAssertTrue(refreshed.summary.contains("2 mi"))
        XCTAssertEqual(refreshed.value(at: 1), "T1, 1 mi, 2 of 3")
    }

    func testRenderCacheReleasesFormatterOwnersAndUsesCurrentClosuresForNewEntries() {
        final class Owner {
            let name: String
            init(_ name: String) { self.name = name }
        }
        let points = [LivelinePoint(time: 1, value: 10), LivelinePoint(time: 2, value: 20)]
        let line = LivelineChartContent.line(data: points, value: 20)
        for content in [line, .advanced(.horizon(points, .init()))] {
            let state = LivelineRenderState()
            weak var captured: Owner?

            func read(_ index: Int, owner: Owner) -> LivelineAccessibilityEntry {
                captured = owner
                // Both owners agree on the cache key's probes.
                let configuration = LivelineChartConfiguration(
                    formatValue: { $0 == 10 || $0 == 20 ? owner.name : String($0) },
                    formatTime: { $0 == 1 || $0 == 2 ? owner.name : String($0) }
                )
                return Self.cachedModel(content, configuration, state: state).entries[index]
            }

            let first = read(0, owner: Owner("first"))
            XCTAssertNil(captured)
            let second = read(1, owner: Owner("second"))
            XCTAssertNil(captured)
            XCTAssertEqual(first.label, "first")
            XCTAssertEqual(first.value, "first")
            XCTAssertEqual(second.label, "second")
            XCTAssertEqual(second.value, "second")
            XCTAssertEqual(read(0, owner: Owner("third")), first)
            XCTAssertNil(captured)
            XCTAssertEqual(state.accessibilityModelBuildCount, 1)
        }
    }

    func testAdjustmentsCrossVisibleSeriesInOrderAndStopAtBothEnds() {
        var calls: [String] = []
        let configuration = LivelineChartConfiguration(
            formatValue: { calls.append("v\(Int($0))"); return String(Int($0)) },
            formatTime: { calls.append("t\(Int($0))"); return "T\(Int($0))" }
        )
        func series(_ id: String, _ values: [Int]) -> LivelineSeries {
            let points = values.map { LivelinePoint(time: Double($0), value: Double($0 * 10)) }
            return LivelineSeries(id: id, data: points, value: 0, color: .blue)
        }
        let content = LivelineChartContent.series([
            series("A", [1, 2]), series("hidden", [3, 4]), series("empty", []), series("B", [5, 6])
        ])
        let model = Self.model(content, configuration, hiddenSeries: ["hidden"])
        XCTAssertEqual(model.entryCount, 4)
        calls.removeAll() // Exclude the summary.
        var index: Int?
        func adjust(_ direction: LivelineAccessibilityAdjustment) -> String {
            index = model.adjustedIndex(from: index, direction: direction)
            return model.value(at: index)
        }
        XCTAssertEqual(adjust(.decrement), "B, T6, 60, 4 of 4")
        XCTAssertEqual(adjust(.increment), "B, T6, 60, 4 of 4")
        XCTAssertEqual(adjust(.decrement), "B, T5, 50, 3 of 4")
        XCTAssertEqual(adjust(.decrement), "A, T2, 20, 2 of 4")
        XCTAssertEqual(adjust(.decrement), "A, T1, 10, 1 of 4")
        XCTAssertEqual(adjust(.decrement), "A, T1, 10, 1 of 4")
        XCTAssertEqual(adjust(.increment), "A, T2, 20, 2 of 4")
        XCTAssertEqual(adjust(.increment), "B, T5, 50, 3 of 4")
        XCTAssertEqual(calls, ["t6", "v60", "t5", "v50", "t2", "v20", "t1", "v10"])
    }

    func testFirstReadingsSurviveCacheGrowthAndAppendingToCopies() {
        var calls = 0
        var entries = LivelineAccessibilityEntries()
        entries.formatting.value = { _ in
            calls += 1
            return "read \(calls)"
        }
        func append(_ values: [Int], to entries: inout LivelineAccessibilityEntries) {
            entries.append(values) { _, value, format in
                LivelineAccessibilityEntry(id: String(value), label: "", value: format.value(Double(value)))
            }
        }
        append(Array(0..<255), to: &entries)
        let first = entries[254]
        var sparseCopy = entries
        append([255], to: &sparseCopy)
        XCTAssertEqual(sparseCopy[254], first)

        // Fill just over half a page out of order. Empty slots must stay
        // unformatted and previously visited slots keep their text.
        let order = Array(stride(from: 254, through: 0, by: -2)) + [1, 5]
        let readings = order.map { entries[$0] }
        XCTAssertEqual(calls, order.count)
        XCTAssertEqual(order.map { entries[$0] }, readings)
        var denseCopy = entries
        append([700, 800, 900], to: &denseCopy)
        XCTAssertEqual(order.map { denseCopy[$0] }, readings)
        XCTAssertEqual(calls, order.count)

        // The two copies grow into the same last slot with different data.
        let nextPage = denseCopy[257]
        XCTAssertEqual(nextPage.id, "900")
        XCTAssertEqual(denseCopy[255].id, "700")
        XCTAssertEqual(sparseCopy[255].id, "255")
        XCTAssertEqual(denseCopy[3].id, "3")
        XCTAssertEqual(denseCopy[257], nextPage)
        XCTAssertEqual(denseCopy[254], first)
        XCTAssertEqual(calls, order.count + 4)
    }

    func testSectionsJoinInOrderAndCopiesStayIndependent() {
        func entry(_ text: String) -> LivelineAccessibilityEntry {
            LivelineAccessibilityEntry(id: text, label: text, value: text)
        }
        var entries = LivelineAccessibilityEntries()
        XCTAssertTrue(entries.isEmpty)
        var expected: [LivelineAccessibilityEntry] = []
        for (section, count) in [0, 3, 0, 1, 5, 0].enumerated() {
            entries.append(Array(0..<count)) { index, _, _ in entry("\(section)-\(index)") }
            expected += (0..<count).map { entry("\(section)-\($0)") }
        }
        XCTAssertEqual(entries.count, 9)
        XCTAssertEqual(Array(entries), expected)
        XCTAssertEqual(Array(entries.reversed()), expected.reversed())

        var first = entries
        var second = entries
        first.append([0]) { _, _, _ in entry("first") }
        second.append([0]) { _, _, _ in entry("second") }
        XCTAssertEqual(first[9], entry("first"))
        XCTAssertEqual(second[9], entry("second"))
        XCTAssertEqual(entries.count, 9)
        XCTAssertNotEqual(entries, first)
        XCTAssertNotEqual(first, second)
    }

    // MARK: - Fixtures

    private static func cachedModel(
        _ content: LivelineChartContent,
        _ configuration: LivelineChartConfiguration,
        state: LivelineRenderState
    ) -> LivelineChartAccessibilityModel {
        let key = LivelineAccessibilityModelKey.make(
            content: content, semantics: content.semantics(), configuration: configuration,
            hiddenSeries: [], includeEntries: true)
        return state.accessibilityModel(for: key, retaining: content, formatting: configuration.formatting) {
            Self.model(content, configuration)
        }
    }

    private static func model(
        _ content: LivelineChartContent,
        _ configuration: LivelineChartConfiguration,
        hiddenSeries: Set<String> = [],
        includeEntries: Bool = true
    ) -> LivelineChartAccessibilityModel {
        .make(
            content: content,
            semantics: content.semantics(hiddenSeries: hiddenSeries),
            configuration: configuration,
            hiddenSeries: hiddenSeries,
            includeEntries: includeEntries
        )
    }

    /// Content of every kind built from `count` samples. The switch is
    /// exhaustive so that a new kind has to take part.
    private static func content(_ kind: LivelineChartKind, count: Int) -> LivelineChartContent {
        let points = (0..<count).map {
            LivelinePoint(time: Double($0), value: 100 + Double($0 % 17) - Double($0 % 5) * 2)
        }
        let categories = (0..<min(count, 100)).map {
            LivelineCategoryValue(id: "c\($0)", label: "Category \($0)", value: Double($0 % 7))
        }
        let candles = points.map {
            LivelineCandle(
                time: $0.time, open: $0.value, high: $0.value + 2, low: $0.value - 2, close: $0.value + 1)
        }
        // Uneven groups, including an empty one.
        let groups = [0, 1, 2].map { group in
            LivelineDistributionSeries(
                id: "g\(group)", label: "Group \(group)",
                values: points.filter { Int($0.time) % 3 < group }.map(\.value))
        }
        let stacks = points.map { LivelineStackedPoint(time: $0.time, values: [$0.value, 4, -8]) }

        switch kind {
        case .line: return .line(data: points, value: 100)
        case .bars: return .bars(data: points, style: .init())
        case .range:
            return .range(
                data: points.map { .init(time: $0.time, lower: $0.value - 1, upper: $0.value + 1) },
                style: .init())
        case .scatter: return .scatter(data: points, value: 100, style: .init())
        case .steps: return .steps(data: points, value: 100, style: .init())
        case .lollipops: return .lollipops(data: points, style: .init())
        case .bubbles:
            return .bubbles(
                data: points.map { .init(time: $0.time, value: $0.value, magnitude: 3) }, style: .init())
        case .boxPlots:
            return .boxPlots(
                data: points.map {
                    .init(
                        time: $0.time, minimum: $0.value - 3, lowerQuartile: $0.value - 1,
                        median: $0.value, upperQuartile: $0.value + 1, maximum: $0.value + 3)
                }, style: .init())
        case .waterfall: return .waterfall(data: points, style: .init())
        case .errorBars:
            return .errorBars(
                data: points.map {
                    .init(time: $0.time, value: $0.value, lower: $0.value - 1, upper: $0.value + 1)
                }, style: .init())
        case .dumbbells:
            return .dumbbells(
                data: points.map { .init(time: $0.time, start: $0.value, end: $0.value + 2) }, style: .init())
        case .stackedBars: return .stackedBars(data: stacks, style: .init())
        case .stackedAreas: return .stackedAreas(data: stacks, style: .init())
        case .timeline:
            return .timeline(
                data: points.map {
                    .init(id: "t\($0.time)", label: "Job", start: $0.time, end: $0.time + 2, lane: 0)
                }, style: .init())
        case .heatmap:
            return .heatmap(
                data: (0..<count).map { .init(time: Double($0 / 4), row: $0 % 4, value: Double($0)) },
                style: .init())
        case .radar:
            return .radar(
                data: (0..<min(count, 12)).map { .init(label: "Axis \($0)", value: Double($0) / 12) },
                style: .init())
        case .donut: return .donut(data: categories, style: .init())
        case .gauge: return .gauge(value: 40, range: 0...100, style: .init())
        case .funnel: return .funnel(data: categories, style: .init())
        case .histogram: return .histogram(values: points.map(\.value), style: .init())
        case .bullet:
            return .bullet(
                style: .init(
                    measure: 72, target: 80,
                    ranges: [.init(value: 50, label: "Poor"), .init(value: 100, label: "Good")]))
        case .treemap:
            return .treemap(
                nodes: categories.map { category in
                    .init(
                        label: category.label,
                        children: (0..<3).map { .init(label: "\($0)", value: category.value + Double($0)) })
                }, style: .init())
        case .sunburst:
            return .sunburst(
                nodes: categories.map { category in
                    .init(
                        label: category.label,
                        children: (0..<3).map { .init(label: "\($0)", value: category.value + Double($0)) })
                }, style: .init())
        case .sankey:
            return .sankey(
                links: (0..<min(count, 100)).map {
                    .init(source: "S\($0 % 10)", target: "D\($0 / 10)", value: Double($0 % 3 + 1))
                }, style: .init())
        case .ecdf: return .advanced(.ecdf(groups, .init()))
        case .stripPlot: return .advanced(.stripPlot(groups, .init()))
        case .violin: return .advanced(.violin(groups, .init()))
        case .ridgeline: return .advanced(.ridgeline(groups, .init()))
        case .calendarHeatmap:
            return .advanced(
                .calendarHeatmap(
                    points.map {
                        .init(date: Date(timeIntervalSince1970: $0.time * 86_400), value: $0.value)
                    }, .init()))
        case .gantt:
            return .advanced(
                .gantt(
                    (0..<count).map {
                        .init(
                            id: "g\($0)", label: "Task \($0)", start: Double($0), end: Double($0 + 2),
                            lane: $0 % 5, progress: 0.4, dependencyIDs: $0 > 0 ? ["g\($0 - 1)"] : [])
                    }, .init()))
        case .chord:
            return .advanced(
                .chord(
                    (0..<count).map {
                        .init(source: "N\($0 % 9)", target: "N\(($0 * 5 + 1) % 9)", value: Double($0 % 3))
                    }, .init()))
        case .parallelCoordinates:
            return .advanced(
                .parallelCoordinates(
                    points.map { .init(id: "p\($0.time)", label: "Plan", values: [$0.value, 2, 3]) },
                    .init()))
        case .hexbin:
            return .advanced(
                .hexbin(
                    (0..<count).map { .init(id: "h\($0)", x: Double($0 % 13), y: Double($0 % 7)) }, .init()))
        case .bump:
            return .advanced(
                .bump(
                    (0..<3).map { series in
                        .init(
                            id: "b\(series)", label: "Team \(series)",
                            points: points.map { .init(time: $0.time, rank: Double(series + 1)) })
                    }, .init()))
        case .horizon: return .advanced(.horizon(points, .init()))
        case .marimekko:
            return .advanced(
                .marimekko(
                    (0..<min(count, 12)).map {
                        .init(id: "m\($0)", label: "Region \($0)", width: Double($0 % 4), segments: categories)
                    }, .init()))
        case .polarArea: return .advanced(.polarArea(categories, .init()))
        case .network:
            let nodes = min(count, 40)
            return .advanced(
                .network(
                    (0..<nodes).map { .init(id: "n\($0)", label: "Node \($0)") },
                    (0..<nodes * 2).map {
                        .init(source: "n\($0 % nodes)", target: "n\(($0 * 7 + 1) % nodes)")
                    }, .init()))
        case .contour:
            let side = Int(Double(count).squareRoot())
            return .advanced(
                .contour(
                    (0..<side * side).map {
                        .init(id: "k\($0)", x: Double($0 % side), y: Double($0 / side), value: Double($0 % 6))
                    }, .init()))
        case .ternary:
            return .advanced(
                .ternary(
                    (0..<count).map {
                        .init(id: "y\($0)", label: "Mix \($0)", a: Double($0 % 3), b: Double($0 % 5), c: 1)
                    }, .init()))
        case .waffle: return .advanced(.waffle(categories, .init()))
        case .volumeProfile:
            return .advanced(
                .volumeProfile(
                    (0..<count).map { .init(price: 100 + Double($0), volume: Double($0 % 9 + 1)) }, .init()))
        case .renko:
            let style = LivelineRenkoStyle(brickSize: 1)
            return .advanced(.renko(.init(points: points, style: style), style))
        case .heikinAshi: return .advanced(.heikinAshi(.init(source: candles), .init()))
        case .marketDepth:
            return .advanced(
                .marketDepth(
                    (0..<count).map {
                        $0 % 2 == 0
                            ? .init(price: 100 - Double($0) * 0.01, bidSize: 2)
                            : .init(price: 100 + Double($0) * 0.01, askSize: 3)
                    }, .init()))
        case .ohlcVolume:
            return .advanced(
                .ohlcVolume(
                    candles.map {
                        .init(
                            time: $0.time, open: $0.open, high: $0.high, low: $0.low, close: $0.close,
                            volume: 10)
                    }, .init()))
        case .pointAndFigure:
            let style = LivelinePointAndFigureStyle(boxSize: 1)
            return .advanced(.pointAndFigure(.init(points: points, style: style), style))
        case .candle:
            return .candle(
                data: points, value: 100, candles: candles, candleWidth: 1,
                liveCandle: nil, lineData: points, lineValue: nil)
        case .series:
            return .series(
                groups.map { group in
                    .init(id: group.id, data: Array(points.prefix(group.values.count)), value: 100, color: .blue)
                })
        }
    }
}
