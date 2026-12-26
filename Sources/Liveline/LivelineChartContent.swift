import Foundation

enum LivelineChartContent {
    case line(data: [LivelinePoint], value: Double)
    case bars(data: [LivelinePoint], style: LivelineBarStyle)
    case range(data: [LivelineRangePoint], style: LivelineRangeStyle)
    case scatter(data: [LivelinePoint], value: Double, style: LivelineScatterStyle)
    case steps(data: [LivelinePoint], value: Double, style: LivelineStepStyle)
    case lollipops(data: [LivelinePoint], style: LivelineLollipopStyle)
    case bubbles(data: [LivelineBubblePoint], style: LivelineBubbleStyle)
    case boxPlots(data: [LivelineBoxPlotPoint], style: LivelineBoxPlotStyle)
    case waterfall(data: [LivelinePoint], style: LivelineWaterfallStyle)
    case errorBars(data: [LivelineErrorBarPoint], style: LivelineErrorBarStyle)
    case dumbbells(data: [LivelineDumbbellPoint], style: LivelineDumbbellStyle)
    case stackedBars(data: [LivelineStackedPoint], style: LivelineStackedBarStyle)
    case stackedAreas(data: [LivelineStackedPoint], style: LivelineStackedAreaStyle)
    case timeline(data: [LivelineTimelineItem], style: LivelineTimelineStyle)
    case heatmap(data: [LivelineHeatmapCell], style: LivelineHeatmapStyle)
    case radar(data: [LivelineRadarPoint], style: LivelineRadarStyle)
    case donut(data: [LivelineCategoryValue], style: LivelineDonutStyle)
    case gauge(value: Double, range: ClosedRange<Double>, style: LivelineGaugeStyle)
    case funnel(data: [LivelineCategoryValue], style: LivelineFunnelStyle)
    case histogram(values: [Double], style: LivelineHistogramStyle)
    case bullet(style: LivelineBulletStyle)
    case treemap(nodes: [LivelineTreemapNode], style: LivelineTreemapStyle)
    case sunburst(nodes: [LivelineSunburstNode], style: LivelineSunburstStyle)
    case sankey(links: [LivelineSankeyLink], style: LivelineSankeyStyle)
    case advanced(LivelineAdvancedChartContent)
    case candle(
        data: [LivelinePoint],
        value: Double,
        candles: [LivelineCandle],
        candleWidth: TimeInterval,
        liveCandle: LivelineCandle?,
        lineData: [LivelinePoint],
        lineValue: Double?
    )
    case series([LivelineSeries])
}

enum LivelineChartKind: Hashable, CaseIterable {
    case line
    case bars
    case range
    case scatter
    case steps
    case lollipops
    case bubbles
    case boxPlots
    case waterfall
    case errorBars
    case dumbbells
    case stackedBars
    case stackedAreas
    case timeline
    case heatmap
    case radar
    case donut
    case gauge
    case funnel
    case histogram
    case bullet
    case treemap
    case sunburst
    case sankey
    case ecdf
    case stripPlot
    case violin
    case ridgeline
    case calendarHeatmap
    case gantt
    case chord
    case parallelCoordinates
    case hexbin
    case bump
    case horizon
    case marimekko
    case polarArea
    case network
    case contour
    case ternary
    case waffle
    case volumeProfile
    case renko
    case heikinAshi
    case marketDepth
    case ohlcVolume
    case pointAndFigure
    case candle
    case series
}

enum LivelineHoverBehavior: Equatable {
    case none
    case interpolated
    case discrete
}

struct LivelineChartCapabilities: Equatable {
    var usesValueAxis: Bool
    var usesCartesianGrid: Bool
    var usesTimeAxis: Bool
    var hoverBehavior: LivelineHoverBehavior
    var supportsLiveBadge: Bool = false
    var reservesBadgePadding: Bool = false
    /// Reserves the bottom gutter the time axis would use for content that
    /// draws its own horizontal axis labels there.
    var reservesBottomAxisPadding: Bool = false
    var isRealtime: Bool = false
    /// Widens the live-edge buffer so the badge and its momentum arrows fit
    /// beside the newest sample. Also gates the line-only live extras: the
    /// orderbook stream and the accent-colored loading wave.
    var isLiveLine: Bool = false
    var valueRangeEasing: LivelineValueRangeEasing = .followsValue
    /// The stretch of the chart reveal over which the axes fade in.
    var axisReveal: ClosedRange<Double> = 0.15...0.70
}

/// How quickly the drawn value range chases the range the data needs.
enum LivelineValueRangeEasing: Equatable {
    /// At the speed the current value is smoothed with.
    case followsValue
    /// At a fixed speed: one range spans several series, so no single value
    /// can set its pace.
    case steady
    /// Faster the closer it already is, so candle wicks settle without a
    /// visible tail.
    case closesGap
}

