import Foundation

struct LivelineAccessibilityEntry: Equatable {
    var id: String
    var label: String
    var value: String
}

enum LivelineAccessibilityAdjustment {
    case increment
    case decrement
}

/// Resolve the selected entry with the current view's formatters before
/// entering the timeline. Frames can read the same text without formatting.
struct LivelineAccessibilityPresentation {
    let model: LivelineChartAccessibilityModel
    let spokenValue: String
}

/// A compact, adjustable accessibility representation for the Canvas-backed
/// chart. VoiceOver users hear the chart summary first and can then swipe up
/// or down to inspect every supplied datum without relying on visual scrubbing.
struct LivelineChartAccessibilityModel: Equatable {
    var label: String
    var summary: String
    var entries: LivelineAccessibilityEntries
    var entryCount: Int
    var isLoading = false

    var hint: String {
        if isLoading {
            return LivelineStrings.accessibilityHintLoading
        }
        return entryCount == 0
            ? LivelineStrings.accessibilityHintEmpty
            : LivelineStrings.accessibilityHintAdjustable
    }

    func value(at index: Int?) -> String {
        guard let index, entries.indices.contains(index) else {
            guard entryCount > 0 else { return summary }
            let count = entryCount == 1
                ? LivelineStrings.accessibilityCountOne
                : String(format: LivelineStrings.accessibilityCountOtherFormat, entryCount)
            return String(format: LivelineStrings.accessibilitySummaryWithCountFormat, summary, count)
        }
        let entry = entries[index]
        return String(
            format: LivelineStrings.accessibilityEntryFormat,
            entry.label,
            entry.value,
            index + 1,
            entryCount
        )
    }

    func adjustedIndex(
        from current: Int?,
        direction: LivelineAccessibilityAdjustment
    ) -> Int? {
        guard entryCount > 0 else { return nil }
        switch direction {
        case .increment:
            return min((current ?? -1) + 1, entryCount - 1)
        case .decrement:
            return max((current ?? entryCount) - 1, 0)
        }
    }

