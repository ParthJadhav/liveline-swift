import XCTest
@testable import Liveline

final class LivelinePreparationTests: XCTestCase {
    func testBoxPlotNormalizationChecksMutationsBeforeReusingInput() {
        let points = (0..<100).map { index in
            LivelineBoxPlotPoint(
                time: Double(index), minimum: -3, lowerQuartile: 1, median: 1, upperQuartile: 2, maximum: 4
            )
        }
        XCTAssertTrue(LivelineInputNormalizer.boxPlots(points).livelineSharesStorage(with: points))

        var edited = points[50]
        edited.median = -10
        edited.maximum = .greatestFiniteMagnitude
        var invalid = points[60]
        invalid.lowerQuartile = .nan
        var late = points[70]
        late.time = .greatestFiniteMagnitude
        let result = LivelineInputNormalizer.boxPlots([late, points[50], invalid, edited, points[0]])
        XCTAssertEqual(result.map(\.time), [0, 50, LivelineScalar.maximumTimeMagnitude])
        XCTAssertEqual(result[1], LivelineBoxPlotPoint(
            time: 50, minimum: -10, lowerQuartile: -3, median: 1,
            upperQuartile: 2, maximum: LivelineScalar.maximumValueMagnitude
        ))
    }

    func testContentNormalizationOrdersDeduplicatesAndDropsInvalidPoints() throws {
        let content = LivelineChartContent.line(
            data: [
                LivelinePoint(time: 30, value: 3),
                LivelinePoint(time: 10, value: 1),
                LivelinePoint(time: 20, value: 2),
                LivelinePoint(time: 20, value: 22),
                LivelinePoint(time: .nan, value: 4),
                LivelinePoint(time: 40, value: .infinity),
            ],
            value: .nan
        ).normalized()

        guard case let .line(data, value) = content else {
            return XCTFail("Expected normalized line content")
        }

        XCTAssertEqual(data, [
            LivelinePoint(time: 10, value: 1),
            LivelinePoint(time: 20, value: 22),
            LivelinePoint(time: 30, value: 3),
        ])
        XCTAssertEqual(value, 3)
        XCTAssertEqual(data.livelineVisible(in: 15...25), [LivelinePoint(time: 20, value: 22)])
    }

    func testSortedInputSkipsNormalizationWork() {
        let points = (0..<64).map { LivelinePoint(time: Double($0) * 0.5, value: Double($0)) }

        let normalized = LivelineInputNormalizer.points(points)
        XCTAssertEqual(normalized, points)
        XCTAssertTrue(normalized.livelineSharesStorage(with: points), "sorted input should reuse its buffer")

        let content = LivelineChartContent.line(data: points, value: 63)
        guard case let .line(normalizedData, normalizedValue) = content.normalized() else {
            return XCTFail("Expected normalized line content")
        }
        XCTAssertTrue(normalizedData.livelineSharesStorage(with: points))
        XCTAssertEqual(normalizedValue, 63)
    }

    func testFastPathAndSlowPathAgreeOnUnsortedAndDuplicateInput() {
        let unsorted = [
            LivelinePoint(time: 30, value: 3),
            LivelinePoint(time: 10, value: 1),
            LivelinePoint(time: 20, value: 2),
            LivelinePoint(time: 20, value: 22),
            LivelinePoint(time: .nan, value: 4),
            LivelinePoint(time: 40, value: .infinity),
        ]

        let normalized = LivelineInputNormalizer.points(unsorted)
        XCTAssertFalse(normalized.livelineSharesStorage(with: unsorted))
        // Re-normalizing an already-clean array must be a no-op, so the fast
        // path and the sort path have to land on the same samples.
        XCTAssertEqual(LivelineInputNormalizer.points(normalized), normalized)
        XCTAssertTrue(LivelineInputNormalizer.points(normalized).livelineSharesStorage(with: normalized))

        let cells = [
            LivelineHeatmapCell(time: 20, row: 2, value: 30),
            LivelineHeatmapCell(time: 10, row: 1, value: 20),
            LivelineHeatmapCell(time: 10, row: 1, value: 21),
        ]
        let normalizedCells = LivelineInputNormalizer.heatmap(cells)
        XCTAssertFalse(normalizedCells.livelineSharesStorage(with: cells))
        XCTAssertEqual(LivelineInputNormalizer.heatmap(normalizedCells), normalizedCells)
        XCTAssertTrue(LivelineInputNormalizer.heatmap(normalizedCells).livelineSharesStorage(with: normalizedCells))

        let clean = [
            LivelineSeries(id: "a", data: [LivelinePoint(time: 0, value: 1)], value: 1, color: .blue),
            LivelineSeries(id: "b", data: [LivelinePoint(time: 0, value: 2)], value: 2, color: .red),
        ]
        XCTAssertTrue(LivelineInputNormalizer.series(clean).livelineSharesStorage(with: clean))
    }