struct LivelineChartIdentity: Hashable {
    var kind: LivelineChartKind
    var seriesIDs: [String] = []
}

struct LivelineChartSemantics {
    var identity: LivelineChartIdentity
    var capabilities: LivelineChartCapabilities
    var currentValue: Double
    var momentum: LivelineMomentum
    var latestTime: TimeInterval?
    /// Oldest sample on the time axis. Together with ``latestTime`` this is the
    /// domain a zoom-and-pan viewport is clamped to; charts with no time axis
    /// leave both `nil`.
    var earliestTime: TimeInterval?
    /// Samples on the time axis, used only to derive how far a pinch may zoom
    /// in before it runs out of data to show.
    var sampleCount: Int = 0
}

extension LivelineChartSemantics {
    /// A distribution has no current value to announce, and `formatValue`
    /// belongs to its samples: "$1,200.00" for 1,200 orders would be wrong.
    var sampleCountText: String? {
        switch identity.kind {
        case .histogram, .ecdf: return String(format: LivelineStrings.labelSampleCountFormat, sampleCount)
        default: return nil
        }
    }

    /// The value axis of a histogram counts samples; every other one measures them.
    func axisFormatter(_ formatValue: @escaping (Double) -> String) -> (Double) -> String {
        identity.kind == .histogram ? Self.formatCount : formatValue
    }

    static func formatCount(_ value: Double) -> String {
        String(format: value == value.rounded() ? "%.0f" : "%g", value)
    }
}

extension LivelineChartContent {
    func normalized() -> LivelineChartContent {
        switch self {
        case let .line(data, value):
            let points = LivelineInputNormalizer.points(data)
            let resolvedValue = LivelineScalar.value(value, fallback: points.last?.value ?? 0)
            guard points.livelineSharesStorage(with: data), resolvedValue == value else {
                return .line(data: points, value: resolvedValue)
            }
            return self

        case let .bars(data, style):
            let points = LivelineInputNormalizer.points(data)
            guard points.livelineSharesStorage(with: data) else {
                return .bars(data: points, style: style)
            }
            return self

        case let .range(data, style):
            let points = LivelineInputNormalizer.ranges(data)
            guard points.livelineSharesStorage(with: data) else {
                return .range(data: points, style: style)
            }
            return self

        case let .scatter(data, value, style):
            let points = LivelineInputNormalizer.points(data)
            let resolvedValue = LivelineScalar.value(value, fallback: points.last?.value ?? 0)
            guard points.livelineSharesStorage(with: data), resolvedValue == value else {
                return .scatter(data: points, value: resolvedValue, style: style)
            }
            return self

        case let .steps(data, value, style):
            let points = LivelineInputNormalizer.points(data)
            let resolvedValue = LivelineScalar.value(value, fallback: points.last?.value ?? 0)
            guard points.livelineSharesStorage(with: data), resolvedValue == value else {
                return .steps(data: points, value: resolvedValue, style: style)
            }
            return self

        case let .lollipops(data, style):
            let points = LivelineInputNormalizer.points(data)
            guard points.livelineSharesStorage(with: data) else {
                return .lollipops(data: points, style: style)
            }
            return self

        case let .bubbles(data, style):
            return .bubbles(data: LivelineInputNormalizer.bubbles(data), style: style)

        case let .boxPlots(data, style):
            return .boxPlots(data: LivelineInputNormalizer.boxPlots(data), style: style)

        case let .waterfall(data, style):
            let points = LivelineInputNormalizer.points(data)
            guard points.livelineSharesStorage(with: data) else {
                return .waterfall(data: points, style: style)
            }
            return self

        case let .errorBars(data, style):
            return .errorBars(data: LivelineInputNormalizer.errorBars(data), style: style)

        case let .dumbbells(data, style):
            return .dumbbells(data: LivelineInputNormalizer.dumbbells(data), style: style)

        case let .stackedBars(data, style):
            return .stackedBars(data: LivelineInputNormalizer.stacked(data), style: style)

        case let .stackedAreas(data, style):
            return .stackedAreas(data: LivelineInputNormalizer.stacked(data), style: style)

        case let .timeline(data, style):
            return .timeline(data: LivelineInputNormalizer.timeline(data), style: style)

        case let .heatmap(data, style):
            return .heatmap(data: LivelineInputNormalizer.heatmap(data), style: style)

        case let .radar(data, style):
            return .radar(data: LivelineInputNormalizer.radar(data), style: style)

        case let .donut(data, style):
            return .donut(data: LivelineInputNormalizer.categories(data), style: style)

        case let .gauge(value, range, style):
            let range = LivelineScalar.nondegenerateRange(lower: range.lowerBound, upper: range.upperBound, fallback: 0...1)
            return .gauge(
                value: LivelineScalar.value(value, fallback: range.lowerBound),
                range: range,
                style: style
            )

        case let .funnel(data, style):
            return .funnel(data: LivelineInputNormalizer.categories(data), style: style)

        case let .histogram(values, style):
            let samples = LivelineInputNormalizer.samples(values)
            guard samples.livelineSharesStorage(with: values) else {
                return .histogram(values: samples, style: style)
            }
            return self

        case .bullet:
            return self

        case .treemap, .sunburst, .sankey:
            // Hierarchies and flows are keyed by label rather than time, and
            // the layout passes already drop non-positive weights, so there is
            // nothing an ordering pass could normalize here.
            return self

        case let .advanced(content):
            return .advanced(content.normalized())

        case let .candle(data, value, candles, candleWidth, liveCandle, lineData, lineValue):
            let points = LivelineInputNormalizer.points(data)
            let linePoints = LivelineInputNormalizer.points(lineData)
            let resolvedCandles = LivelineInputNormalizer.candles(candles)
            let resolvedLiveCandle = liveCandle.flatMap(LivelineInputNormalizer.candle)
            let fallback = linePoints.last?.value
                ?? resolvedLiveCandle?.close
                ?? points.last?.value
                ?? resolvedCandles.last?.close
                ?? 0
            let resolvedValue = LivelineScalar.value(value, fallback: fallback)
            let resolvedWidth = LivelineScalar.positiveDuration(candleWidth, fallback: 1)
            let resolvedLineValue = lineValue.flatMap { $0.isFinite ? $0 : nil }
            guard points.livelineSharesStorage(with: data),
                  linePoints.livelineSharesStorage(with: lineData),
                  resolvedCandles.livelineSharesStorage(with: candles),
                  resolvedLiveCandle == liveCandle,
                  resolvedValue == value,
                  resolvedWidth == candleWidth,
                  resolvedLineValue == lineValue
            else {
                return .candle(
                    data: points,
                    value: resolvedValue,
                    candles: resolvedCandles,
                    candleWidth: resolvedWidth,
                    liveCandle: resolvedLiveCandle,
                    lineData: linePoints,
                    lineValue: resolvedLineValue
                )
            }
            return self

        case let .series(series):
            let entries = LivelineInputNormalizer.series(series)
            guard entries.livelineSharesStorage(with: series) else {
                return .series(entries)
            }
            return self
        }
    }