    static func make(
        content: LivelineChartContent,
        semantics: LivelineChartSemantics,
        configuration: LivelineChartConfiguration,
        hiddenSeries: Set<String>,
        includeEntries: Bool = true
    ) -> LivelineChartAccessibilityModel {
        if configuration.loading {
            return LivelineChartAccessibilityModel(
                label: semantics.identity.kind.accessibilityLabel,
                summary: LivelineStrings.accessibilitySummaryLoading,
                entries: .init(),
                entryCount: 0,
                isLoading: true
            )
        }

        var entries = LivelineAccessibilityEntries()

        func appendPoints(_ points: [LivelinePoint], prefix: String? = nil) {
            entries.append(points) { index, point, format in
                let time = format.time(point.time)
                return LivelineAccessibilityEntry(
                    id: "\(prefix ?? "point")-\(point.time)-\(index)",
                    label: [prefix, time].compactMap { $0 }.joined(separator: ", "),
                    value: format.value(point.value)
                )
            }
        }

        func appendStacks(
            _ data: [LivelineStackedPoint],
            mode: LivelineStackMode
        ) {
            entries.append(data) { index, point, format in
                let signedValues = LivelineMath.stackedLayerValues(point: point, mode: mode)
                let values = signedValues.enumerated()
                    .map {
                        String(
                            format: LivelineStrings.accessibilityStackedSeriesFormat,
                            $0.offset + 1,
                            format.value($0.element)
                        )
                    }
                    .joined(separator: ", ")
                return LivelineAccessibilityEntry(
                    id: "stack-\(point.time)-\(index)",
                    label: format.time(point.time),
                    value: String(
                        format: LivelineStrings.accessibilityStackedValueFormat,
                        values,
                        format.value(signedValues.reduce(0, +))
                    )
                )
            }
        }

        switch includeEntries ? content : nil {
        case let .line(data, _),
             let .bars(data, _),
             let .scatter(data, _, _),
             let .steps(data, _, _),
             let .lollipops(data, _):
            appendPoints(data)

        case let .range(data, _):
            entries.append(data) { index, point, format in
                LivelineAccessibilityEntry(
                    id: "range-\(point.time)-\(index)",
                    label: format.time(point.time),
                    value: String(
                        format: LivelineStrings.accessibilityRangeValueFormat,
                        format.value(point.lower),
                        format.value(point.upper)
                    )
                )
            }

        case let .bubbles(data, _):
            entries.append(data) { index, point, format in
                LivelineAccessibilityEntry(
                    id: "bubble-\(point.time)-\(index)",
                    label: format.time(point.time),
                    value: String(
                        format: LivelineStrings.accessibilityBubbleValueFormat,
                        format.value(point.value),
                        format.value(point.magnitude)
                    )
                )
            }

        case let .boxPlots(data, _):
            entries.append(data) { index, point, format in
                LivelineAccessibilityEntry(
                    id: "box-\(point.time)-\(index)",
                    label: format.time(point.time),
                    value: [
                        String(format: LivelineStrings.accessibilityBoxMinimumFormat, format.value(point.minimum)),
                        String(format: LivelineStrings.accessibilityBoxLowerQuartileFormat, format.value(point.lowerQuartile)),
                        String(format: LivelineStrings.accessibilityBoxMedianFormat, format.value(point.median)),
                        String(format: LivelineStrings.accessibilityBoxUpperQuartileFormat, format.value(point.upperQuartile)),
                        String(format: LivelineStrings.accessibilityBoxMaximumFormat, format.value(point.maximum)),
                    ].joined(separator: ", ")
                )
            }

        case let .waterfall(data, style):
            let segments = LivelineMath.waterfallSegments(points: data, initialValue: style.resolvedInitialValue)
            entries.append(segments) { index, segment, format in
                LivelineAccessibilityEntry(
                    id: "waterfall-\(segment.time)-\(index)",
                    label: format.time(segment.time),
                    value: String(
                        format: LivelineStrings.accessibilityWaterfallValueFormat,
                        format.value(segment.delta),
                        format.value(segment.end)
                    )
                )
            }

        case let .errorBars(data, _):
            entries.append(data) { index, point, format in
                LivelineAccessibilityEntry(
                    id: "error-\(point.time)-\(index)",
                    label: format.time(point.time),
                    value: String(
                        format: LivelineStrings.accessibilityErrorBarValueFormat,
                        format.value(point.value),
                        format.value(point.lower),
                        format.value(point.upper)
                    )
                )
            }

        case let .dumbbells(data, _):
            entries.append(data) { index, point, format in
                LivelineAccessibilityEntry(
                    id: "dumbbell-\(point.time)-\(index)",
                    label: format.time(point.time),
                    value: String(
                        format: LivelineStrings.accessibilityDumbbellValueFormat,
                        format.value(point.start),
                        format.value(point.end)
                    )
                )
            }

        case let .stackedBars(data, style):
            appendStacks(data, mode: style.mode)

        case let .stackedAreas(data, style):
            appendStacks(data, mode: style.mode)

        case let .timeline(data, _):
            entries.append(data) { _, item, format in
                LivelineAccessibilityEntry(
                    id: item.id,
                    label: item.label,
                    value: String(
                        format: LivelineStrings.accessibilityTimelineValueFormat,
                        format.time(item.start),
                        format.time(item.end),
                        format.value(item.end - item.start)
                    )
                )
            }

        case let .heatmap(data, style):
            entries.append(data) { index, cell, format in
                LivelineAccessibilityEntry(
                    id: "heatmap-\(cell.id)-\(index)",
                    label: String(
                        format: LivelineStrings.accessibilityHeatmapLabelFormat,
                        style.rowName(cell.row),
                        format.time(cell.time)
                    ),
                    value: format.value(cell.value)
                )
            }

        case let .radar(data, _):
            entries.append(data.livelineDrawable) { index, point, format in
                LivelineAccessibilityEntry(
                    id: "radar-\(point.id)-\(index)",
                    label: point.label,
                    value: format.value(point.value)
                )
            }

        case let .donut(data, _):
            let positive = data.livelinePositive
            let total = positive.reduce(0) { $0 + $1.value }
            entries.append(positive) { index, entry, format in
                LivelineAccessibilityEntry(
                    id: "donut-\(entry.id)-\(index)",
                    label: entry.label,
                    value: shareDescription(entry.value, total: total, formatValue: format.value)
                )
            }

        case let .gauge(value, range, style):
            entries.append([value]) { _, value, format in
                var valueDescription = format.value(value)
                if let target = style.resolvedTarget {
                    valueDescription = String(
                        format: LivelineStrings.accessibilityGaugeTargetFormat,
                        valueDescription,
                        format.value(target)
                    )
                }
                return LivelineAccessibilityEntry(
                    id: "gauge",
                    label: LivelineStrings.labelGaugeValue,
                    value: String(
                        format: LivelineStrings.accessibilityGaugeValueFormat,
                        valueDescription,
                        format.value(range.lowerBound),
                        format.value(range.upperBound)
                    )
                )
            }

        case let .funnel(data, _):
            entries.append(data.livelinePositive) { index, entry, format in
                LivelineAccessibilityEntry(
                    id: "funnel-\(entry.id)-\(index)",
                    label: entry.label,
                    value: format.value(entry.value)
                )
            }

        case let .histogram(values, style):
            entries.append(LivelineMath.histogramBins(values: values, binning: style.binning)) { index, bin, format in
                LivelineAccessibilityEntry(
                    id: "histogram-\(index)-\(bin.lowerBound)",
                    label: String(
                        format: LivelineStrings.labelBinRangeFormat,
                        format.value(bin.lowerBound),
                        format.value(bin.upperBound)
                    ),
                    value: String(format: LivelineStrings.labelSampleCountFormat, bin.count)
                )
            }

        case let .bullet(style):
            entries.append([style]) { _, style, format in
                LivelineAccessibilityEntry(
                    id: "bullet-measure",
                    label: style.label ?? LivelineStrings.labelMeasure,
                    value: bulletSummary(style: style, formatValue: format.value)
                )
            }
            entries.append(style.resolvedRanges) { index, range, format in
                LivelineAccessibilityEntry(
                    id: "bullet-band-\(index)-\(range.value)",
                    label: range.label ?? String(format: LivelineStrings.labelBandFormat, index + 1),
                    value: String(
                        format: LivelineStrings.accessibilityBulletBandValueFormat,
                        format.value(range.value)
                    )
                )
            }

        case let .treemap(nodes, _):
            let cells = treemapCells(nodes)
            let total = cells.reduce(0) { $0 + $1.value }
            entries.append(cells) { index, cell, format in
                LivelineAccessibilityEntry(
                    id: "treemap-\(cell.id)-\(index)",
                    label: cell.label,
                    value: shareDescription(cell.value, total: total, formatValue: format.value)
                )
            }

        case let .sunburst(nodes, _):
            let cells = sunburstCells(nodes)
            let total = nodes.reduce(0) { $0 + $1.resolvedValue }
            entries.append(cells) { index, cell, format in
                LivelineAccessibilityEntry(
                    id: "sunburst-\(cell.id)-\(index)",
                    label: cell.label,
                    value: shareDescription(cell.value, total: total, formatValue: format.value)
                )
            }

        case let .sankey(links, _):
            let graph = LivelineMath.sankeyGraph(links: links)
            entries.append(graph.links) { index, link, format in
                LivelineAccessibilityEntry(
                    id: "sankey-\(link.linkIndex)-\(index)",
                    label: graph.routeLabel(link),
                    value: format.value(link.value)
                )
            }

        case let .advanced(content):
            if !content.isEmpty { content.appendAccessibilityEntries(to: &entries) }

        case let .candle(data, _, candles, _, liveCandle, lineData, _):
            if configuration.lineMode, !lineData.isEmpty {
                appendPoints(lineData)
            } else if !candles.isEmpty || liveCandle != nil {
                entries.append(LivelineMath.candles(candles, including: liveCandle)) { index, candle, format in
                    LivelineAccessibilityEntry(
                        id: "candle-\(candle.time)-\(index)",
                        label: format.time(candle.time),
                        value: String(
                            format: LivelineStrings.accessibilityCandleValueFormat,
                            format.value(candle.open),
                            format.value(candle.high),
                            format.value(candle.low),
                            format.value(candle.close)
                        )
                    )
                }
            } else {
                appendPoints(data)
            }

        case let .series(series):
            for entry in series.livelineRenderable(hiding: hiddenSeries) {
                appendPoints(entry.data, prefix: entry.label ?? entry.id)
            }

        case nil:
            break
        }
        if !entries.isEmpty { entries.formatting = configuration.formatting }
        let entryCount = includeEntries
            ? entries.count
            : accessibleEntryCount(
                content: content,
                configuration: configuration,
                hiddenSeries: hiddenSeries
            )

        let summary: String
        if entryCount == 0 {
            summary = configuration.emptyText
        } else if let sampleCountText = semantics.sampleCountText {
            summary = sampleCountText
        } else {
            let format: String
            switch semantics.momentum {
            case .up:
                format = LivelineStrings.accessibilityCurrentValueUpFormat
            case .down:
                format = LivelineStrings.accessibilityCurrentValueDownFormat
            case .flat:
                format = LivelineStrings.accessibilityCurrentValueFormat
            }
            summary = String(format: format, configuration.formatValue(semantics.currentValue))
        }

        return LivelineChartAccessibilityModel(
            label: semantics.identity.kind.accessibilityLabel,
            summary: summary,
            entries: entries,
            entryCount: entryCount
        )
    }