    func testPreparedChartCacheInvalidatesOnDataAndEdgeChanges() {
        let state = LivelineRenderState()
        let points = (0..<200).map { LivelinePoint(time: Double($0), value: Double($0 % 11)) }
        let content = LivelineChartContent.line(data: points, value: 5).normalized()
        let configuration = LivelineChartConfiguration()

        func prepare(_ content: LivelineChartContent, leftEdge: TimeInterval) -> LivelinePreparedChart {
            LivelineChartPreparer.prepare(
                for: content,
                hiddenSeries: [],
                leftEdge: leftEdge,
                rightEdge: 150,
                config: configuration,
                state: state
            )
        }

        let first = prepare(content, leftEdge: 10)
        let repeated = prepare(content, leftEdge: 10)
        XCTAssertTrue(
            repeated.primaryVisible.livelineSharesStorage(with: first.primaryVisible),
            "an unchanged frame should reuse the prepared chart"
        )

        let movedEdges = prepare(content, leftEdge: 20)
        XCTAssertFalse(movedEdges.primaryVisible.livelineSharesStorage(with: first.primaryVisible))
        XCTAssertEqual(movedEdges.primaryVisible.first?.time, 18)

        let restored = prepare(content, leftEdge: 10)
        let appended = LivelineChartContent.line(
            data: points + [LivelinePoint(time: 200, value: 4)],
            value: 4
        ).normalized()
        let afterAppend = prepare(appended, leftEdge: 10)
        XCTAssertFalse(
            afterAppend.primaryVisible.livelineSharesStorage(with: restored.primaryVisible),
            "appended samples must invalidate the prepared chart"
        )
        XCTAssertEqual(afterAppend.primaryValue, 4)

        // A prepared chart without render state never consults the cache.
        let uncached = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 10,
            rightEdge: 150,
            config: configuration
        )
        XCTAssertEqual(uncached.primaryVisible, restored.primaryVisible)
    }

    func testPreparedChartCacheCoalescesSubpixelEdgeMovement() throws {
        var points = (0..<240).map {
            LivelinePoint(time: Double($0), value: Double($0 % 13))
        }
        points.append(LivelinePoint(time: 160.105, value: 99))
        points.sort { $0.time < $1.time }
        let content = LivelineChartContent.line(data: points, value: 5)
        let configuration = LivelineChartConfiguration(window: 60)
        let state = LivelineRenderState()

        let firstKey = try XCTUnwrap(LivelineChartPreparer.cacheKey(
            for: content,
            hiddenSeries: [],
            leftEdge: 100.1,
            rightEdge: 160.1,
            config: configuration
        ))
        let subpixelKey = try XCTUnwrap(LivelineChartPreparer.cacheKey(
            for: content,
            hiddenSeries: [],
            leftEdge: 100.11,
            rightEdge: 160.11,
            config: configuration
        ))
        let movedKey = try XCTUnwrap(LivelineChartPreparer.cacheKey(
            for: content,
            hiddenSeries: [],
            leftEdge: 100.3,
            rightEdge: 160.3,
            config: configuration
        ))

        XCTAssertEqual(firstKey, subpixelKey)
        XCTAssertNotEqual(firstKey, movedKey)

        let first = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 100.1,
            rightEdge: 160.1,
            config: configuration,
            state: state
        )
        XCTAssertFalse(first.primaryVisible.contains { $0.time == 160.105 })
        XCTAssertEqual(first.rangePointsMaximum, 12)
        let repeated = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 100.11,
            rightEdge: 160.11,
            config: configuration,
            state: state
        )
        let uncachedRepeated = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 100.11,
            rightEdge: 160.11,
            config: configuration
        )
        XCTAssertEqual(repeated.primaryVisible, uncachedRepeated.primaryVisible)
        XCTAssertEqual(repeated.rangePointsMinimum, uncachedRepeated.rangePointsMinimum)
        XCTAssertEqual(repeated.rangePointsMaximum, uncachedRepeated.rangePointsMaximum)
        XCTAssertTrue(repeated.primaryVisible.contains { $0.time == 160.105 })
        XCTAssertTrue(repeated.primaryVisible.livelineSharesStorage(
            with: try XCTUnwrap(state.preparedChart(for: subpixelKey)).primaryVisible
        ))

        let timeline = LivelineChartContent.timeline(
            data: [LivelineTimelineItem(
                id: "future", label: "Future", start: 160.105, end: 170, lane: 0
            )],
            style: LivelineTimelineStyle()
        )
        XCTAssertNotEqual(
            LivelineChartPreparer.cacheKey(
                for: timeline, hiddenSeries: [], leftEdge: 100.1, rightEdge: 160.1,
                config: configuration
            ),
            LivelineChartPreparer.cacheKey(
                for: timeline, hiddenSeries: [], leftEdge: 100.11, rightEdge: 160.11,
                config: configuration
            ),
            "timeline events can cross a window edge even when their end-time range point cannot detect it"
        )
    }

    func testRepeatingAOneSidedLineFallbackKeepsTheReusableBucket() {
        var points = (0..<200).map { LivelinePoint(time: Double($0), value: Double($0)) }
        points.insert(LivelinePoint(time: 160.105, value: 500), at: 161)
        let content = LivelineChartContent.line(data: points, value: 199)
        let configuration = LivelineChartConfiguration(window: 60)
        let state = LivelineRenderState()
        func prepare(_ left: Double) -> LivelinePreparedChart {
            LivelineChartPreparer.prepare(
                for: content, hiddenSeries: [], leftEdge: left, rightEdge: left + 60,
                config: configuration, includesLiveValue: false, state: state
            )
        }

        let bucket = prepare(100.11)
        XCTAssertEqual(bucket.rangePointsMaximum, 500)
        for _ in 0..<3 {
            XCTAssertEqual(prepare(100.1).rangePointsMaximum, 160)
        }
        XCTAssertTrue(prepare(100.11).primaryVisible.livelineSharesStorage(with: bucket.primaryVisible))
    }

    func testRepeatedExactLineReplacesAnUnusableBucketAndRequiresBothEdges() throws {
        var points = (0..<200).map { LivelinePoint(time: Double($0), value: Double($0)) }
        points += [
            LivelinePoint(time: 98.09, value: -500),
            LivelinePoint(time: 160.105, value: 500),
            LivelinePoint(time: 160.125, value: 900),
        ]
        points.sort { $0.time < $1.time }
        let content = LivelineChartContent.line(data: points, value: 199)
        let configuration = LivelineChartConfiguration(window: 60)
        let state = LivelineRenderState()

        func prepare(_ left: Double, _ right: Double, using state: LivelineRenderState?) -> LivelinePreparedChart {
            LivelineChartPreparer.prepare(
                for: content, hiddenSeries: [], leftEdge: left, rightEdge: right,
                config: configuration, includesLiveValue: false, state: state
            )
        }

        let key = try XCTUnwrap(LivelineChartPreparer.cacheKey(
            for: content, hiddenSeries: [], leftEdge: 100.1, rightEdge: 160.1,
            config: configuration, includesLiveValue: false
        ))
        // During motion only the unusable bucket's time bounds are needed.
        let first = prepare(100.1, 160.1, using: state)
        let times = try XCTUnwrap(state.replacedLineBucket(for: key))
        XCTAssertEqual(times, 98.09...160.125)
        XCTAssertNil(state.preparedChart(for: key))
        XCTAssertEqual(prepare(100.11, 160.11, using: state).rangePointsMaximum, 500)
        let returned = prepare(100.1, 160.1, using: state)
        XCTAssertEqual(returned.rangePointsMaximum, 160)
        XCTAssertFalse(returned.primaryVisible.livelineSharesStorage(with: first.primaryVisible))
        let second = prepare(100.1, 160.1, using: state)
        let third = prepare(100.1, 160.1, using: state)
        XCTAssertNil(state.preparedChart(for: key))
        XCTAssertFalse(returned.primaryVisible.livelineSharesStorage(with: second.primaryVisible))
        XCTAssertTrue(second.primaryVisible.livelineSharesStorage(with: third.primaryVisible))
        XCTAssertTrue(second.hoverPoints.livelineSharesStorage(with: third.hoverPoints))

        // Check either edge moving by one ULP, crossing both outliers, and returning.
        var previous = third
        for (left, right) in [
            (100.1.nextUp, 160.1), (100.1.nextUp, 160.1.nextUp),
            (100.11, 160.11), (100.1, 160.1), (100.13, 160.13), (100.11, 160.11),
        ] {
            let actual = prepare(left, right, using: state)
            let expected = prepare(left, right, using: nil)
            XCTAssertEqual(actual.primaryVisible, expected.primaryVisible)
            XCTAssertEqual(actual.hoverPoints, expected.hoverPoints)
            XCTAssertEqual(actual.rangePointsMinimum, expected.rangePointsMinimum)
            XCTAssertEqual(actual.rangePointsMaximum, expected.rangePointsMaximum)
            XCTAssertFalse(actual.primaryVisible.livelineSharesStorage(with: previous.primaryVisible))
            previous = actual
        }
        let settled = prepare(100.11, 160.11, using: state)
        XCTAssertFalse(settled.primaryVisible.livelineSharesStorage(with: previous.primaryVisible))
        XCTAssertTrue(prepare(100.11, 160.11, using: state).primaryVisible.livelineSharesStorage(
            with: settled.primaryVisible
        ))
    }

    func testExactLineInvalidatesOnMutationLiveEdgeAndReconcile() {
        var points = (0..<200).map { LivelinePoint(time: Double($0), value: Double($0)) }
        points.insert(LivelinePoint(time: 160.105, value: 500), at: 161)
        points.insert(LivelinePoint(time: 98.09, value: -500), at: 99)
        let state = LivelineRenderState()
        let configuration = LivelineChartConfiguration(window: 60)
        func prepare(live: Bool = false) -> LivelinePreparedChart {
            LivelineChartPreparer.prepare(
                for: .line(data: points, value: 199), hiddenSeries: [], leftEdge: 100.1, rightEdge: 160.1,
                config: configuration, includesLiveValue: live, state: state
            )
        }
        _ = prepare()
        let frozen = prepare()
        XCTAssertTrue(prepare().primaryVisible.livelineSharesStorage(with: frozen.primaryVisible))
        XCTAssertFalse(prepare(live: true).primaryVisible.livelineSharesStorage(with: frozen.primaryVisible))
        _ = prepare()
        let restored = prepare()
        points[120].value = 999
        XCTAssertEqual(prepare().rangePointsMaximum, 999)
        let edited = prepare()
        XCTAssertFalse(edited.primaryVisible.livelineSharesStorage(with: restored.primaryVisible))
        XCTAssertTrue(prepare().primaryVisible.livelineSharesStorage(with: edited.primaryVisible))
        state.reconcile(identity: .init(kind: .bars), anchorValue: 0, window: 60)
        XCTAssertFalse(prepare().primaryVisible.livelineSharesStorage(with: edited.primaryVisible))
    }

    func testPreparedChartCacheInvalidatesAfterAnInteriorArrayMutation() throws {
        var points = (0..<200).map {
            LivelinePoint(time: Double($0), value: Double($0))
        }
        let state = LivelineRenderState()
        let configuration = LivelineChartConfiguration()

        let first = LivelineChartPreparer.prepare(
            for: .line(data: points, value: 199),
            hiddenSeries: [],
            leftEdge: 50,
            rightEdge: 150,
            config: configuration,
            state: state
        )
        let originalStorage = points.livelineStorageIdentity

        points[100].value = 9_999
        XCTAssertNotEqual(
            points.livelineStorageIdentity,
            originalStorage,
            "the live cache must retain the old buffer so mutation takes the copy-on-write path"
        )

        let updated = LivelineChartPreparer.prepare(
            for: .line(data: points, value: 199),
            hiddenSeries: [],
            leftEdge: 50,
            rightEdge: 150,
            config: configuration,
            state: state
        )
        XCTAssertEqual(
            try XCTUnwrap(updated.primaryVisible.first { $0.time == 100 }).value,
            9_999
        )
        XCTAssertFalse(updated.primaryVisible.livelineSharesStorage(with: first.primaryVisible))
    }

    func testSnappedCachePreservesExactWindowsWhenPrimaryPointsCannotGuardTheRange() {
        let configuration = LivelineChartConfiguration(window: 60)
        let contents: [LivelineChartContent] = [
            .series([
                LivelineSeries(
                    id: "primary",
                    data: [
                        LivelinePoint(time: 99, value: 1),
                        LivelinePoint(time: 160, value: 2),
                    ],
                    value: 2,
                    color: .blue
                ),
                LivelineSeries(
                    id: "secondary",
                    data: [
                        LivelinePoint(time: 99, value: 3),
                        LivelinePoint(time: 160, value: 4),
                        LivelinePoint(time: 160.105, value: 999),
                    ],
                    value: 4,
                    color: .red
                ),
            ]),
            .heatmap(
                data: [
                    LivelineHeatmapCell(time: 99, row: 0, value: 1),
                    LivelineHeatmapCell(time: 160, row: 0, value: 2),
                    LivelineHeatmapCell(time: 160.105, row: 0, value: 999),
                ],
                style: LivelineHeatmapStyle()
            ),
        ]

        func assertMatchesUncached(
            _ content: LivelineChartContent,
            leftEdge: TimeInterval,
            rightEdge: TimeInterval,
            state: LivelineRenderState,
            file: StaticString = #filePath,
            line: UInt = #line
        ) -> LivelinePreparedChart {
            let cached = LivelineChartPreparer.prepare(
                for: content, hiddenSeries: [], leftEdge: leftEdge, rightEdge: rightEdge,
                config: configuration, state: state
            )
            let uncached = LivelineChartPreparer.prepare(
                for: content, hiddenSeries: [], leftEdge: leftEdge, rightEdge: rightEdge,
                config: configuration
            )
            XCTAssertEqual(cached.primaryVisible, uncached.primaryVisible, file: file, line: line)
            XCTAssertEqual(cached.rangePoints, uncached.rangePoints, file: file, line: line)
            XCTAssertEqual(cached.rangeOverride, uncached.rangeOverride, file: file, line: line)
            XCTAssertEqual(cached.primaryValue, uncached.primaryValue, file: file, line: line)
            XCTAssertEqual(cached.rangePointsMinimum, uncached.rangePointsMinimum, file: file, line: line)
            XCTAssertEqual(cached.rangePointsMaximum, uncached.rangePointsMaximum, file: file, line: line)
            return cached
        }

        for content in contents {
            let state = LivelineRenderState()
            let before = assertMatchesUncached(
                content, leftEdge: 100.1, rightEdge: 160.1, state: state
            )
            XCTAssertLessThan(before.rangePointsMaximum, 999)
            let repeatedBefore = assertMatchesUncached(
                content, leftEdge: 100.1, rightEdge: 160.1, state: state
            )
            XCTAssertLessThan(repeatedBefore.rangePointsMaximum, 999)
            let after = assertMatchesUncached(
                content, leftEdge: 100.11, rightEdge: 160.11, state: state
            )
            XCTAssertEqual(after.rangePointsMaximum, 999)
        }
    }

    func testDerivedIdentityCachesInvalidateAfterInteriorArrayMutations() {
        do {
            var points = (0..<8).map {
                LivelinePoint(time: Double($0), value: Double($0 + 1))
            }
            let state = LivelineRenderState()
            let first = state.waterfallSegments(points: points, initialValue: 10)
            let storage = points.livelineStorageIdentity
            points[3].value = 100
            XCTAssertNotEqual(points.livelineStorageIdentity, storage)
            let updated = state.waterfallSegments(points: points, initialValue: 10)
            XCTAssertEqual(
                updated,
                LivelineMath.waterfallSegments(points: points, initialValue: 10)
            )
            XCTAssertNotEqual(updated, first)
        }

        do {
            var values = [1.0, 2, 3, 4, 5]
            let state = LivelineRenderState()
            let first = state.histogramBins(values: values, binning: .count(3))
            let storage = values.livelineStorageIdentity
            values[2] = 100
            XCTAssertNotEqual(values.livelineStorageIdentity, storage)
            let updated = state.histogramBins(values: values, binning: .count(3))
            XCTAssertEqual(
                updated,
                LivelineMath.histogramBins(values: values, binning: .count(3))
            )
            XCTAssertNotEqual(updated, first)
        }

        do {
            var nodes = [
                LivelineTreemapNode(label: "A", value: 6),
                LivelineTreemapNode(label: "B", value: 4),
                LivelineTreemapNode(label: "C", value: 2),
            ]
            let state = LivelineRenderState()
            let rect = CGRect(x: 0, y: 0, width: 240, height: 160)
            let style = LivelineTreemapStyle()
            let first = state.treemapLayout(nodes: nodes, style: style, in: rect)
            let storage = nodes.livelineStorageIdentity
            nodes[1].value = 40
            XCTAssertNotEqual(nodes.livelineStorageIdentity, storage)
            let updated = state.treemapLayout(nodes: nodes, style: style, in: rect)
            XCTAssertEqual(
                updated,
                LivelineMath.treemapLayout(
                    nodes: nodes,
                    in: rect,
                    padding: style.resolvedPadding,
                    groupPadding: style.resolvedGroupPadding,
                    groupHeaderHeight: style.resolvedGroupHeaderHeight
                )
            )
            XCTAssertNotEqual(updated, first)
        }

        do {
            var links = [
                LivelineSankeyLink(source: "A", target: "B", value: 10),
                LivelineSankeyLink(source: "B", target: "C", value: 4),
                LivelineSankeyLink(source: "C", target: "D", value: 2),
            ]
            let state = LivelineRenderState()
            let first = state.sankeyGraph(links: links)
            let storage = links.livelineStorageIdentity
            links[1].value = 40
            XCTAssertNotEqual(links.livelineStorageIdentity, storage)
            let updated = state.sankeyGraph(links: links)
            XCTAssertEqual(updated, LivelineMath.sankeyGraph(links: links))
            XCTAssertNotEqual(updated, first)
        }

        do {
            var points = [
                LivelinePoint(time: 0, value: 1),
                LivelinePoint(time: 1, value: 2),
                LivelinePoint(time: 2, value: 3),
            ]
            let state = LivelineRenderState()
            let configuration = LivelineChartConfiguration()

            func model(for content: LivelineChartContent) -> LivelineChartAccessibilityModel {
                let semantics = content.semantics()
                let key = LivelineAccessibilityModelKey.make(
                    content: content,
                    semantics: semantics,
                    configuration: configuration,
                    hiddenSeries: [],
                    includeEntries: true
                )
                return state.accessibilityModel(for: key, retaining: content, formatting: configuration.formatting) {
                    LivelineChartAccessibilityModel.make(
                        content: content,
                        semantics: semantics,
                        configuration: configuration,
                        hiddenSeries: []
                    )
                }
            }

            let first = model(for: .line(data: points, value: points.last?.value ?? 0))
            let storage = points.livelineStorageIdentity
            points[1].value = 9_999
            XCTAssertNotEqual(points.livelineStorageIdentity, storage)
            let updated = model(for: .line(data: points, value: points.last?.value ?? 0))
            XCTAssertEqual(updated.entries[1].value, configuration.formatValue(9_999))
            XCTAssertNotEqual(updated, first)

            var candles = (0..<50).map {
                LivelineCandleVolume(time: Double($0), open: 3, high: 5, low: 2, close: 4, volume: 10)
            }
            state.reconcile(identity: .init(kind: .ohlcVolume), anchorValue: 4, window: 60)
            _ = model(for: .advanced(.ohlcVolume(candles, .init())))
            let builds = state.accessibilityModelBuildCount
            _ = model(for: .advanced(.ohlcVolume(candles.map { $0 }, .init())))
            XCTAssertEqual(state.accessibilityModelBuildCount, builds)

            // An edit outside the momentum window leaves the latest price unchanged.
            candles[10].volume += 1
            _ = model(for: .advanced(.ohlcVolume(candles, .init())))
            XCTAssertEqual(state.accessibilityModelBuildCount, builds + 1)

            state.reconcile(identity: .init(kind: .line), anchorValue: 4, window: 60)
            let released = candles.livelineStorageIdentity
            candles[10].volume += 1
            XCTAssertEqual(candles.livelineStorageIdentity, released, "A reset must release the cached history")
        }
    }

    func testWaterfallSegmentsAreMemoizedUntilSamplesChange() {
        let state = LivelineRenderState()
        let points = (0..<64).map { LivelinePoint(time: Double($0), value: Double($0 % 5) - 2) }

        let first = state.waterfallSegments(points: points, initialValue: 10)
        let repeated = state.waterfallSegments(points: points, initialValue: 10)
        XCTAssertTrue(repeated.livelineSharesStorage(with: first))
        XCTAssertEqual(first, LivelineMath.waterfallSegments(points: points, initialValue: 10))

        let rebased = state.waterfallSegments(points: points, initialValue: 20)
        XCTAssertFalse(rebased.livelineSharesStorage(with: first))
        XCTAssertEqual(rebased, LivelineMath.waterfallSegments(points: points, initialValue: 20))

        let extended = points + [LivelinePoint(time: 64, value: 3)]
        let grown = state.waterfallSegments(points: extended, initialValue: 20)
        XCTAssertEqual(grown, LivelineMath.waterfallSegments(points: extended, initialValue: 20))
    }

    func testTreemapLayoutIsMemoizedPerNodeSetAndPlotSize() {
        let nodes = [
            LivelineTreemapNode(label: "A", value: 6),
            LivelineTreemapNode(label: "B", value: 4),
        ]
        let style = LivelineTreemapStyle()
        let state = LivelineRenderState()
        let rect = CGRect(x: 0, y: 0, width: 200, height: 120)

        let tiles = state.treemapLayout(nodes: nodes, style: style, in: rect).tiles
        XCTAssertEqual(tiles.count, 2)
        XCTAssertTrue(
            state.treemapLayout(nodes: nodes, style: style, in: rect).tiles.livelineSharesStorage(with: tiles)
        )
        // A resize is the one input a radial kind would not have; the treemap
        // must fall out of the memo when the plot changes shape.
        XCTAssertFalse(
            state.treemapLayout(nodes: nodes, style: style, in: rect.insetBy(dx: 4, dy: 0))
                .tiles.livelineSharesStorage(with: tiles)
        )
        XCTAssertFalse(
            state.treemapLayout(nodes: nodes, style: LivelineTreemapStyle(padding: 8), in: rect)
                .tiles.livelineSharesStorage(with: tiles)
        )

        let content = LivelineChartContent.treemap(nodes: nodes, style: style)
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: LivelineChartConfiguration(),
            state: state
        )
        XCTAssertTrue(prepared.hasData)
        XCTAssertEqual(prepared.primaryValue, 10)
        XCTAssertFalse(
            LivelineChartPreparer.prepare(
                for: .treemap(nodes: [], style: style),
                hiddenSeries: [],
                leftEdge: 0,
                rightEdge: 10,
                config: LivelineChartConfiguration()
            ).hasData
        )
    }

    func testSankeyGraphIsMemoizedOnTheLinksAndSurvivesResizes() {
        let links = [
            LivelineSankeyLink(source: "A", target: "B", value: 10),
            LivelineSankeyLink(source: "B", target: "C", value: 4),
        ]
        let state = LivelineRenderState()

        let graph = state.sankeyGraph(links: links)
        XCTAssertEqual(graph.nodes.count, 3)
        XCTAssertEqual(state.sankeyGraph(links: links), graph)
        XCTAssertNotEqual(
            state.sankeyGraph(links: [LivelineSankeyLink(source: "A", target: "B", value: 10)]),
            graph
        )

        let content = LivelineChartContent.sankey(links: links, style: LivelineSankeyStyle())
        let configuration = LivelineChartConfiguration()
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: configuration,
            state: state
        )
        XCTAssertEqual(prepared.rangePoints.map(\.value), [10, 4])
        XCTAssertEqual(prepared.primaryValue, 14)
        let movedWindow = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 100,
            rightEdge: 200,
            config: configuration,
            state: state
        )
        XCTAssertTrue(movedWindow.rangePoints.livelineSharesStorage(with: prepared.rangePoints))

        // A flow chart's prepared layout does depend on the links, so its cache
        // key has to change with them.
        let key = LivelineChartPreparer.cacheKey(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: configuration
        )
        XCTAssertNotEqual(
            key,
            LivelineChartPreparer.cacheKey(
                for: .sankey(
                    links: [LivelineSankeyLink(source: "A", target: "Z", value: 10)],
                    style: LivelineSankeyStyle()
                ),
                hiddenSeries: [],
                leftEdge: 0,
                rightEdge: 10,
                config: configuration
            )
        )
    }

    func testHistogramPreparationBinsOnceAndSpansTheCountAxis() {
        let values = [1.0, 2, 2, 3, 3, 3, 4, 9]
        let content = LivelineChartContent.histogram(values: values, style: LivelineHistogramStyle(binning: .count(4)))
        let configuration = LivelineChartConfiguration()
        let state = LivelineRenderState()

        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: configuration,
            state: state
        )
        let bins = LivelineMath.histogramBins(values: values, binning: .count(4))

        XCTAssertEqual(prepared.rangePoints.map(\.value), bins.map { Double($0.count) })
        XCTAssertEqual(prepared.rangeOverride, 0...Double(bins.map(\.count).max() ?? 1))
        XCTAssertEqual(prepared.primaryValue, Double(values.count))
        XCTAssertTrue(prepared.hasData)
        let movedWindow = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 100,
            rightEdge: 200,
            config: configuration,
            state: state
        )
        XCTAssertTrue(movedWindow.rangePoints.livelineSharesStorage(with: prepared.rangePoints))

        // Binning is cacheable: identical samples and rule reuse the buffer.
        let repeated = state.histogramBins(values: values, binning: .count(4))
        XCTAssertTrue(state.histogramBins(values: values, binning: .count(4)).livelineSharesStorage(with: repeated))
        XCTAssertFalse(state.histogramBins(values: values, binning: .count(3)).livelineSharesStorage(with: repeated))

        let key = LivelineChartPreparer.cacheKey(
            for: content,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: configuration
        )
        XCTAssertNotEqual(
            key,
            LivelineChartPreparer.cacheKey(
                for: .histogram(values: values, style: LivelineHistogramStyle(binning: .count(3))),
                hiddenSeries: [],
                leftEdge: 0,
                rightEdge: 10,
                config: configuration
            )
        )
    }

    func testHistogramNormalizationDropsNonFiniteSamplesAndReusesCleanInput() {
        let clean = [1.0, 2, 3]
        guard case let .histogram(values, _) = LivelineChartContent
            .histogram(values: clean, style: LivelineHistogramStyle())
            .normalized()
        else {
            return XCTFail("Expected normalized histogram content")
        }
        XCTAssertTrue(values.livelineSharesStorage(with: clean))

        guard case let .histogram(repaired, _) = LivelineChartContent
            .histogram(values: [1, .nan, 3, .infinity], style: LivelineHistogramStyle())
            .normalized()
        else {
            return XCTFail("Expected normalized histogram content")
        }
        XCTAssertEqual(repaired, [1, 3])
    }

    func testProjectedSemanticsMatchFullHistory() {
        // At 20 samples the outlier suppresses movement. At 21 it leaves the lookback.
        let outlier = [1e100] + (1...19).map(Double.init)
        let histories: [[Double]] = [
            [], [1], [1, 2, 3, 4], [1, 2, 3, 4, 5], [2, 1, 0, -1, -2],
            [100, 0, 1, 2, 3, 12], Array(outlier.dropLast()), outlier, outlier + [20],
            Array(repeating: -1e100, count: 500) + (1...20).map { -Double($0) },
        ]
        for values in histories {
            let points = values.enumerated().map { LivelinePoint(time: 10 + Double($0.offset), value: $0.element) }
            func check(
                _ content: LivelineChartContent,
                _ kind: LivelineChartKind,
                _ capabilities: LivelineChartCapabilities = .discreteCartesian,
                reference: [LivelinePoint] = points
            ) {
                let actual = content.semantics(activeWindow: 2)
                let context = "\(kind), \(values.count) samples"
                XCTAssertEqual(actual.identity, LivelineChartIdentity(kind: kind), context)
                XCTAssertEqual(actual.capabilities, capabilities, context)
                XCTAssertEqual(actual.currentValue, reference.last?.value ?? 0, context)
                XCTAssertEqual(actual.momentum, LivelineMath.detectMomentum(points: reference, lookback: 20), context)
                XCTAssertEqual(actual.earliestTime, reference.first?.time, context)
                XCTAssertEqual(actual.latestTime, reference.last?.time, context)
                XCTAssertEqual(actual.sampleCount, reference.count, context)
            }

            check(.range(data: points.map {
                .init(time: $0.time, lower: $0.value - 2, upper: $0.value + 2)
            }, style: .init()), .range, .interpolatedCartesian)
            check(.bubbles(data: points.map {
                .init(time: $0.time, value: $0.value, magnitude: 7)
            }, style: .init()), .bubbles)
            check(.boxPlots(data: points.map {
                .init(time: $0.time, minimum: $0.value - 2, lowerQuartile: $0.value - 1,
                      median: $0.value, upperQuartile: $0.value + 1, maximum: $0.value + 2)
            }, style: .init()), .boxPlots)
            check(.errorBars(data: points.map {
                .init(time: $0.time, value: $0.value, lower: $0.value - 1, upper: $0.value + 2)
            }, style: .init()), .errorBars)
            check(.dumbbells(data: points.map {
                .init(time: $0.time, start: -$0.value, end: $0.value)
            }, style: .init()), .dumbbells)

            let cells = values.enumerated().map {
                LivelineHeatmapCell(time: Double($0.offset / 2), row: $0.offset % 2, value: $0.element)
            }
            check(.heatmap(data: cells, style: .init()), .heatmap, .timeline,
                  reference: cells.map { LivelinePoint(time: $0.time, value: $0.value) })

            let stacks = points.map { LivelineStackedPoint(time: $0.time, values: [$0.value, -1]) }
            for mode in LivelineStackMode.allCases {
                let primary = stacks.map {
                    LivelinePoint(time: $0.time, value: LivelineMath.stackedPrimaryValue(point: $0, mode: mode))
                }
                check(.stackedBars(data: stacks, style: .init(mode: mode)), .stackedBars, reference: primary)
                for baseline in LivelineStackBaseline.allCases {
                    check(.stackedAreas(data: stacks, style: .init(mode: mode, baseline: baseline)),
                          .stackedAreas, baseline == .centered ? .stream : .discreteCartesian, reference: primary)
                }
            }
        }
    }

    func testCenteredStackedAreaPreparationCoversTheOffsetStackAndDropsTheValueAxis() {
        let points = [
            LivelineStackedPoint(time: 1, values: [2, 3]),
            LivelineStackedPoint(time: 2, values: [4, 4]),
        ]
        let configuration = LivelineChartConfiguration()
        let zero = LivelineChartContent.stackedAreas(data: points, style: LivelineStackedAreaStyle())
        let centered = LivelineChartContent.stackedAreas(
            data: points,
            style: LivelineStackedAreaStyle(baseline: .centered)
        )

        let zeroPrepared = LivelineChartPreparer.prepare(
            for: zero,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: configuration
        )
        let centeredPrepared = LivelineChartPreparer.prepare(
            for: centered,
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: configuration
        )

        XCTAssertEqual(zeroPrepared.rangePoints.map(\.value), [0, 5, 0, 8])
        XCTAssertEqual(centeredPrepared.rangePoints.map(\.value), [-2.5, 2.5, -4, 4])
        // The padded value range still has to cover the whole offset stack.
        XCTAssertLessThanOrEqual(centeredPrepared.rangeOverride?.lowerBound ?? 0, -4)
        XCTAssertGreaterThanOrEqual(centeredPrepared.rangeOverride?.upperBound ?? 0, 4)
        // Layer magnitudes, and therefore the reported value, are untouched.
        XCTAssertEqual(centeredPrepared.primaryValue, zeroPrepared.primaryValue)

        XCTAssertTrue(zero.semantics().capabilities.usesValueAxis)
        XCTAssertFalse(centered.semantics().capabilities.usesValueAxis)
        XCTAssertFalse(centered.semantics().capabilities.usesCartesianGrid)
        XCTAssertTrue(centered.semantics().capabilities.usesTimeAxis)

        // The two baselines must not share a prepared-chart cache entry.
        XCTAssertNotEqual(
            LivelineChartPreparer.cacheKey(for: zero, hiddenSeries: [], leftEdge: 0, rightEdge: 10, config: configuration),
            LivelineChartPreparer.cacheKey(for: centered, hiddenSeries: [], leftEdge: 0, rightEdge: 10, config: configuration)
        )
    }

    func testCenteredStackedAreaRangeIsSymmetricAroundTheMidline() throws {
        func prepare(_ values: [[Double]], _ style: LivelineStackedAreaStyle) -> LivelinePreparedChart {
            LivelineChartPreparer.prepare(
                for: .stackedAreas(
                    data: values.enumerated().map {
                        LivelineStackedPoint(time: TimeInterval($0.offset + 1), values: $0.element)
                    },
                    style: style
                ),
                hiddenSeries: [],
                leftEdge: 0,
                rightEdge: 10,
                config: LivelineChartConfiguration()
            )
        }
        let values: [[Double]] = [[2, 3], [4, 4]]

        // Layers span -4...4, plus the usual 12% margin. The total of 8 is still
        // the reported value, but no layer reaches it.
        let centered = prepare(values, LivelineStackedAreaStyle(baseline: .centered))
        let centeredRange = try XCTUnwrap(centered.rangeOverride)
        XCTAssertEqual(centeredRange.lowerBound, -4.96, accuracy: 1e-9)
        XCTAssertEqual(centeredRange.upperBound, 4.96, accuracy: 1e-9)
        XCTAssertEqual(centered.primaryValue, 8)

        let zeroRange = try XCTUnwrap(prepare(values, LivelineStackedAreaStyle()).rangeOverride)
        XCTAssertEqual(zeroRange.lowerBound, -0.96, accuracy: 1e-9)
        XCTAssertEqual(zeroRange.upperBound, 8.96, accuracy: 1e-9)

        let normalized = prepare(values, LivelineStackedAreaStyle(mode: .normalized, baseline: .centered))
        let normalizedRange = try XCTUnwrap(normalized.rangeOverride)
        XCTAssertEqual(normalizedRange.lowerBound, -0.62, accuracy: 1e-9)
        XCTAssertEqual(normalizedRange.upperBound, 0.62, accuracy: 1e-9)
        XCTAssertEqual(normalized.primaryValue, 1)

        let negative = prepare([[-2, -3], [-4, -4]], LivelineStackedAreaStyle(baseline: .centered))
        let negativeRange = try XCTUnwrap(negative.rangeOverride)
        XCTAssertEqual(negativeRange.lowerBound, -4.96, accuracy: 1e-9)
        XCTAssertEqual(negativeRange.upperBound, 4.96, accuracy: 1e-9)
    }

    func testBulletPreparationUsesTheMeasureAxisAsItsValueRange() {
        let style = LivelineBulletStyle(
            measure: 72,
            target: 80,
            ranges: [LivelineBulletRange(value: 50, label: "Poor"), LivelineBulletRange(value: 100, label: "Good")]
        )
        let prepared = LivelineChartPreparer.prepare(
            for: .bullet(style: style),
            hiddenSeries: [],
            leftEdge: 0,
            rightEdge: 10,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.primaryValue, 72)
        XCTAssertEqual(prepared.rangeOverride, 0...100)
        XCTAssertTrue(prepared.hasData)
    }

    func testInterpolationNormalizesUnorderedInputAtItsSafeInterface() throws {
        let points = [
            LivelinePoint(time: 10, value: 10),
            LivelinePoint(time: 30, value: 30),
            LivelinePoint(time: 20, value: 20),
        ]

        XCTAssertEqual(try XCTUnwrap(LivelineMath.interpolate(points: points, at: 25)), 25, accuracy: 0.0001)
    }

    func testHeatmapNormalizationPreservesRowsAtSharedTimes() {
        let normalized = LivelineInputNormalizer.heatmap([
            LivelineHeatmapCell(time: 20, row: 2, value: 30),
            LivelineHeatmapCell(time: 10, row: 0, value: 10),
            LivelineHeatmapCell(time: 10, row: 1, value: 20),
            LivelineHeatmapCell(time: 10, row: 1, value: 21),
            LivelineHeatmapCell(time: 20, row: 0, value: 40),
        ])

        XCTAssertEqual(normalized.map(\.id), ["10.0-0", "10.0-1", "20.0-0", "20.0-2"])
        XCTAssertEqual(normalized.map(\.value), [10, 21, 40, 30])
    }

    func testCandleNormalizationRepairsBoundsAndWidth() {
        let content = LivelineChartContent.candle(
            data: [],
            value: .nan,
            candles: [LivelineCandle(time: 20, open: 8, high: 4, low: 12, close: 10)],
            candleWidth: -30,
            liveCandle: nil,
            lineData: [],
            lineValue: .infinity
        ).normalized()

        guard case let .candle(_, value, candles, width, _, _, lineValue) = content else {
            return XCTFail("Expected normalized candle content")
        }

        XCTAssertEqual(value, 10)
        XCTAssertEqual(width, 1)
        XCTAssertEqual(candles.first?.high, 12)
        XCTAssertEqual(candles.first?.low, 4)
        XCTAssertNil(lineValue)
    }

    func testRenderingConfigurationRejectsInvalidScalarInputs() {
        let configuration = LivelineChartConfiguration(
            window: -10,
            windows: [
                LivelineWindowOption(label: "bad", seconds: .nan),
                LivelineWindowOption(label: "zero", seconds: 0),
                LivelineWindowOption(label: "valid", seconds: 20),
                LivelineWindowOption(label: "duplicate", seconds: 20),
            ],
            lineWidth: .nan,
            degen: LivelineDegenOptions(scale: -4),
            tooltipY: .infinity,
            lerpSpeed: 4,
            snapshotElapsedTime: -.infinity,
            padding: LivelinePadding(top: -4, right: .nan)
        ).normalizedForRendering()

        XCTAssertEqual(configuration.window, 30)
        XCTAssertEqual(configuration.windows.map(\.seconds), [20])
        XCTAssertEqual(configuration.lineWidth, 2)
        XCTAssertEqual(configuration.degen?.scale, 0)
        XCTAssertEqual(configuration.tooltipY, 14)
        XCTAssertEqual(configuration.lerpSpeed, 1)
        XCTAssertNil(configuration.resolvedSnapshotElapsedTime)
        XCTAssertEqual(configuration.padding.top, 0)
        XCTAssertNil(configuration.padding.right)
    }

    func testPreparedChartUsesNormalizedWindowSlice() {
        let content = LivelineChartContent.line(
            data: (0..<100).map { LivelinePoint(time: Double($0), value: Double($0)) },
            value: 99
        ).normalized()
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: [],
            leftEdge: 40,
            rightEdge: 50,
            config: LivelineChartConfiguration()
        )

        XCTAssertEqual(prepared.primaryVisible.first?.time, 38)
        XCTAssertEqual(prepared.primaryVisible.last?.time, 50)
        XCTAssertEqual(prepared.primaryValue, 99)
        XCTAssertTrue(prepared.hasData)
    }

    func testSeriesNormalizationRemovesDuplicateIDsAndInvalidSamples() {
        let series = LivelineInputNormalizer.series([
            LivelineSeries(
                id: "alpha",
                data: [LivelinePoint(time: 2, value: 2), LivelinePoint(time: 1, value: 1)],
                value: .nan,
                color: .blue
            ),
            LivelineSeries(id: "alpha", data: [], value: 4, color: .red),
            LivelineSeries(id: "", data: [], value: 0, color: .green),
        ])

        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series[0].data.map(\.time), [1, 2])
        XCTAssertEqual(series[0].value, 2)
    }

    func testMutableStylesResolveNonFiniteScalarsAtTheRenderingBoundary() {
        var bar = LivelineBarStyle()
        bar.baseline = .nan
        bar.widthRatio = .nan
        bar.cornerRadius = .infinity
        XCTAssertEqual(bar.resolvedBaseline, 0)
        XCTAssertEqual(bar.resolvedWidthRatio, LivelineBarStyle().widthRatio)
        XCTAssertEqual(bar.resolvedCornerRadius, 2)

        var radar = LivelineRadarStyle()
        radar.range = (-Double.infinity)...Double.infinity
        radar.fillOpacity = .nan
        XCTAssertEqual(radar.resolvedRange, 0...1)
        XCTAssertEqual(radar.resolvedFillOpacity, 0.18)

        var gauge = LivelineGaugeStyle()
        gauge.sweepDegrees = .nan
        gauge.lineWidth = .nan
        gauge.target = .nan
        XCTAssertEqual(gauge.resolvedSweepDegrees, 240)
        XCTAssertEqual(gauge.resolvedLineWidth, 18)
        XCTAssertNil(gauge.resolvedTarget)
    }

    func testGaugeRangeAndTimelineOrderAreNormalized() {
        let gauge = LivelineChartContent.gauge(
            value: .nan,
            range: (-Double.infinity)...Double.infinity,
            style: LivelineGaugeStyle()
        ).normalized()
        guard case let .gauge(value, range, _) = gauge else {
            return XCTFail("Expected gauge content")
        }
        XCTAssertEqual(value, 0)
        XCTAssertEqual(range, 0...1)

        let timeline = LivelineChartContent.timeline(
            data: [
                LivelineTimelineItem(id: "late", label: "Late", start: 8, end: 9, lane: 0),
                LivelineTimelineItem(id: "early", label: "Early", start: 2, end: 4, lane: 0),
                LivelineTimelineItem(id: "late", label: "Duplicate", start: 1, end: 2, lane: 1),
            ],
            style: LivelineTimelineStyle()
        ).normalized()
        guard case let .timeline(items, _) = timeline else {
            return XCTFail("Expected timeline content")
        }
        XCTAssertEqual(items.map(\.id), ["late", "early"])
        XCTAssertEqual(items.map(\.start), [1, 2])
    }

    func testExtremeFiniteInputsCannotOverflowRenderingGeometry() {
        let points = LivelineInputNormalizer.points([
            LivelinePoint(time: -.greatestFiniteMagnitude, value: -.greatestFiniteMagnitude),
            LivelinePoint(time: .greatestFiniteMagnitude, value: .greatestFiniteMagnitude),
        ])
        XCTAssertEqual(points.map(\.time), [
            -LivelineScalar.maximumTimeMagnitude,
            LivelineScalar.maximumTimeMagnitude,
        ])
        XCTAssertEqual(points.map(\.value), [
            -LivelineScalar.maximumValueMagnitude,
            LivelineScalar.maximumValueMagnitude,
        ])

        let range = LivelineMath.computeRange(
            points: points,
            currentValue: .greatestFiniteMagnitude,
            referenceValue: -.greatestFiniteMagnitude,
            exaggerate: false
        )
        XCTAssertTrue(range.lowerBound.isFinite)
        XCTAssertTrue(range.upperBound.isFinite)
        XCTAssertLessThan(range.lowerBound, range.upperBound)

        let configuration = LivelineChartConfiguration(
            window: .greatestFiniteMagnitude,
            windows: [LivelineWindowOption(label: "huge", seconds: .greatestFiniteMagnitude)],
            lineWidth: .greatestFiniteMagnitude,
            tooltipY: .greatestFiniteMagnitude,
            orderbook: LivelineOrderbookData(
                bids: [LivelineOrderbookLevel(price: .greatestFiniteMagnitude, size: .greatestFiniteMagnitude)],
                asks: []
            ),
            referenceLine: LivelineReferenceLine(value: .greatestFiniteMagnitude),
            activePoint: LivelineActivePoint(
                time: .greatestFiniteMagnitude,
                value: -.greatestFiniteMagnitude
            ),
            padding: LivelinePadding(top: .greatestFiniteMagnitude)
        ).normalizedForRendering()
        XCTAssertEqual(configuration.window, LivelineScalar.maximumTimeMagnitude)
        XCTAssertEqual(configuration.windows.first?.seconds, LivelineScalar.maximumTimeMagnitude)
        XCTAssertEqual(configuration.lineWidth, LivelineScalar.maximumDrawingMagnitude)
        XCTAssertEqual(configuration.tooltipY, LivelineScalar.maximumDrawingMagnitude)
        XCTAssertEqual(configuration.padding.top, LivelineScalar.maximumDrawingMagnitude)
        XCTAssertEqual(configuration.referenceLine?.value, LivelineScalar.maximumValueMagnitude)
        XCTAssertEqual(configuration.activePoint?.time, LivelineScalar.maximumTimeMagnitude)
        XCTAssertEqual(configuration.orderbook?.bids.first?.size, LivelineScalar.maximumValueMagnitude)

        let timeline = LivelineInputNormalizer.timeline([
            LivelineTimelineItem(id: "extreme", label: "Extreme", start: 0, end: 1, lane: .max),
        ])
        let heatmap = LivelineInputNormalizer.heatmap([
            LivelineHeatmapCell(time: 0, row: .max, value: 1),
        ])
        XCTAssertEqual(timeline.first?.lane, LivelineScalar.maximumDiscreteIndex)
        XCTAssertEqual(heatmap.first?.row, LivelineScalar.maximumDiscreteIndex)

        var gauge = LivelineGaugeStyle()
        gauge.startAngleDegrees = .greatestFiniteMagnitude
        XCTAssertTrue(gauge.resolvedStartAngleDegrees.isFinite)
        XCTAssertLessThan(abs(gauge.resolvedStartAngleDegrees), 360)
    }

    func testFingerprintSeparatesContentThatFlattensToTheSameLists() {
        // The same labels and values, with the child under a different parent:
        // VoiceOver reads the cells in a different order.
        let childUnderB = LivelineChartContent.treemap(
            nodes: [
                LivelineTreemapNode(label: "A", value: 5),
                LivelineTreemapNode(label: "B", children: [LivelineTreemapNode(label: "x", value: 5)]),
            ],
            style: LivelineTreemapStyle()
        )
        let childUnderA = LivelineChartContent.treemap(
            nodes: [
                LivelineTreemapNode(label: "A", children: [LivelineTreemapNode(label: "x", value: 5)]),
                LivelineTreemapNode(label: "B", value: 5),
            ],
            style: LivelineTreemapStyle()
        )
        XCTAssertNotEqual(childUnderB.fingerprint, childUnderA.fingerprint)

        let sunburstUnderB = LivelineChartContent.sunburst(
            nodes: [
                LivelineSunburstNode(label: "A", value: 5),
                LivelineSunburstNode(label: "B", children: [LivelineSunburstNode(label: "x", value: 5)]),
            ],
            style: LivelineSunburstStyle()
        )
        let sunburstUnderA = LivelineChartContent.sunburst(
            nodes: [
                LivelineSunburstNode(label: "A", children: [LivelineSunburstNode(label: "x", value: 5)]),
                LivelineSunburstNode(label: "B", value: 5),
            ],
            style: LivelineSunburstStyle()
        )
        XCTAssertNotEqual(sunburstUnderB.fingerprint, sunburstUnderA.fingerprint)

        // Node ids name the accessibility entries.
        XCTAssertNotEqual(
            LivelineChartContent.treemap(nodes: [LivelineTreemapNode(id: "one", label: "A", value: 1)], style: LivelineTreemapStyle()).fingerprint,
            LivelineChartContent.treemap(nodes: [LivelineTreemapNode(id: "two", label: "A", value: 1)], style: LivelineTreemapStyle()).fingerprint
        )

        // A missing label falls back to the id; an empty one is shown as is.
        let points = [LivelinePoint(time: 1, value: 1), LivelinePoint(time: 2, value: 2)]
        XCTAssertNotEqual(
            LivelineChartContent.series([LivelineSeries(id: "s", data: points, value: 2, color: .blue)]).fingerprint,
            LivelineChartContent.series([LivelineSeries(id: "s", data: points, value: 2, color: .blue, label: "")]).fingerprint
        )
        XCTAssertNotEqual(
            LivelineChartContent.bullet(style: LivelineBulletStyle(measure: 5, ranges: [LivelineBulletRange(value: 10)])).fingerprint,
            LivelineChartContent.bullet(style: LivelineBulletStyle(measure: 5, ranges: [LivelineBulletRange(value: 10, label: "")])).fingerprint
        )
    }

    func testTreemapPreparationReusesEqualCopiesAndInvalidatesOnReparenting() {
        let state = LivelineRenderState()
        let configuration = LivelineChartConfiguration()
        func prepare(_ nodes: [LivelineTreemapNode], showsValues: Bool = true) -> [LivelinePoint] {
            LivelineChartPreparer.prepare(
                for: .treemap(nodes: nodes, style: .init(showsValues: showsValues)),
                hiddenSeries: [],
                leftEdge: 0,
                rightEdge: 10,
                config: configuration,
                state: state
            ).rangePoints
        }
        var nodes = [
            LivelineTreemapNode(label: "A", children: [.init(label: "x", value: 2), .init(label: "y", value: 3)]),
            LivelineTreemapNode(label: "B", children: [.init(label: "z", value: 4)]),
        ]
        let first = prepare(nodes)
        XCTAssertEqual(first.map(\.value), [5, 4])
        XCTAssertTrue(prepare(nodes).livelineSharesStorage(with: first))
        let copy = nodes.map { LivelineTreemapNode(label: $0.label, children: $0.children.map { $0 }) }
        XCTAssertTrue(prepare(copy).livelineSharesStorage(with: first))

        let moved = nodes[0].children.removeLast()
        nodes[1].children.insert(moved, at: 0)
        let updated = prepare(nodes)
        XCTAssertEqual(updated.map(\.value), [2, 7])
        XCTAssertFalse(prepare(nodes, showsValues: false).livelineSharesStorage(with: updated))
    }

    func testSunburstKeyRetainsNestedValuesAndDistinguishesEqualTotals() {
        let configuration = LivelineChartConfiguration()
        func key(_ nodes: [LivelineSunburstNode], showsValues: Bool = false) -> LivelineAccessibilityModelKey {
            let content = LivelineChartContent.sunburst(nodes: nodes, style: .init(showsValues: showsValues))
            return .make(
                content: content,
                semantics: content.semantics(),
                configuration: configuration,
                hiddenSeries: [],
                includeEntries: true
            )
        }
        func makeNodes() -> [LivelineSunburstNode] {
            [.init(label: "A", children: [
                .init(label: "x", children: [.init(label: "folded", value: 2)]),
                .init(label: "y", children: [.init(label: "folded", value: 3)]),
            ])]
        }

        var nodes = makeNodes()
        let first = key(nodes)
        XCTAssertEqual(first, key(makeNodes()))
        XCTAssertNotEqual(first, key(nodes, showsValues: true))

        // Only the saved key still holds the old buffers after these edits.
        let roots = nodes.livelineStorageIdentity
        let children = nodes[0].children.livelineStorageIdentity
        nodes[0].children[0].children[0].value += 1
        nodes[0].children[1].children[0].value -= 1
        XCTAssertNotEqual(roots, nodes.livelineStorageIdentity)
        XCTAssertNotEqual(children, nodes[0].children.livelineStorageIdentity)
        let redistributed = key(nodes)
        XCTAssertEqual(first.currentValue, redistributed.currentValue)
        XCTAssertNotEqual(first, redistributed)

        nodes[0].children[1].label = "Renamed"
        let renamed = key(nodes)
        XCTAssertNotEqual(redistributed, renamed)
        nodes[0].children[1].id = "new-id"
        XCTAssertNotEqual(renamed, key(nodes))
    }

    func testCategoryContentRebuiltWithTheSameCountIsNotServedFromTheCache() {
        let state = LivelineRenderState()
        let configuration = LivelineChartConfiguration()
        func prepared(_ values: [Double]) -> LivelinePreparedChart {
            LivelineChartPreparer.prepare(
                for: .donut(
                    data: values.enumerated().map { LivelineCategoryValue(id: "\($0.offset)", label: "\($0.offset)", value: $0.element) },
                    style: LivelineDonutStyle()
                ),
                hiddenSeries: [],
                leftEdge: 0,
                rightEdge: 10,
                config: configuration,
                state: state
            )
        }
        XCTAssertEqual(prepared([1, 2, 3]).primaryValue, 6)
        XCTAssertEqual(prepared([4, 2, 3]).primaryValue, 9)
        XCTAssertEqual(prepared([4, 2, 3]).primaryValue, 9)
    }

    /// 1,000 at t=0, then 10 at t=100 and t=200: from t=90 a straight line has 109 left to show.
    private let drop = [
        LivelinePoint(time: 0, value: 1_000), LivelinePoint(time: 100, value: 10), LivelinePoint(time: 200, value: 10),
    ]

    private func fitted(
        _ content: LivelineChartContent, _ leftEdge: TimeInterval, _ rightEdge: TimeInterval, state: LivelineRenderState? = nil
    ) -> ClosedRange<Double> {
        let configuration = LivelineChartConfiguration()
        let prepared = LivelineChartPreparer.prepare(
            for: content.normalized(), hiddenSeries: [], leftEdge: leftEdge, rightEdge: rightEdge,
            config: configuration, includesLiveValue: false, state: state
        )
        return LivelineRenderer.valueRange(
            renderData: prepared, smoothValue: 10, includesLiveValue: false,
            visibleTimeRange: leftEdge...rightEdge, config: configuration
        )
    }

    /// The range a chart fits to these values, margin included.
    private func range(of values: Double...) -> ClosedRange<Double> {
        LivelineMath.computeRange(
            points: values.map { LivelinePoint(time: 0, value: $0) }, currentValue: 0, includesCurrentValue: false,
            referenceValue: nil, exaggerate: false
        )
    }

    private func assertEqual(
        _ lhs: ClosedRange<Double>, _ rhs: ClosedRange<Double>, _ message: String = "", file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(lhs.lowerBound, rhs.lowerBound, accuracy: 1e-6, message, file: file, line: line)
        XCTAssertEqual(lhs.upperBound, rhs.upperBound, accuracy: 1e-6, message, file: file, line: line)
    }

    func testTheAxisFitsWhatEntersThePlotButNotTheSampleItComesFrom() {
        let contents: [(String, LivelineChartContent)] = [
            ("line", .line(data: drop, value: 10)),
            ("series", .series([LivelineSeries(id: "a", data: drop, value: 10, color: .blue)])),
            ("range", .range(data: drop.map { .init(time: $0.time, lower: $0.value, upper: $0.value) }, style: .init())),
        ]
        for (name, content) in contents {
            assertEqual(fitted(content, 90, 210), range(of: 10, 109), name)
            // Between two samples it fits both edges, and nothing else.
            assertEqual(fitted(content, 80, 90), range(of: 208, 109), name)
        }
        let areas = LivelineChartContent.stackedAreas(data: drop.map { .init(time: $0.time, values: [$0.value]) }, style: .init())
        assertEqual(fitted(areas, 90, 210), range(of: 0, 109))
        assertEqual(fitted(areas, 80, 90), range(of: 0, 208))
        let centered = LivelineChartContent.stackedAreas(
            data: drop.map { .init(time: $0.time, values: [$0.value]) }, style: .init(baseline: .centered)
        )
        assertEqual(fitted(centered, 90, 210), range(of: -54.5, 54.5))
    }

    func testTheAxisFitsTheCurveALineEntersThePlotOn() {
        func contents(_ data: [LivelinePoint], value: Double) -> [LivelineChartContent] {
            [.line(data: data, value: value), .series([LivelineSeries(id: "a", data: data, value: value, color: .blue)])]
        }
        // The steep climb after t=100 bends the line well below the straight way there, 90 at t=90.
        let climb = [
            LivelinePoint(time: 0, value: 0), LivelinePoint(time: 100, value: 100), LivelinePoint(time: 200, value: 1_000),
        ]
        for content in contents(climb, value: 1_000) {
            let range = fitted(content, 90, 100)
            XCTAssertLessThan(range.lowerBound, 73.9)
            XCTAssertGreaterThan(range.lowerBound, 60, "the sample before the plot was fitted")
            XCTAssertGreaterThan(range.upperBound, 100)
            XCTAssertLessThan(range.upperBound, 110, "the sample after the plot was fitted")
        }

        // Both samples at the start are within the 2 s a line always reads back, so
        // the climb between them bends the line above the straight way to t=40.
        let burst = [
            LivelinePoint(time: 1, value: 0), LivelinePoint(time: 2, value: 100), LivelinePoint(time: 40, value: 200),
        ]
        for content in contents(burst, value: 200) {
            let range = fitted(content, 3, 13)
            XCTAssertGreaterThan(range.upperBound, 163)
            XCTAssertLessThan(range.upperBound, 200, "the sample after the plot was fitted")
        }
    }

    func testTheStepAxisFitsTheLevelHeldAtTheLeftEdge() {
        func steps(_ position: LivelineStepPosition) -> LivelineChartContent {
            .steps(data: drop, value: 10, style: .init(position: position))
        }
        // The level changes at t=100, halfway there, or at once.
        assertEqual(fitted(steps(.trailing), 90, 210), range(of: 10, 1_000))
        assertEqual(fitted(steps(.center), 90, 210), range(of: 10))
        assertEqual(fitted(steps(.center), 40, 210), range(of: 10, 1_000))
        assertEqual(fitted(steps(.leading), 90, 210), range(of: 10))
        assertEqual(fitted(steps(.trailing), 40, 60), range(of: 1_000))
        assertEqual(fitted(steps(.center), 40, 60), range(of: 10, 1_000))
        assertEqual(fitted(steps(.leading), 40, 60), range(of: 10))

        // The same data and window, so only the position can tell the cached charts apart.
        let state = LivelineRenderState()
        assertEqual(fitted(steps(.trailing), 90, 210, state: state), range(of: 10, 1_000))
        assertEqual(fitted(steps(.leading), 90, 210, state: state), range(of: 10))
    }

    func testAxisFitsASeriesWithOneSampleInViewWithoutMakingItPrimary() {
        let flat = stride(from: 0.0, through: 200, by: 10).map { LivelinePoint(time: $0, value: 50) }
        let content = LivelineChartContent.series([
            LivelineSeries(id: "sparse", data: drop, value: 7, color: .blue),
            LivelineSeries(id: "frequent", data: flat, value: 50, color: .red),
        ])
        // Only the sparse series' sample at 100 is in view.
        assertEqual(fitted(content, 90, 150), range(of: 10, 109))
        let prepared = LivelineChartPreparer.prepare(
            for: content, hiddenSeries: [], leftEdge: 90, rightEdge: 150, config: LivelineChartConfiguration()
        )
        XCTAssertEqual(prepared.primaryValue, 50)
        XCTAssertEqual(prepared.primaryVisible.map(\.time), [90, 100, 110, 120, 130, 140, 150])
        assertEqual(
            LivelineRenderer.valueRange(
                renderData: LivelineChartPreparer.prepare(
                    for: content, hiddenSeries: ["sparse"], leftEdge: 90, rightEdge: 150,
                    config: LivelineChartConfiguration(), includesLiveValue: false
                ),
                smoothValue: 50, includesLiveValue: false, visibleTimeRange: 90...150, config: LivelineChartConfiguration()
            ),
            range(of: 50), "a hidden series is left out"
        )
    }

    func testAxisFitsASeriesWhoseFirstSampleIsTheOnlyOneInView() {
        let content = LivelineChartContent.series([LivelineSeries(id: "a", data: drop, value: 10, color: .blue)])
        for leftEdge in [0.0, -20] {
            assertEqual(fitted(content, leftEdge, 40), range(of: 1_000), "from \(leftEdge)")
        }
        // Nothing is drawn before the first sample, even when the cached chart reaches a little past the edge.
        let flat = stride(from: -195.0, through: 195, by: 10).map { LivelinePoint(time: $0, value: 50) }
        let mixed = LivelineChartContent.series([
            LivelineSeries(id: "frequent", data: flat, value: 50, color: .red),
            LivelineSeries(id: "a", data: drop, value: 10, color: .blue),
        ])
        let state = LivelineRenderState()
        assertEqual(fitted(mixed, -100.005, -0.005, state: state), range(of: 50))
        assertEqual(
            fitted(mixed, -99.995, 0.005, state: state),
            range(of: 50).lowerBound...range(of: 1_000).upperBound
        )
    }

    func testAFlatLineKeepsTheMarginOfAFlatAxis() {
        func contents(_ values: [Double]) -> [(String, LivelineChartContent)] {
            let data = values.enumerated().map { LivelinePoint(time: Double($0.offset) * 100, value: $0.element) }
            return [
                ("line", .line(data: data, value: values[0])),
                ("series", .series([LivelineSeries(id: "a", data: data, value: values[0], color: .blue)])),
                ("range", .range(data: data.map { .init(time: $0.time, lower: $0.value, upper: $0.value) }, style: .init())),
            ]
        }
        // An edge value a rounding error off the samples would shrink the axis to that error.
        for value in [50, 0.1, 1.7, 63_412.37] {
            for (name, content) in contents([value, value, value]) {
                for leftEdge in stride(from: 1.0, to: 100, by: 7) {
                    assertEqual(fitted(content, leftEdge, 210), range(of: value), "\(name) at \(value) from \(leftEdge)")
                    assertEqual(fitted(content, leftEdge, leftEdge + 0.5), range(of: value), "\(name) at \(value) across \(leftEdge)")
                }
            }
        }
        // The line comes in on a sample at the edge itself, so it is flat from there on.
        for (name, content) in contents([0.4, 0.1, 0.1]) {
            assertEqual(fitted(content, 100, 210), range(of: 0.1), name)
        }
    }

    func testTheAxisOfFrequentSamplesFitsTheSamplesAlone() {
        // Two samples sit just before the edge, falling fast enough to overshoot if the line were extended.
        let data = [100.0, 60, 50, 52, 51].enumerated().map { LivelinePoint(time: 98.5 + Double($0.offset), value: $0.element) }
        for content in [
            .line(data: data, value: 51), .series([LivelineSeries(id: "a", data: data, value: 51, color: .blue)]),
        ] as [LivelineChartContent] {
            assertEqual(fitted(content, 100, 110), range(of: 50, 100))
        }
    }

    func testCarriedInSamplesKeepThePreparedChartCached() {
        let contents: [LivelineChartContent] = [
            .line(data: drop, value: 10),
            .series([LivelineSeries(id: "a", data: drop, value: 10, color: .blue)]),
            .steps(data: drop, value: 10, style: .init()),
            .range(data: drop.map { .init(time: $0.time, lower: $0.value, upper: $0.value) }, style: .init()),
            .stackedAreas(data: drop.map { .init(time: $0.time, values: [$0.value]) }, style: .init()),
        ]
        for content in contents {
            // Windows a fraction of a pixel apart, with samples in view and with none.
            for (left, right, step) in [(50.05, 210.05, 0.01), (50.005, 90.005, 0.005)] {
                let state = LivelineRenderState()
                let charts = [0, step].map { offset in
                    LivelineChartPreparer.prepare(
                        for: content, hiddenSeries: [], leftEdge: left + offset, rightEdge: right + offset,
                        config: LivelineChartConfiguration(), includesLiveValue: false, state: state
                    )
                }
                let name = "\(content.fingerprint.kind) up to \(right)"
                XCTAssertTrue(charts[0].hasData, name)
                XCTAssertTrue(charts[0].rangePointsFit(leftEdge: left + step, rightEdge: right + step), name)
                XCTAssertTrue(charts[1].primaryVisible.livelineSharesStorage(with: charts[0].primaryVisible), name)
            }
        }
    }
}