    func semantics(
        hiddenSeries: Set<String> = [],
        activeWindow: TimeInterval? = nil,
        state: LivelineRenderState? = nil
    ) -> LivelineChartSemantics {
        switch self {
        case let .line(data, value):
            return semantics(
                kind: .line,
                capabilities: .line,
                currentValue: value,
                momentumPoints: data,
                latestTime: data.last?.time
            )

        case let .bars(data, style):
            return semantics(
                kind: .bars,
                capabilities: .discreteCartesian,
                currentValue: data.last?.value ?? style.resolvedBaseline,
                momentumPoints: data,
                latestTime: data.last?.time
            )

        case let .range(data, _):
            return projectedSemantics(kind: .range, capabilities: .interpolatedCartesian, data: data) { $0.midpoint }

        case let .scatter(data, value, _):
            return semantics(kind: .scatter, capabilities: .discreteCartesian, currentValue: value, momentumPoints: data, latestTime: data.last?.time)

        case let .steps(data, value, _):
            return semantics(kind: .steps, capabilities: .discreteCartesian, currentValue: value, momentumPoints: data, latestTime: data.last?.time)

        case let .lollipops(data, _):
            return semantics(kind: .lollipops, capabilities: .discreteCartesian, currentValue: data.last?.value ?? 0, momentumPoints: data, latestTime: data.last?.time)

        case let .bubbles(data, _):
            return projectedSemantics(kind: .bubbles, capabilities: .discreteCartesian, data: data) { $0.value }

        case let .boxPlots(data, _):
            return projectedSemantics(kind: .boxPlots, capabilities: .discreteCartesian, data: data) { $0.median }

        case let .waterfall(data, style):
            let points = LivelineMath.waterfallSegments(points: data, initialValue: style.resolvedInitialValue)
                .map { LivelinePoint(time: $0.time, value: $0.end) }
            return semantics(kind: .waterfall, capabilities: .discreteCartesian, currentValue: points.last?.value ?? style.resolvedInitialValue, momentumPoints: points, latestTime: data.last?.time)

        case let .errorBars(data, _):
            return projectedSemantics(kind: .errorBars, capabilities: .discreteCartesian, data: data) { $0.value }

        case let .dumbbells(data, _):
            return projectedSemantics(kind: .dumbbells, capabilities: .discreteCartesian, data: data) { $0.end }

        case let .stackedBars(data, style):
            return projectedSemantics(kind: .stackedBars, capabilities: .discreteCartesian, data: data) {
                LivelineMath.stackedPrimaryValue(point: $0, mode: style.mode)
            }

        case let .stackedAreas(data, style):
            // A centered stack is read by shape, not magnitude: the value axis
            // and its grid would label offsets no reader can interpret.
            return projectedSemantics(
                kind: .stackedAreas,
                capabilities: style.baseline == .centered ? .stream : .discreteCartesian,
                data: data
            ) {
                LivelineMath.stackedPrimaryValue(point: $0, mode: style.mode)
            }

        case let .timeline(data, _):
            let points = data.enumerated().map { LivelinePoint(time: Double($0.offset), value: $0.element.end - $0.element.start) }
            return semantics(
                kind: .timeline,
                capabilities: .timeline,
                currentValue: data.last.map { $0.end - $0.start } ?? 0,
                momentumPoints: points,
                latestTime: data.map(\.end).max(),
                earliestTime: data.map(\.start).min(),
                sampleCount: data.count
            )

        case let .heatmap(data, _):
            return projectedSemantics(kind: .heatmap, capabilities: .timeline, data: data) { $0.value }

        case let .radar(data, _):
            let average = data.isEmpty ? 0 : data.map(\.value).reduce(0, +) / Double(data.count)
            return semantics(kind: .radar, capabilities: .radial, currentValue: average, momentumPoints: [], latestTime: nil)

        case let .donut(data, _):
            let positive = data.livelinePositive
            return semantics(kind: .donut, capabilities: .radial, currentValue: positive.map(\.value).reduce(0, +), momentumPoints: [], latestTime: nil)

        case let .gauge(value, _, _):
            return semantics(kind: .gauge, capabilities: .radial, currentValue: value, momentumPoints: [], latestTime: nil)

        case let .funnel(data, _):
            return semantics(kind: .funnel, capabilities: .radial, currentValue: data.livelinePositive.last?.value ?? 0, momentumPoints: [], latestTime: nil)

        case let .histogram(values, _):
            return semantics(
                kind: .histogram,
                capabilities: .binned,
                currentValue: Double(values.count),
                momentumPoints: [],
                latestTime: nil,
                sampleCount: values.count
            )

        case let .bullet(style):
            return semantics(
                kind: .bullet,
                capabilities: .radial,
                currentValue: style.resolvedMeasure,
                momentumPoints: [],
                latestTime: nil
            )

        case let .treemap(nodes, _):
            return semantics(
                kind: .treemap,
                capabilities: .radial,
                currentValue: nodes.reduce(0) { $0 + $1.resolvedValue },
                momentumPoints: [],
                latestTime: nil
            )

        case let .sunburst(nodes, _):
            return semantics(
                kind: .sunburst,
                capabilities: .radial,
                currentValue: nodes.reduce(0) { $0 + $1.resolvedValue },
                momentumPoints: [],
                latestTime: nil
            )

        case let .sankey(links, _):
            return semantics(
                kind: .sankey,
                capabilities: .radial,
                // The sum of the flows the caller supplied. Cycle breaking can
                // only lower it, and running the layout here would repeat the
                // graph walk on every body evaluation.
                currentValue: links.reduce(0) { $0 + max($1.value, 0) },
                momentumPoints: [],
                latestTime: nil
            )

        case let .advanced(content):
            return state?.semantics(for: content) ?? content.semantics()

        case let .candle(data, value, candles, candleWidth, liveCandle, lineData, lineValue):
            let points = lineData.isEmpty ? data : lineData
            let latestTick = [data.last?.time, lineData.last?.time, liveCandle?.time].compactMap { $0 }.max()
            return semantics(
                kind: .candle,
                capabilities: .candle,
                currentValue: lineValue ?? liveCandle?.close ?? value,
                momentumPoints: points,
                latestTime: latestTick ?? candles.last.map { $0.time + candleWidth },
                earliestTime: [data.first?.time, lineData.first?.time, candles.first?.time].compactMap { $0 }.min(),
                sampleCount: max(points.count, candles.count)
            )

        case let .series(series):
            let visible = series.filter { !hiddenSeries.contains($0.id) }
            let renderable = visible.filter(\.livelineIsRenderable)
            let timeSeries = !renderable.isEmpty
                ? renderable
                : (!visible.isEmpty ? visible : series.filter(\.livelineIsRenderable))
            let latestTime = timeSeries.compactMap { $0.data.last?.time }.max()
            let windowedPrimary: LivelineVisibleSeries?
            if let activeWindow,
               activeWindow.isFinite,
               activeWindow > 0,
               let latestTime {
                let rightEdge = latestTime + activeWindow * LivelineRenderer.windowBufferNoBadge
                windowedPrimary = LivelineSeriesSelector.firstVisibleSlice(
                    series: renderable,
                    visibleRange: LivelineRenderer.sampleRange(leftEdge: rightEdge - activeWindow, rightEdge: rightEdge)
                )
            } else {
                windowedPrimary = nil
            }
            let primary = series.livelinePrimary(
                windowed: windowedPrimary?.series,
                visible: visible,
                renderable: renderable
            )
            return semantics(
                kind: .series,
                capabilities: .series,
                currentValue: primary?.value ?? 0,
                momentumPoints: windowedPrimary?.momentumPoints ?? primary?.data ?? [],
                latestTime: latestTime,
                seriesIDs: series.map(\.id),
                // Pan and zoom use full histories, even for windowed momentum.
                earliestTime: timeSeries.compactMap { $0.data.first?.time }.min(),
                sampleCount: primary?.data.count ?? 0
            )
        }
    }