    /// "72 of target 80, in 'good' range" — the one phrase a bullet chart is
    /// read for, assembled from whichever of the three parts the caller gave.
    static func bulletSummary(
        style: LivelineBulletStyle,
        formatValue: (Double) -> String
    ) -> String {
        var summary = formatValue(style.resolvedMeasure)
        if let target = style.resolvedTarget {
            summary = String(
                format: LivelineStrings.accessibilityBulletTargetFormat,
                summary,
                formatValue(target)
            )
        }
        if let band = style.containingRange, let label = band.label, !label.isEmpty {
            summary = String(
                format: LivelineStrings.accessibilityBulletRangeFormat,
                summary,
                label
            )
        }
        return summary
    }

    /// The drawn cells of a treemap: a node's children when it has any, the
    /// node itself otherwise, with zero-weight entries dropped exactly as the
    /// layout drops them.
    static func treemapCells(_ nodes: [LivelineTreemapNode]) -> [(id: String, label: String, value: Double)] {
        nodes.flatMap { node -> [(id: String, label: String, value: Double)] in
            guard node.children.isEmpty else {
                return node.children
                    .filter { $0.resolvedValue > 0 }
                    .map { (id: "\(node.id)-\($0.id)", label: $0.label, value: $0.resolvedValue) }
            }
            guard node.resolvedValue > 0 else { return [] }
            return [(id: node.id, label: node.label, value: node.resolvedValue)]
        }
    }

