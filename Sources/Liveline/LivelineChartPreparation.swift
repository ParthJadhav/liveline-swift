import Foundation

struct LivelinePreparedChart {
    let primaryVisible: [LivelinePoint]
    /// The samples hover interpolates between. On a line that is `primaryVisible`
    /// plus whatever carries it over the edges, which hover reads but never selects.
    let hoverPoints: [LivelinePoint]
    let rangePoints: [LivelinePoint]
    let rangeOverride: ClosedRange<Double>?
    let primaryValue: Double
    let hasData: Bool
    /// Min and max of `rangePoints`, the lone samples and the edge values,
    /// scanned once when the chart is prepared so each frame's value-range
    /// computation skips the O(visible) pass. Empty range points leave the
    /// infinities, which the range computation already treats as "no data".
    let rangePointsMinimum: Double
    let rangePointsMaximum: Double
    /// Time bounds are cached alongside the value bounds so a chart prepared
    /// for a snapped, outward-rounded bucket can be checked against the exact
    /// caller window in O(1). This prevents a not-yet-visible outlier (or a
    /// just-expired point) from changing the current range on a cache hit.
    /// Edge values stay out of them: they come from samples outside the window.
    let rangePointsEarliestTime: TimeInterval
    let rangePointsLatestTime: TimeInterval
    /// The value the marks stand on when none of them goes below it. The value
    /// range then starts there, without a margin.
    let restingBaseline: Double?

    init(
        primaryVisible: [LivelinePoint],
        hoverPoints: [LivelinePoint]? = nil,
        rangePoints: [LivelinePoint],
        loneSamples: [LivelinePoint] = [],
        edgeValues: [LivelinePoint] = [],
        rangeOverride: ClosedRange<Double>?,
        primaryValue: Double,
        restingBaseline: Double? = nil
    ) {
        var minimum = Double.infinity
        var maximum = -Double.infinity
        var earliestTime = Double.infinity
        var latestTime = -Double.infinity
        for point in [rangePoints, loneSamples].joined() {
            minimum = Swift.min(minimum, point.value)
            maximum = Swift.max(maximum, point.value)
            earliestTime = Swift.min(earliestTime, point.time)
            latestTime = Swift.max(latestTime, point.time)
        }
        for edge in edgeValues {
            minimum = Swift.min(minimum, edge.value)
            maximum = Swift.max(maximum, edge.value)
        }

        self.primaryVisible = primaryVisible
        self.hoverPoints = hoverPoints ?? primaryVisible
        self.rangePoints = rangePoints
        self.rangeOverride = rangeOverride
        self.primaryValue = primaryValue
        self.hasData = !rangePoints.isEmpty || !loneSamples.isEmpty || !edgeValues.isEmpty
        self.rangePointsMinimum = minimum
        self.rangePointsMaximum = maximum
        self.rangePointsEarliestTime = earliestTime
        self.rangePointsLatestTime = latestTime
        self.restingBaseline = restingBaseline
    }

    func rangePointsFit(leftEdge: TimeInterval, rightEdge: TimeInterval) -> Bool {
        // Without points the bounds are infinite, and any window fits.
        rangePointsEarliestTime >= leftEdge - 2 && rangePointsLatestTime <= rightEdge
    }
}

struct LivelinePreparedChartKey: Equatable {
    var content: LivelineContentFingerprint
    var ignoresWindow: Bool { LivelineChartPreparer.ignoresWindow(content.kind) }
    var hiddenSeries: Set<String>
    var leftEdge: TimeInterval
    var rightEdge: TimeInterval
    var referenceValue: Double?
    var exaggerate: Bool
    /// The live edge can leave a frozen window without either edge moving.
    var includesLiveValue: Bool
}