    private func projectedSemantics<Datum: LivelineTimedDatum>(
        kind: LivelineChartKind,
        capabilities: LivelineChartCapabilities,
        data: [Datum],
        value: (Datum) -> Double
    ) -> LivelineChartSemantics {
        // Momentum only reads the tail. Keep the full history for pan and zoom.
        let points = data.suffix(LivelineMath.momentumLookback).map {
            LivelinePoint(time: $0.time, value: value($0))
        }
        return semantics(
            kind: kind,
            capabilities: capabilities,
            currentValue: points.last?.value ?? 0,
            momentumPoints: points,
            latestTime: data.last?.time,
            earliestTime: data.first?.time,
            sampleCount: data.count
        )
    }

    private func semantics(
        kind: LivelineChartKind,
        capabilities: LivelineChartCapabilities,
        currentValue: Double,
        momentumPoints: [LivelinePoint],
        latestTime: TimeInterval?,
        seriesIDs: [String] = [],
        earliestTime: TimeInterval? = nil,
        sampleCount: Int? = nil
    ) -> LivelineChartSemantics {
        LivelineChartSemantics(
            identity: LivelineChartIdentity(kind: kind, seriesIDs: seriesIDs),
            capabilities: capabilities,
            currentValue: currentValue,
            momentum: LivelineMath.detectMomentum(points: momentumPoints),
            latestTime: latestTime,
            // Most kinds hand over their own points, so the time domain falls
            // out of them. The kinds whose momentum points are derived — index
            // based timelines, windowed multi-series — pass theirs explicitly.
            earliestTime: earliestTime ?? momentumPoints.first?.time,
            sampleCount: sampleCount ?? momentumPoints.count
        )
    }
}