    /// Both rings of a sunburst, outer ring immediately after the parent it
    /// subdivides, which is the order a VoiceOver reader swipes through.
    static func sunburstCells(_ nodes: [LivelineSunburstNode]) -> [(id: String, label: String, value: Double)] {
        nodes.flatMap { node -> [(id: String, label: String, value: Double)] in
            guard node.resolvedValue > 0 else { return [] }
            return [(id: node.id, label: node.label, value: node.resolvedValue)]
                + node.children
                    .filter { $0.resolvedValue > 0 }
                    .map { (id: "\(node.id)-\($0.id)", label: $0.label, value: $0.resolvedValue) }
        }
    }

    /// "12, 30.0 percent" — the value alongside its share of the whole, the
    /// same phrasing a donut segment is read with.
    static func shareDescription(
        _ value: Double,
        total: Double,
        formatValue: (Double) -> String
    ) -> String {
        guard total > 0 else { return formatValue(value) }
        return String(
            format: LivelineStrings.accessibilityDonutValueFormat,
            formatValue(value),
            LivelineFormatters.share(value / total * 100)
        )
    }

    private static func accessibleEntryCount(
        content: LivelineChartContent,
        configuration: LivelineChartConfiguration,
        hiddenSeries: Set<String>
    ) -> Int {
        switch content {
        case let .line(data, _), let .bars(data, _), let .scatter(data, _, _),
             let .steps(data, _, _), let .lollipops(data, _), let .waterfall(data, _):
            return data.count
        case let .range(data, _):
            return data.count
        case let .bubbles(data, _):
            return data.count
        case let .boxPlots(data, _):
            return data.count
        case let .errorBars(data, _):
            return data.count
        case let .dumbbells(data, _):
            return data.count
        case let .stackedBars(data, _), let .stackedAreas(data, _):
            return data.count
        case let .timeline(data, _):
            return data.count
        case let .heatmap(data, _):
            return data.count
        case let .radar(data, _):
            return data.livelineDrawable.count
        case let .donut(data, _), let .funnel(data, _):
            return data.livelinePositive.count
        case .gauge:
            return 1
        case let .histogram(values, style):
            return LivelineMath.histogramBins(values: values, binning: style.binning).count
        case let .bullet(style):
            return 1 + style.resolvedRanges.count
        case let .treemap(nodes, _):
            return treemapCells(nodes).count
        case let .sunburst(nodes, _):
            return sunburstCells(nodes).count
        case let .sankey(links, _):
            return LivelineMath.sankeyGraph(links: links).links.count
        case let .advanced(content):
            return content.isEmpty ? 0 : content.accessibilityEntryCount
        case let .candle(data, _, candles, _, liveCandle, lineData, _):
            if configuration.lineMode, !lineData.isEmpty {
                return lineData.count
            }
            guard let liveCandle else {
                return candles.isEmpty ? data.count : candles.count
            }
            // A matching time replaces one candle, even among duplicates. Search
            // from the end to catch revisions to the latest candle immediately.
            let isRevision = candles.lastIndex(where: { $0.time == liveCandle.time }) != nil
            return isRevision ? candles.count : candles.count + 1
        case let .series(series):
            return series.livelineRenderable(hiding: hiddenSeries).reduce(0) { $0 + $1.data.count }
        }
    }
}