enum LivelineChartPreparer {
    static func prepare(
        for content: LivelineChartContent,
        hiddenSeries: Set<String>,
        leftEdge: TimeInterval,
        rightEdge: TimeInterval,
        config: LivelineChartConfiguration,
        includesLiveValue: Bool = true,
        state: LivelineRenderState? = nil
    ) -> LivelinePreparedChart {
        func prepareWindow(_ left: TimeInterval, _ right: TimeInterval) -> LivelinePreparedChart {
            build(
                for: content,
                hiddenSeries: hiddenSeries,
                leftEdge: left,
                rightEdge: right,
                config: config,
                includesLiveValue: includesLiveValue,
                state: state
            )
        }

        guard let cache = state, let key = cacheKey(
            for: content,
            hiddenSeries: hiddenSeries,
            leftEdge: leftEdge,
            rightEdge: rightEdge,
            config: config,
            includesLiveValue: includesLiveValue
        ) else {
            return prepareWindow(leftEdge, rightEdge)
        }

        func exactLine(replacing times: ClosedRange<TimeInterval>) -> LivelinePreparedChart {
            cache.exactLine(in: leftEdge...rightEdge, replacing: times, for: key, retaining: content) {
                prepareWindow(leftEdge, rightEdge)
            }
        }

        let sampleStart = leftEdge - LivelineRenderer.sampleLookbehind
        if let times = cache.replacedLineBucket(for: key),
           times.lowerBound < sampleStart || times.upperBound > rightEdge {
            return exactLine(replacing: times)
        }

        let bucket: LivelinePreparedChart
        if let cached = cache.preparedChart(for: key) {
            bucket = cached
        } else {
            // Build against the outward-rounded bounds so a later window in
            // this bucket cannot miss a sample just beyond the first right edge.
            bucket = prepareWindow(key.leftEdge, key.rightEdge)
            cache.storePreparedChart(bucket, for: key, retaining: content)
        }
        if key.ignoresWindow || (key.leftEdge == leftEdge && key.rightEdge == rightEdge)
            || bucket.rangePointsFit(leftEdge: leftEdge, rightEdge: rightEdge) {
            return bucket
        }

        // Sliding a window of this width cannot include samples that spill
        // past both edges. Preserve a bucket that only spills past one edge.
        if case .line = content, bucket.rangePointsLatestTime > rightEdge,
           bucket.rangePointsEarliestTime < sampleStart {
            return exactLine(replacing: bucket.rangePointsEarliestTime...bucket.rangePointsLatestTime)
        }
        return prepareWindow(leftEdge, rightEdge)
    }