extension LivelineSeries {
    /// A multi-series line needs at least one segment to produce visible
    /// geometry. Keep empty and single-sample entries available to controls,
    /// but do not let them become the chart's primary rendered series.
    var livelineIsRenderable: Bool {
        data.count >= 2
    }
}

struct LivelineVisibleSeries {
    var series: LivelineSeries
    var points: ArraySlice<LivelinePoint>

    var momentumPoints: [LivelinePoint] {
        if points.count == series.data.count { return series.data }
        return Array(points.suffix(LivelineMath.momentumLookback))
    }
}

struct LivelineDrawnSeries {
    var series: LivelineSeries
    /// The samples in the window.
    var points: [LivelinePoint]
    /// The samples its value is read between, which can lie outside it.
    var line: [LivelinePoint]

    /// Only series with a visible slice can be primary or get a tooltip row.
    var hasVisibleSlice: Bool { points.count >= 2 }
}

enum LivelineSeriesSelector {
    static func firstVisibleSlice(
        series: [LivelineSeries],
        visibleRange: ClosedRange<TimeInterval>
    ) -> LivelineVisibleSeries? {
        for entry in series {
            let points = entry.data.livelineVisibleSlice(in: visibleRange)
            guard points.count >= 2 else { continue }
            return LivelineVisibleSeries(series: entry, points: points)
        }
        return nil
    }

    /// Every series with a line in the window: the visible slices, plus the
    /// series that only cross it on the way between samples further apart.
    static func drawnLines(
        series: [LivelineSeries],
        leftEdge: TimeInterval,
        rightEdge: TimeInterval,
        includesLiveValue: Bool
    ) -> [LivelineDrawnSeries] {
        let sampleRange = LivelineRenderer.sampleRange(leftEdge: leftEdge, rightEdge: rightEdge)
        return series.compactMap { entry in
            let points = entry.data.livelineVisible(in: sampleRange)
            guard points.count >= 2 || entry.livelineCrosses(leftEdge...rightEdge, includesLiveValue: includesLiveValue) else { return nil }
            let isReadFromPoints = points.count >= 2 && entry.data.livelineCarriedIn(over: leftEdge) == nil
            return LivelineDrawnSeries(
                series: entry,
                points: points,
                line: isReadFromPoints
                    ? points
                    : entry.data.livelineLine(across: leftEdge...rightEdge, liveValue: includesLiveValue ? entry.value : nil)
            )
        }
    }
}