/// Identity of everything `LivelineChartAccessibilityModel.make` reads. Hover
/// lives in view state, so the body re-evaluates on every pointer move: a
/// matching key means the previous model is still correct and the dataset does
/// not have to be reformatted. Formatters are closures and cannot be compared,
/// so they are represented by what they produce for a fixed probe.
struct LivelineAccessibilityModelKey: Equatable {
    var content: LivelineContentFingerprint
    var hiddenSeries: Set<String>
    var includeEntries: Bool
    var loading: Bool
    var lineMode: Bool
    var emptyText: String
    var currentValue: Double
    var momentum: LivelineMomentum
    var formatterProbe: [String]

    static func make(
        content: LivelineChartContent,
        semantics: LivelineChartSemantics,
        configuration: LivelineChartConfiguration,
        hiddenSeries: Set<String>,
        includeEntries: Bool
    ) -> LivelineAccessibilityModelKey {
        LivelineAccessibilityModelKey(
            content: content.fingerprint,
            hiddenSeries: hiddenSeries,
            includeEntries: includeEntries,
            loading: configuration.loading,
            lineMode: configuration.lineMode,
            emptyText: configuration.emptyText,
            currentValue: semantics.currentValue,
            momentum: semantics.momentum,
            formatterProbe: [
                configuration.formatValue(0),
                configuration.formatValue(1234.5678),
                configuration.formatValue(-9876.54321),
                configuration.formatTime(0),
                configuration.formatTime(1_700_000_000),
            ]
        )
    }
}