    private static func build(
        for content: LivelineChartContent,
        hiddenSeries: Set<String>,
        leftEdge: TimeInterval,
        rightEdge: TimeInterval,
        config: LivelineChartConfiguration,
        includesLiveValue: Bool,
        state: LivelineRenderState?
    ) -> LivelinePreparedChart {
        let sampleRange = LivelineRenderer.sampleRange(leftEdge: leftEdge, rightEdge: rightEdge)
        switch content {
        case let .line(data, value):
            let liveValue = includesLiveValue ? value : nil
            let line = data.livelineLine(across: leftEdge...rightEdge, liveValue: liveValue)
            let edges = lineEdges(line, of: data, liveValue: liveValue, leftEdge: leftEdge, rightEdge: rightEdge)
            let (visible, source) = window(data, range: sampleRange, edgeValues: edges)
            return LivelinePreparedChart(
                primaryVisible: visible,
                hoverPoints: line.isEmpty ? visible : line,
                rangePoints: source,
                edgeValues: edges,
                rangeOverride: nil,
                primaryValue: value
            )

        case let .bars(data, style):
            let (visible, source) = window(data, range: sampleRange)
            let range = LivelineMath.barRangePoints(points: source, baseline: style.resolvedBaseline)
            let primaryValue = data.last?.value ?? style.resolvedBaseline
            return LivelinePreparedChart(
                primaryVisible: visible,
                rangePoints: range,
                rangeOverride: nil,
                primaryValue: primaryValue,
                restingBaseline: restingBaseline(style.resolvedBaseline, bounds: range, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config)
            )

        case let .range(data, _):
            let connected = data.livelineConnected(across: leftEdge...rightEdge)
            let edges = edgeValues(connected, leftEdge: leftEdge, rightEdge: rightEdge) { before, after, progress in
                [
                    mix(min(before.lower, before.upper), min(after.lower, after.upper), progress),
                    mix(max(before.lower, before.upper), max(after.lower, after.upper), progress),
                ]
            }
            let (visible, source) = window(data, range: sampleRange)
            let midpoint = source.map { LivelinePoint(time: $0.time, value: $0.midpoint) }
            let fitsEdgesOnly = visible.isEmpty && !edges.isEmpty
            let bounds = source.flatMap { point in
                [
                    LivelinePoint(time: point.time, value: min(point.lower, point.upper)),
                    LivelinePoint(time: point.time, value: max(point.lower, point.upper)),
                ]
            }
            let primaryValue = data.last?.midpoint ?? 0
            return LivelinePreparedChart(
                primaryVisible: midpoint,
                hoverPoints: connected.isEmpty ? midpoint : connected.map { LivelinePoint(time: $0.time, value: $0.midpoint) },
                rangePoints: fitsEdgesOnly ? [] : midpoint,
                edgeValues: edges,
                rangeOverride: rangeOverride(bounds: (fitsEdgesOnly ? [] : bounds) + edges, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config),
                primaryValue: primaryValue
            )

        case let .scatter(data, value, _):
            let (visible, source) = window(data, range: sampleRange)
            return LivelinePreparedChart(
                primaryVisible: visible,
                rangePoints: source,
                rangeOverride: nil,
                primaryValue: value
            )

        case let .steps(data, value, style):
            let connected = data.livelineConnected(across: leftEdge...rightEdge)
            let edges = edgeValues(connected, leftEdge: leftEdge, rightEdge: rightEdge) { before, after, progress in
                // The level a step holds between two samples, not a point on the way.
                switch style.position {
                case .leading: [after.value]
                case .center: [progress < 0.5 ? before.value : after.value]
                case .trailing: [before.value]
                }
            }
            let (visible, source) = window(data, range: sampleRange, edgeValues: edges)
            return LivelinePreparedChart(
                primaryVisible: visible,
                rangePoints: source,
                edgeValues: edges,
                rangeOverride: nil,
                primaryValue: value
            )

        case let .lollipops(data, style):
            let (visible, source) = window(data, range: sampleRange)
            let primaryValue = data.last?.value ?? style.resolvedBaseline
            let bounds = LivelineMath.barRangePoints(points: source, baseline: style.resolvedBaseline)
            return LivelinePreparedChart(
                primaryVisible: visible,
                rangePoints: source,
                rangeOverride: rangeOverride(bounds: bounds, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config),
                primaryValue: primaryValue,
                restingBaseline: restingBaseline(style.resolvedBaseline, bounds: bounds, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config)
            )

        case let .bubbles(data, _):
            let (visible, source) = window(data, range: sampleRange)
            let visiblePoints = visible.map { LivelinePoint(time: $0.time, value: $0.value) }
            let rangePoints = source.map { LivelinePoint(time: $0.time, value: $0.value) }
            return LivelinePreparedChart(
                primaryVisible: visiblePoints,
                rangePoints: rangePoints,
                rangeOverride: nil,
                primaryValue: data.last?.value ?? 0
            )

        case let .boxPlots(data, _):
            let (visible, source) = window(data, range: sampleRange)
            let medians = source.map { LivelinePoint(time: $0.time, value: $0.median) }
            let bounds = source.flatMap { point in
                [
                    LivelinePoint(time: point.time, value: point.minimum),
                    LivelinePoint(time: point.time, value: point.maximum),
                ]
            }
            let primaryValue = data.last?.median ?? 0
            return LivelinePreparedChart(
                primaryVisible: visible.map { LivelinePoint(time: $0.time, value: $0.median) },
                rangePoints: medians,
                rangeOverride: rangeOverride(bounds: bounds, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config),
                primaryValue: primaryValue
            )

        case let .waterfall(data, style):
            let segments = LivelineMath.waterfallSegments(
                points: data,
                initialValue: style.resolvedInitialValue,
                state: state
            )
            let (visible, source) = window(segments, range: sampleRange)
            let endpointPoints = source.map { LivelinePoint(time: $0.time, value: $0.end) }
            let bounds = source.flatMap { segment in
                [
                    LivelinePoint(time: segment.time, value: segment.start),
                    LivelinePoint(time: segment.time, value: segment.end),
                ]
            }
            let primaryValue = segments.last?.end ?? style.resolvedInitialValue
            return LivelinePreparedChart(
                primaryVisible: visible.map { LivelinePoint(time: $0.time, value: $0.end) },
                rangePoints: endpointPoints,
                rangeOverride: rangeOverride(bounds: bounds, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config),
                primaryValue: primaryValue
            )

        case let .errorBars(data, _):
            let (visible, source) = window(data, range: sampleRange)
            let values = source.map { LivelinePoint(time: $0.time, value: $0.value) }
            let bounds = source.flatMap {
                [
                    LivelinePoint(time: $0.time, value: $0.lower),
                    LivelinePoint(time: $0.time, value: $0.upper),
                ]
            }
            let primaryValue = data.last?.value ?? 0
            return LivelinePreparedChart(
                primaryVisible: visible.map { LivelinePoint(time: $0.time, value: $0.value) },
                rangePoints: values,
                rangeOverride: rangeOverride(bounds: bounds, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config),
                primaryValue: primaryValue
            )

        case let .dumbbells(data, _):
            let (visible, source) = window(data, range: sampleRange)
            let endpoints = source.flatMap {
                [
                    LivelinePoint(time: $0.time, value: $0.start),
                    LivelinePoint(time: $0.time, value: $0.end),
                ]
            }
            let primaryValue = data.last?.end ?? 0
            return LivelinePreparedChart(
                primaryVisible: visible.map { LivelinePoint(time: $0.time, value: $0.end) },
                rangePoints: source.map { LivelinePoint(time: $0.time, value: $0.end) },
                rangeOverride: rangeOverride(bounds: endpoints, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config),
                primaryValue: primaryValue
            )

        case let .stackedBars(data, style):
            let (visible, source) = window(data, range: sampleRange)
            let rangePoints = LivelineMath.stackedRangePoints(points: source, mode: style.mode)
            let primaryValue = LivelineMath.stackedPrimaryValue(point: data.last, mode: style.mode)
            return LivelinePreparedChart(
                primaryVisible: visible.map {
                    LivelinePoint(time: $0.time, value: LivelineMath.stackedPrimaryValue(point: $0, mode: style.mode))
                },
                rangePoints: rangePoints,
                rangeOverride: rangeOverride(bounds: rangePoints, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config),
                primaryValue: primaryValue,
                restingBaseline: restingBaseline(0, bounds: rangePoints, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config)
            )

        case let .stackedAreas(data, style):
            let connected = data.livelineConnected(across: leftEdge...rightEdge)
            let edges = edgeValues(connected, leftEdge: leftEdge, rightEdge: rightEdge) { before, after, progress in
                let bounds = [before, after].map {
                    LivelineMath.stackedRangePoints(points: [$0], mode: style.mode, baseline: style.baseline)
                }
                return zip(bounds[0], bounds[1]).map { mix($0.value, $1.value, progress) }
            }
            let (visible, source) = window(data, range: sampleRange, edgeValues: edges)
            let rangePoints = LivelineMath.stackedRangePoints(
                points: source,
                mode: style.mode,
                baseline: style.baseline
            )
            let primaryValue = LivelineMath.stackedPrimaryValue(point: data.last, mode: style.mode)
            return LivelinePreparedChart(
                primaryVisible: visible.map {
                    LivelinePoint(time: $0.time, value: LivelineMath.stackedPrimaryValue(point: $0, mode: style.mode))
                },
                rangePoints: rangePoints,
                edgeValues: edges,
                // A centered stack only reaches half its total either side of the
                // midline, so fitting the total would push it off center.
                rangeOverride: rangeOverride(
                    bounds: rangePoints + edges,
                    primaryValue: style.baseline == .centered ? 0 : primaryValue,
                    includesLiveValue: includesLiveValue,
                    config: config
                ),
                primaryValue: primaryValue,
                restingBaseline: style.baseline == .zero
                    ? restingBaseline(0, bounds: rangePoints + edges, primaryValue: primaryValue, includesLiveValue: includesLiveValue, config: config)
                    : nil
            )

        case let .timeline(data, _):
            let visible = data.livelineOverlapping(sampleRange)
            let source = visible.isEmpty ? data.livelineSuffix(LivelineRenderer.fallbackSampleCount) : visible
            let laneCount = data.livelineLaneCount
            let lastDuration = data.last.map { $0.end - $0.start } ?? 0
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: source.map { LivelinePoint(time: $0.end, value: $0.end - $0.start) },
                rangeOverride: source.isEmpty ? nil : -0.5...Double(laneCount) - 0.5,
                primaryValue: lastDuration
            )

        case let .heatmap(data, style):
            let (_, source) = window(data, range: sampleRange)
            let rowCount = data.livelineRowCount(rowLabels: style.rowLabels, state: state)
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: source.map { LivelinePoint(time: $0.time, value: $0.value) },
                rangeOverride: source.isEmpty ? nil : -0.5...Double(rowCount) - 0.5,
                primaryValue: data.last?.value ?? 0
            )