extension LivelineChartCapabilities {
    static let line = LivelineChartCapabilities(
        usesValueAxis: true,
        usesCartesianGrid: true,
        usesTimeAxis: true,
        hoverBehavior: .interpolated,
        supportsLiveBadge: true,
        reservesBadgePadding: true,
        isRealtime: true,
        isLiveLine: true
    )

    static let interpolatedCartesian = LivelineChartCapabilities(
        usesValueAxis: true,
        usesCartesianGrid: true,
        usesTimeAxis: true,
        hoverBehavior: .interpolated
    )

    static let discreteCartesian = LivelineChartCapabilities(
        usesValueAxis: true,
        usesCartesianGrid: true,
        usesTimeAxis: true,
        hoverBehavior: .discrete
    )

    /// Value axis with no time axis: the horizontal axis is a value range the
    /// content draws itself.
    static let binned = LivelineChartCapabilities(
        usesValueAxis: true,
        usesCartesianGrid: true,
        usesTimeAxis: false,
        hoverBehavior: .none,
        reservesBottomAxisPadding: true
    )

    /// Time axis without a value axis, for stacks whose absolute values carry
    /// no meaning.
    static let stream = LivelineChartCapabilities(
        usesValueAxis: false,
        usesCartesianGrid: false,
        usesTimeAxis: true,
        hoverBehavior: .discrete
    )

    static let timeline = LivelineChartCapabilities(
        usesValueAxis: false,
        usesCartesianGrid: false,
        usesTimeAxis: true,
        hoverBehavior: .none
    )

    static let radial = LivelineChartCapabilities(
        usesValueAxis: false,
        usesCartesianGrid: false,
        usesTimeAxis: false,
        hoverBehavior: .none
    )

    static let candle = LivelineChartCapabilities(
        usesValueAxis: true,
        usesCartesianGrid: false,
        usesTimeAxis: true,
        hoverBehavior: .interpolated,
        supportsLiveBadge: true,
        reservesBadgePadding: true,
        isRealtime: true,
        valueRangeEasing: .closesGap,
        axisReveal: 0.25...0.60
    )

    static let series = LivelineChartCapabilities(
        usesValueAxis: true,
        usesCartesianGrid: true,
        usesTimeAxis: true,
        hoverBehavior: .interpolated,
        reservesBadgePadding: true,
        isRealtime: true,
        valueRangeEasing: .steady
    )
}

enum LivelineInputNormalizer {
    static func points(_ source: [LivelinePoint]) -> [LivelinePoint] {
        timed(source) { point in
            guard let time = LivelineScalar.time(point.time), point.value.isFinite else { return nil }
            return LivelinePoint(time: time, value: LivelineScalar.value(point.value, fallback: 0))
        }
    }

    static func ranges(_ source: [LivelineRangePoint]) -> [LivelineRangePoint] {
        timed(source) { point in
            guard let time = LivelineScalar.time(point.time), point.lower.isFinite, point.upper.isFinite else { return nil }
            return LivelineRangePoint(
                time: time,
                lower: LivelineScalar.value(point.lower, fallback: 0),
                upper: LivelineScalar.value(point.upper, fallback: 0)
            )
        }
    }

    static func bubbles(_ source: [LivelineBubblePoint]) -> [LivelineBubblePoint] {
        timed(source) { point in
            guard let time = LivelineScalar.time(point.time), point.value.isFinite, point.magnitude.isFinite else { return nil }
            return LivelineBubblePoint(
                time: time,
                value: LivelineScalar.value(point.value, fallback: 0),
                magnitude: LivelineScalar.value(point.magnitude, fallback: 0)
            )
        }
    }

    static func boxPlots(_ source: [LivelineBoxPlotPoint]) -> [LivelineBoxPlotPoint] {
        timed(source) { point in
            // The initializer already sorted these five values. Check the
            // bounds and ordering before allocating and sorting them again.
            // Public fields can still have been edited since initialization.
            if abs(point.time) <= LivelineScalar.maximumTimeMagnitude,
               point.minimum >= -LivelineScalar.maximumValueMagnitude,
               point.minimum <= point.lowerQuartile,
               point.lowerQuartile <= point.median,
               point.median <= point.upperQuartile,
               point.upperQuartile <= point.maximum,
               point.maximum <= LivelineScalar.maximumValueMagnitude {
                return point
            }
            let values = [point.minimum, point.lowerQuartile, point.median, point.upperQuartile, point.maximum]
            guard let time = LivelineScalar.time(point.time), values.allSatisfy(\.isFinite) else { return nil }
            return LivelineBoxPlotPoint(
                time: time,
                minimum: LivelineScalar.value(point.minimum, fallback: 0),
                lowerQuartile: LivelineScalar.value(point.lowerQuartile, fallback: 0),
                median: LivelineScalar.value(point.median, fallback: 0),
                upperQuartile: LivelineScalar.value(point.upperQuartile, fallback: 0),
                maximum: LivelineScalar.value(point.maximum, fallback: 0)
            )
        }
    }