private extension LivelineChartKind {
    var accessibilityLabel: String {
        switch self {
        case .line: return LivelineStrings.chartKindLine
        case .bars: return LivelineStrings.chartKindBars
        case .range: return LivelineStrings.chartKindRange
        case .scatter: return LivelineStrings.chartKindScatter
        case .steps: return LivelineStrings.chartKindSteps
        case .lollipops: return LivelineStrings.chartKindLollipops
        case .bubbles: return LivelineStrings.chartKindBubbles
        case .boxPlots: return LivelineStrings.chartKindBoxPlots
        case .waterfall: return LivelineStrings.chartKindWaterfall
        case .errorBars: return LivelineStrings.chartKindErrorBars
        case .dumbbells: return LivelineStrings.chartKindDumbbells
        case .stackedBars: return LivelineStrings.chartKindStackedBars
        case .stackedAreas: return LivelineStrings.chartKindStackedAreas
        case .timeline: return LivelineStrings.chartKindTimeline
        case .heatmap: return LivelineStrings.chartKindHeatmap
        case .radar: return LivelineStrings.chartKindRadar
        case .donut: return LivelineStrings.chartKindDonut
        case .gauge: return LivelineStrings.chartKindGauge
        case .funnel: return LivelineStrings.chartKindFunnel
        case .histogram: return LivelineStrings.chartKindHistogram
        case .bullet: return LivelineStrings.chartKindBullet
        case .treemap: return LivelineStrings.chartKindTreemap
        case .sunburst: return LivelineStrings.chartKindSunburst
        case .sankey: return LivelineStrings.chartKindSankey
        case .ecdf: return LivelineStrings.chartKindECDF
        case .stripPlot: return LivelineStrings.chartKindStripPlot
        case .violin: return LivelineStrings.chartKindViolin
        case .ridgeline: return LivelineStrings.chartKindRidgeline
        case .calendarHeatmap: return LivelineStrings.chartKindCalendarHeatmap
        case .gantt: return LivelineStrings.chartKindGantt
        case .chord: return LivelineStrings.chartKindChord
        case .parallelCoordinates: return LivelineStrings.chartKindParallelCoordinates
        case .hexbin: return LivelineStrings.chartKindHexbin
        case .bump: return LivelineStrings.chartKindBump
        case .horizon: return LivelineStrings.chartKindHorizon
        case .marimekko: return LivelineStrings.chartKindMarimekko
        case .polarArea: return LivelineStrings.chartKindPolarArea
        case .network: return LivelineStrings.chartKindNetwork
        case .contour: return LivelineStrings.chartKindContour
        case .ternary: return LivelineStrings.chartKindTernary
        case .waffle: return LivelineStrings.chartKindWaffle
        case .volumeProfile: return LivelineStrings.chartKindVolumeProfile
        case .renko: return LivelineStrings.chartKindRenko
        case .heikinAshi: return LivelineStrings.chartKindHeikinAshi
        case .marketDepth: return LivelineStrings.chartKindMarketDepth
        case .ohlcVolume: return LivelineStrings.chartKindOHLCVolume
        case .pointAndFigure: return LivelineStrings.chartKindPointAndFigure
        case .candle: return LivelineStrings.chartKindCandle
        case .series: return LivelineStrings.chartKindSeries
        }
    }
}