        case let .radar(data, style):
            let hasData = !data.livelineDrawable.isEmpty
            let average = data.isEmpty ? 0 : data.map(\.value).reduce(0, +) / Double(data.count)
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: hasData ? [LivelinePoint(time: 0, value: average)] : [],
                rangeOverride: style.resolvedRange,
                primaryValue: average
            )

        case let .donut(data, _):
            let total = data.livelinePositive.map(\.value).reduce(0, +)
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: total > 0 ? [LivelinePoint(time: 0, value: total)] : [],
                rangeOverride: 0...max(total, 1),
                primaryValue: total
            )

        case let .gauge(value, range, _):
            let resolvedValue = value.isFinite ? value : range.lowerBound
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: [LivelinePoint(time: 0, value: resolvedValue)],
                rangeOverride: range.lowerBound == range.upperBound
                    ? (range.lowerBound - 0.5)...(range.upperBound + 0.5)
                    : range,
                primaryValue: resolvedValue
            )

        case let .funnel(data, _):
            let positive = data.livelinePositive
            let lastValue = positive.last?.value ?? 0
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: positive.isEmpty ? [] : [LivelinePoint(time: 0, value: lastValue)],
                rangeOverride: 0...max(positive.map(\.value).max() ?? 1, 1),
                primaryValue: lastValue
            )

        case let .histogram(values, style):
            let bins = state?.histogramBins(values: values, binning: style.binning)
                ?? LivelineMath.histogramBins(values: values, binning: style.binning)
            let maximumCount = bins.map(\.count).max() ?? 0
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: bins.isEmpty
                    ? []
                    : bins.enumerated().map { LivelinePoint(time: Double($0.offset), value: Double($0.element.count)) },
                rangeOverride: 0...Double(max(maximumCount, 1)),
                primaryValue: Double(values.count),
                restingBaseline: 0
            )

        case let .bullet(style):
            let range = style.resolvedAxisRange
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: [LivelinePoint(time: 0, value: style.resolvedMeasure)],
                rangeOverride: range,
                primaryValue: style.resolvedMeasure
            )

        case let .treemap(nodes, _):
            // Hierarchy kinds carry no axis; the range points exist only so
            // `hasData` can tell an empty chart from a populated one.
            let values = nodes.map(\.resolvedValue).filter { $0 > 0 }
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: values.enumerated().map { LivelinePoint(time: Double($0.offset), value: $0.element) },
                rangeOverride: 0...max(values.max() ?? 1, 1),
                primaryValue: values.reduce(0, +)
            )

        case let .sunburst(nodes, _):
            let values = nodes.map(\.resolvedValue).filter { $0 > 0 }
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: values.enumerated().map { LivelinePoint(time: Double($0.offset), value: $0.element) },
                rangeOverride: 0...max(values.max() ?? 1, 1),
                primaryValue: values.reduce(0, +)
            )

        case let .sankey(links, _):
            let graph = state?.sankeyGraph(links: links) ?? LivelineMath.sankeyGraph(links: links)
            return LivelinePreparedChart(
                primaryVisible: [],
                rangePoints: graph.links.enumerated().map {
                    LivelinePoint(time: Double($0.offset), value: $0.element.value)
                },
                rangeOverride: 0...max(graph.links.map(\.value).max() ?? 1, 1),
                primaryValue: graph.total
            )

        case let .advanced(content):
            return content.prepared(
                leftEdge: leftEdge,
                rightEdge: rightEdge,
                configuration: config,
                state: state
            )

        case let .candle(data, value, candles, candleWidth, liveCandle, lineData, lineValue):
            let lineSource = lineData.isEmpty ? data : lineData
            let visible = lineSource.livelineVisible(in: sampleRange)
            let candleRange = leftEdge...rightEdge
            let visibleLive = liveCandle.flatMap {
                LivelineMath.candleIsVisible($0, width: candleWidth, in: candleRange) ? $0 : nil
            }
            let visibleCandles = LivelineMath.candles(
                candles.livelineVisible(in: candleRange, candleWidth: candleWidth),
                including: visibleLive
            )
            var range = visible
            for candle in visibleCandles {
                range.append(LivelinePoint(time: candle.time, value: candle.high))
                range.append(LivelinePoint(time: candle.time, value: candle.low))
            }

            let usesFallbackRange = range.isEmpty
            if usesFallbackRange {
                range = lineSource.livelineSuffix(LivelineRenderer.fallbackSampleCount)
                if let fallback = liveCandle ?? candles.last {
                    range.append(LivelinePoint(time: fallback.time, value: fallback.high))
                    range.append(LivelinePoint(time: fallback.time, value: fallback.low))
                }
            }
            return LivelinePreparedChart(
                primaryVisible: visible,
                rangePoints: range,
                rangeOverride: nil,
                primaryValue: lineValue
                    ?? visibleLive?.close
                    ?? (usesFallbackRange ? liveCandle?.close : nil)
                    ?? value
            )

        case let .series(series):
            let visibleSeries = series.filter { !hiddenSeries.contains($0.id) }
            let lines = LivelineSeriesSelector.drawnLines(
                series: visibleSeries,
                leftEdge: leftEdge,
                rightEdge: rightEdge,
                includesLiveValue: includesLiveValue
            )
            let renderableSlices = lines.filter(\.hasVisibleSlice)
            let globallyRenderableSeries = visibleSeries.filter(\.livelineIsRenderable)
            let visiblePoints = renderableSlices.flatMap { $0.points }
            let fallback = globallyRenderableSeries.flatMap { $0.data.livelineSuffix(LivelineRenderer.fallbackSampleCount) }
            let firstSeries = series.livelinePrimary(
                windowed: renderableSlices.first?.series,
                visible: visibleSeries,
                renderable: globallyRenderableSeries
            )
            let primaryVisible = renderableSlices.first?.points ?? []
            var lower = Double.infinity
            var upper = -Double.infinity
            var edges: [LivelinePoint] = []
            for slice in lines {
                let entering = lineEdges(
                    slice.line,
                    of: slice.series.data,
                    liveValue: includesLiveValue ? slice.series.value : nil,
                    leftEdge: leftEdge,
                    rightEdge: rightEdge
                )
                edges += entering
                let range = LivelineMath.computeRange(
                    points: slice.points + entering,
                    currentValue: slice.series.value,
                    includesCurrentValue: includesLiveValue,
                    referenceValue: config.referenceLine?.value,
                    exaggerate: config.exaggerate
                )
                lower = min(lower, range.lowerBound)
                upper = max(upper, range.upperBound)
            }
            return LivelinePreparedChart(
                primaryVisible: primaryVisible,
                hoverPoints: (lines.first { $0.series.id == firstSeries?.id } ?? lines.first)?.line,
                rangePoints: lines.isEmpty ? fallback : visiblePoints,
                // A series' only sample in view is drawn too, so a cached chart must notice it leaving.
                loneSamples: lines.filter { !$0.hasVisibleSlice }.flatMap(\.points),
                edgeValues: edges,
                rangeOverride: lower.isFinite && upper.isFinite ? lower...upper : nil,
                primaryValue: firstSeries?.value ?? 0
            )
        }
    }

    /// The samples in the window, and the ones the value range is fitted to:
    /// the same samples, or the most recent few when none are in the window and
    /// nothing crosses it either.
    private static func window<Element: LivelineTimedDatum>(
        _ data: [Element],
        range: ClosedRange<TimeInterval>,
        edgeValues: [LivelinePoint] = []
    ) -> (visible: [Element], source: [Element]) {
        let visible = data.livelineVisible(in: range)
        return (
            visible,
            visible.isEmpty && edgeValues.isEmpty ? data.livelineSuffix(LivelineRenderer.fallbackSampleCount) : visible
        )
    }

    /// What `connected` samples show at the left edge on the way in from an
    /// earlier one, and at the right edge too when the plot lies between the
    /// two. `values` gets those two samples and how far the edge is from the
    /// first to the second. A sample on the edge itself is in view already.
    private static func edgeValues<Element: LivelineTimedDatum>(
        _ connected: [Element],
        leftEdge: TimeInterval,
        rightEdge: TimeInterval,
        values: (_ before: Element, _ after: Element, _ progress: Double) -> [Double]
    ) -> [LivelinePoint] {
        guard connected.count >= 2, connected[0].time < leftEdge, connected[1].time > leftEdge else { return [] }
        let before = connected[0], after = connected[1]
        return (after.time > rightEdge ? [leftEdge, rightEdge] : [leftEdge]).flatMap { edge in
            values(before, after, (edge - before.time) / (after.time - before.time))
                .map { LivelinePoint(time: edge, value: $0) }
        }
    }

    /// What a line shows at the edges: the curve it is drawn on, and the straight
    /// way between two samples that hover reads, so its dot stays in the plot too.
    private static func lineEdges(
        _ line: [LivelinePoint],
        of data: [LivelinePoint],
        liveValue: Double?,
        leftEdge: TimeInterval,
        rightEdge: TimeInterval
    ) -> [LivelinePoint] {
        // A held live value is the whole line.
        if line.count == 1, line[0].time == leftEdge { return line }
        let straight = edgeValues(line, leftEdge: leftEdge, rightEdge: rightEdge) { [mix($0.value, $1.value, $2)] }
        let curve = data.livelineCurve(across: leftEdge...rightEdge, liveValue: liveValue)
        guard let entry = curve.firstIndex(where: { $0.time >= leftEdge }), entry > 0, curve[entry].time > leftEdge else { return straight }
        // Two samples past this stretch are the furthest that bend it.
        let points = curve.prefix(entry + 3).map { CGPoint(x: $0.time, y: $0.value) }
        let edges = curve[entry].time > rightEdge ? [leftEdge, rightEdge] : [leftEdge]
        return straight + edges.map {
            LivelinePoint(time: $0, value: LivelineMath.monotoneSplineY(points: points, from: entry - 1, at: $0))
        }
    }

    private static func mix(_ start: Double, _ end: Double, _ progress: Double) -> Double {
        start + (end - start) * progress
    }

    private static func rangeOverride(
        bounds: [LivelinePoint],
        primaryValue: Double,
        includesLiveValue: Bool,
        config: LivelineChartConfiguration
    ) -> ClosedRange<Double>? {
        guard !bounds.isEmpty else { return nil }
        return LivelineMath.computeRange(
            points: bounds,
            currentValue: primaryValue,
            includesCurrentValue: includesLiveValue,
            referenceValue: config.referenceLine?.value,
            exaggerate: config.exaggerate
        )
    }

    /// `baseline`, unless something the value range is fitted to lies below it.
    private static func restingBaseline(
        _ baseline: Double,
        bounds: [LivelinePoint],
        primaryValue: Double,
        includesLiveValue: Bool,
        config: LivelineChartConfiguration
    ) -> Double? {
        guard bounds.allSatisfy({ $0.value >= baseline }),
              !includesLiveValue || primaryValue >= baseline,
              config.referenceLine.map({ $0.value >= baseline }) ?? true
        else { return nil }
        return baseline
    }

    fileprivate static func ignoresWindow(_ kind: LivelineChartKind) -> Bool {
        [.histogram, .sankey, .ecdf, .stripPlot, .violin, .ridgeline].contains(kind)
    }

    static func cacheKey(
        for content: LivelineChartContent,
        hiddenSeries: Set<String>,
        leftEdge: TimeInterval,
        rightEdge: TimeInterval,
        config: LivelineChartConfiguration,
        includesLiveValue: Bool = true
    ) -> LivelinePreparedChartKey? {
        // Only cache advanced families whose preparation is fully described by
        // their retained buffers. Other layouts have style-specific inputs.
        if case let .advanced(advanced) = content {
            switch advanced {
            case .bump, .ecdf, .stripPlot, .violin, .ridgeline: break
            default: return nil
            }
        }
        let fingerprint = content.fingerprint
        let kind = fingerprint.kind
        let independent = Self.ignoresWindow(kind)

        // On a live chart both edges advance a fraction of a pixel every frame,
        // which would turn each frame's key into a guaranteed cache miss.
        // Snapping the key's edges to a grid of 1/1024 of the visible span —
        // well under a pixel for any plausible plot width — lets consecutive
        // frames share one prepared chart. Data changes still rekey through
        // `shapes`; the exact-fit check in `prepare` rejects a bucket whenever
        // its narrow boundary strips actually contain a point.
        var keyLeftEdge = leftEdge
        var keyRightEdge = rightEdge
        if independent {
            // These aggregate the whole payload and do not read either edge.
            keyLeftEdge = 0
            keyRightEdge = 0
        }
        let span = rightEdge - leftEdge
        if !independent, [.line, .bars, .scatter, .steps, .lollipops, .range, .bubbles, .boxPlots, .waterfall, .errorBars, .dumbbells, .stackedBars, .stackedAreas, .heatmap, .series].contains(kind),
           span.isFinite, span > 0 {
            // Equal-width windows can subtract to spans a few ULPs apart as
            // their absolute edges move. Stabilize that arithmetic noise first
            // or the derived quantum — and therefore both exact Double keys —
            // still changes every frame. Keeping roughly 43 significand bits
            // is far beyond anything the renderer can resolve.
            let spanResolution = span.ulp * 1_024
            let stableSpan = (span / spanResolution).rounded() * spanResolution
            if stableSpan.isFinite, stableSpan > 0 {
                let quantum = stableSpan / 1_024
                if quantum.isFinite, quantum > 0 {
                    let snappedLeft = (leftEdge / quantum).rounded(.down) * quantum
                    let snappedRight = (rightEdge / quantum).rounded(.up) * quantum
                    if snappedLeft.isFinite, snappedRight.isFinite {
                        keyLeftEdge = snappedLeft
                        keyRightEdge = snappedRight
                    }
                }
            }
        }

        return LivelinePreparedChartKey(
            content: fingerprint,
            hiddenSeries: hiddenSeries,
            leftEdge: keyLeftEdge,
            rightEdge: keyRightEdge,
            referenceValue: config.referenceLine?.value,
            exaggerate: config.exaggerate,
            includesLiveValue: includesLiveValue
        )
    }
}

extension LivelinePreparedChart {
    func swingMagnitude(valueRange: Double) -> Double {
        guard primaryVisible.count >= 2, valueRange > 0 else { return 0 }
        let lookback = min(5, primaryVisible.count - 1)
        let recentDelta = abs(primaryVisible[primaryVisible.count - 1].value - primaryVisible[primaryVisible.count - 1 - lookback].value)
        return min(recentDelta / valueRange, 1)
    }
}