    static func candles(_ source: [LivelineCandle]) -> [LivelineCandle] {
        timed(source, normalize: candle)
    }

    static func candle(_ candle: LivelineCandle) -> LivelineCandle? {
        let values = [candle.open, candle.high, candle.low, candle.close]
        guard let time = LivelineScalar.time(candle.time), values.allSatisfy(\.isFinite) else { return nil }
        let open = LivelineScalar.value(candle.open, fallback: 0)
        let high = LivelineScalar.value(candle.high, fallback: open)
        let low = LivelineScalar.value(candle.low, fallback: open)
        let close = LivelineScalar.value(candle.close, fallback: open)
        return LivelineCandle(
            time: time,
            open: open,
            high: max(high, open, close, low),
            low: min(low, open, close, high),
            close: close
        )
    }

    static func errorBars(_ source: [LivelineErrorBarPoint]) -> [LivelineErrorBarPoint] {
        timed(source) { point in
            let values = [point.value, point.lower, point.upper]
            guard let time = LivelineScalar.time(point.time), values.allSatisfy(\.isFinite) else { return nil }
            return LivelineErrorBarPoint(
                time: time,
                value: LivelineScalar.value(point.value, fallback: 0),
                lower: LivelineScalar.value(point.lower, fallback: 0),
                upper: LivelineScalar.value(point.upper, fallback: 0)
            )
        }
    }

    static func dumbbells(_ source: [LivelineDumbbellPoint]) -> [LivelineDumbbellPoint] {
        timed(source) { point in
            guard let time = LivelineScalar.time(point.time), point.start.isFinite, point.end.isFinite else { return nil }
            return LivelineDumbbellPoint(
                time: time,
                start: LivelineScalar.value(point.start, fallback: 0),
                end: LivelineScalar.value(point.end, fallback: 0)
            )
        }
    }

    static func stacked(_ source: [LivelineStackedPoint]) -> [LivelineStackedPoint] {
        // Check the scalar bounds in place so ordered stacks don't rebuild every values array.
        func isNormalized() -> Bool {
            var previousTime = -TimeInterval.infinity
            for point in source {
                guard point.time > previousTime,
                      abs(point.time) <= LivelineScalar.maximumTimeMagnitude,
                      point.values.allSatisfy({ abs($0) <= LivelineScalar.maximumValueMagnitude })
                else { return false }
                previousTime = point.time
            }
            return true
        }

        if isNormalized() { return source }
        return timed(source) { point in
            guard let time = LivelineScalar.time(point.time) else { return nil }
            return LivelineStackedPoint(
                time: time,
                values: point.values.map { LivelineScalar.value($0, fallback: 0) }
            )
        }
    }

    static func timeline(_ source: [LivelineTimelineItem]) -> [LivelineTimelineItem] {
        let ordered = source.enumerated().compactMap { offset, item -> (Int, LivelineTimelineItem)? in
            guard !item.id.isEmpty,
                  let start = LivelineScalar.time(item.start),
                  let end = LivelineScalar.time(item.end)
            else { return nil }
            return (
                offset,
                LivelineTimelineItem(
                    id: item.id,
                    label: item.label,
                    start: start,
                    end: end,
                    lane: min(max(item.lane, 0), LivelineScalar.maximumDiscreteIndex)
                )
            )
        }
        .sorted { lhs, rhs in
            if lhs.1.start != rhs.1.start { return lhs.1.start < rhs.1.start }
            if lhs.1.end != rhs.1.end { return lhs.1.end < rhs.1.end }
            return lhs.0 < rhs.0
        }

        var seen = Set<String>()
        return ordered.compactMap { _, item in
            seen.insert(item.id).inserted ? item : nil
        }
    }

    static func heatmap(_ source: [LivelineHeatmapCell]) -> [LivelineHeatmapCell] {
        if isCellOrdered(source) { return source }

        let normalized = source.enumerated().compactMap { offset, cell -> (offset: Int, cell: LivelineHeatmapCell)? in
            guard let time = LivelineScalar.time(cell.time), cell.value.isFinite else { return nil }
            return (
                offset,
                LivelineHeatmapCell(
                    time: time,
                    row: min(max(cell.row, 0), LivelineScalar.maximumDiscreteIndex),
                    value: LivelineScalar.value(cell.value, fallback: 0)
                )
            )
        }
        .sorted { lhs, rhs in
            if lhs.cell.time != rhs.cell.time { return lhs.cell.time < rhs.cell.time }
            if lhs.cell.row != rhs.cell.row { return lhs.cell.row < rhs.cell.row }
            return lhs.offset < rhs.offset
        }

        var result: [LivelineHeatmapCell] = []
        result.reserveCapacity(normalized.count)
        for item in normalized {
            if let last = result.last, last.time == item.cell.time, last.row == item.cell.row {
                result[result.count - 1] = item.cell
            } else {
                result.append(item.cell)
            }
        }
        return result
    }

    /// Heatmap twin of `isTimeOrdered`: cells already climb by time then row
    /// with no duplicate coordinate and no repair to apply.
    private static func isCellOrdered(_ source: [LivelineHeatmapCell]) -> Bool {
        var previous: LivelineHeatmapCell?
        for cell in source {
            guard let time = LivelineScalar.time(cell.time),
                  time == cell.time,
                  cell.value.isFinite,
                  LivelineScalar.value(cell.value, fallback: 0) == cell.value,
                  cell.row >= 0,
                  cell.row <= LivelineScalar.maximumDiscreteIndex
            else {
                return false
            }
            if let previous, (cell.time, cell.row) <= (previous.time, previous.row) { return false }
            previous = cell
        }
        return true
    }

    static func radar(_ source: [LivelineRadarPoint]) -> [LivelineRadarPoint] {
        var seen = Set<String>()
        return source.compactMap { point in
            guard !point.label.isEmpty, point.value.isFinite, seen.insert(point.label).inserted else { return nil }
            return LivelineRadarPoint(label: point.label, value: LivelineScalar.value(point.value, fallback: 0))
        }
    }

    /// Raw samples for a histogram: only the non-finite ones are dropped, since
    /// binning does not care about order.
    static func samples(_ source: [Double]) -> [Double] {
        source.allSatisfy(\.isFinite) ? source : source.filter(\.isFinite)
    }

    static func categories(_ source: [LivelineCategoryValue]) -> [LivelineCategoryValue] {
        var seen = Set<String>()
        return source.compactMap { entry in
            guard !entry.id.isEmpty, entry.value.isFinite, seen.insert(entry.id).inserted else { return nil }
            return LivelineCategoryValue(
                id: entry.id,
                label: entry.label,
                value: LivelineScalar.value(entry.value, fallback: 0)
            )
        }
    }

    static func series(_ source: [LivelineSeries]) -> [LivelineSeries] {
        if isSeriesNormalized(source) { return source }

        var seen = Set<String>()
        return source.compactMap { entry in
            guard !entry.id.isEmpty, seen.insert(entry.id).inserted else { return nil }
            let data = points(entry.data)
            return LivelineSeries(
                id: entry.id,
                data: data,
                value: LivelineScalar.value(entry.value, fallback: data.last?.value ?? 0),
                color: entry.color,
                label: entry.label
            )
        }
    }

    static func timed<Element: LivelineTimedDatum & Equatable>(
        _ source: [Element],
        normalize: (Element) -> Element?
    ) -> [Element] {
        if isTimeOrdered(source, normalize: normalize) { return source }

        let normalized = source.enumerated().compactMap { offset, element -> (offset: Int, element: Element)? in
            guard let element = normalize(element), element.time.isFinite else { return nil }
            return (offset, element)
        }
        .sorted {
            $0.element.time == $1.element.time
                ? $0.offset < $1.offset
                : $0.element.time < $1.element.time
        }

        var result: [Element] = []
        result.reserveCapacity(normalized.count)
        for item in normalized {
            if result.last?.time == item.element.time {
                result[result.count - 1] = item.element
            } else {
                result.append(item.element)
            }
        }
        return result
    }

    /// Every entry keeps a unique non-empty identifier, a finite value, and
    /// samples that `points` would return untouched.
    private static func isSeriesNormalized(_ source: [LivelineSeries]) -> Bool {
        var seen = Set<String>()
        seen.reserveCapacity(source.count)
        for entry in source {
            guard !entry.id.isEmpty,
                  seen.insert(entry.id).inserted,
                  LivelineScalar.value(entry.value, fallback: entry.data.last?.value ?? 0) == entry.value,
                  points(entry.data).livelineSharesStorage(with: entry.data)
            else {
                return false
            }
        }
        return true
    }

    /// Single pass over the input: every sample survives normalization
    /// unchanged and the times already climb strictly. Realtime feeds almost
    /// always land here, which lets the caller's buffer be reused instead of
    /// paying for a sort and two intermediate arrays on every render.
    private static func isTimeOrdered<Element: LivelineTimedDatum & Equatable>(
        _ source: [Element],
        normalize: (Element) -> Element?
    ) -> Bool {
        var previousTime: TimeInterval?
        for element in source {
            guard let normalized = normalize(element), normalized == element else { return false }
            if let previousTime, element.time <= previousTime { return false }
            previousTime = element.time
        }
        return true
    }
}
