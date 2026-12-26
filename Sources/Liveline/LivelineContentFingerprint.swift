import Foundation

/// Cheap stand-in for an array's contents: the backing buffer plus where its
/// endpoints sit (their times, for timed samples) and the last value. Matching
/// shapes mean the elements are the same array, without walking them.
struct LivelineDataShape: Equatable {
    var storage: UInt
    var count: Int
    var first: Double
    var last: Double
    var lastValue: Double

    init<Element>(
        _ array: [Element],
        first: Double = 0,
        last: Double = 0,
        lastValue: Double = 0
    ) {
        storage = array.livelineStorageIdentity
        count = array.count
        self.first = first
        self.last = last
        self.lastValue = lastValue
    }
}

extension Array where Element: LivelineTimedDatum {
    func livelineShape(lastValue: Double = 0) -> LivelineDataShape {
        LivelineDataShape(self, first: first?.time ?? 0, last: last?.time ?? 0, lastValue: lastValue)
    }
}

/// Identity of everything a chart's content holds that anything derived from
/// it can read: data, the values beside it, and the style fields that change
/// what is derived. Equal fingerprints mean derived results can be reused.
struct LivelineContentFingerprint: Equatable {
    /// Keep samples in their original arrays. Array equality can
    /// skip shared storage and still compare separately allocated copies by value.
    enum Samples: Equatable {
        case ganttTasks([LivelineGanttTask])
        case points([LivelinePoint])
        case candles([LivelineCandle])
        case candlesWithVolume([LivelineCandleVolume])
        case priceLevels([LivelinePriceVolume])
        case orderBook([LivelineOrderBookLevel])
    }

    var kind: LivelineChartKind
    var shapes: [LivelineDataShape] = []
    var hierarchy: LivelineHierarchyFingerprint? = nil
    var identifiers: [String] = []
    var variants: [Double] = []
    var samples: Samples? = nil
}

extension LivelineChartContent {
    var fingerprint: LivelineContentFingerprint {
        switch self {
        case let .advanced(chart):
            return chart.accessibilityCacheDescriptor

        case let .line(data, value):
            return .init(kind: .line, shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)], variants: [value])

        case let .bars(data, style):
            return .init(kind: .bars, shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)], variants: [style.resolvedBaseline])

        case let .range(data, _):
            return .init(
                kind: .range,
                shapes: [data.livelineShape(lastValue: data.last?.upper ?? 0)],
                variants: [data.last?.lower ?? 0]
            )

        case let .scatter(data, value, _):
            return .init(kind: .scatter, shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)], variants: [value])

        case let .steps(data, value, style):
            return .init(
                kind: .steps,
                shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)],
                identifiers: [style.position.rawValue],
                variants: [value]
            )

        case let .lollipops(data, style):
            return .init(kind: .lollipops, shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)], variants: [style.resolvedBaseline])

        case let .bubbles(data, _):
            return .init(
                kind: .bubbles,
                shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)],
                variants: [data.last?.magnitude ?? 0]
            )

        case let .boxPlots(data, _):
            return .init(kind: .boxPlots, shapes: [data.livelineShape(lastValue: data.last?.median ?? 0)])

        case let .waterfall(data, style):
            return .init(kind: .waterfall, shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)], variants: [style.resolvedInitialValue])

        case let .errorBars(data, _):
            return .init(
                kind: .errorBars,
                shapes: [data.livelineShape(lastValue: data.last?.upper ?? 0)],
                variants: [data.last?.value ?? 0]
            )

        case let .dumbbells(data, _):
            return .init(kind: .dumbbells, shapes: [data.livelineShape(lastValue: data.last?.end ?? 0)])

        case let .stackedBars(data, style):
            return .init(
                kind: .stackedBars,
                shapes: [data.livelineShape(lastValue: LivelineMath.stackedPrimaryValue(point: data.last, mode: style.mode))],
                identifiers: [style.mode.rawValue]
            )

        case let .stackedAreas(data, style):
            return .init(
                kind: .stackedAreas,
                shapes: [data.livelineShape(lastValue: LivelineMath.stackedPrimaryValue(point: data.last, mode: style.mode))],
                identifiers: [style.mode.rawValue, style.baseline.rawValue]
            )

        case let .timeline(data, _):
            return .init(
                kind: .timeline,
                shapes: [LivelineDataShape(data, first: data.first?.start ?? 0, last: data.last?.end ?? 0)],
                identifiers: [data.last?.label ?? ""]
            )

        case let .heatmap(data, style):
            return .init(kind: .heatmap, shapes: [data.livelineShape(lastValue: data.last?.value ?? 0)], identifiers: style.rowLabels)

        // Category data is small and is usually rebuilt in place with the same
        // count, so it is keyed by its full contents rather than by a shape.
        case let .radar(data, style):
            let range = style.resolvedRange
            return .init(
                kind: .radar,
                identifiers: data.map(\.label),
                variants: data.map(\.value) + [range.lowerBound, range.upperBound]
            )

        case let .donut(data, _):
            return .init(kind: .donut, identifiers: data.flatMap { [$0.id, $0.label] }, variants: data.map(\.value))

        case let .funnel(data, _):
            return .init(kind: .funnel, identifiers: data.flatMap { [$0.id, $0.label] }, variants: data.map(\.value))

        case let .gauge(value, range, style):
            return .init(kind: .gauge, variants: [value, range.lowerBound, range.upperBound, style.resolvedTarget ?? .infinity])

        case let .histogram(values, style):
            return .init(
                kind: .histogram,
                shapes: [LivelineDataShape(values, first: values.first ?? 0, last: values.last ?? 0)],
                identifiers: [style.binning.cacheIdentifier]
            )

        case let .bullet(style):
            let range = style.resolvedAxisRange
            return .init(
                kind: .bullet,
                identifiers: [style.label ?? ""] + style.resolvedRanges.map { $0.label ?? "" },
                variants: [
                    style.resolvedMeasure,
                    style.resolvedTarget ?? .infinity,
                    range.lowerBound,
                    range.upperBound,
                    style.label.presence,
                ] + style.resolvedRanges.flatMap { [$0.value, $0.label.presence] }
            )

        case let .treemap(nodes, style):
            return .init(kind: .treemap, hierarchy: .treemap(nodes, showsValues: style.showsValues))

        case let .sunburst(nodes, style):
            return .init(kind: .sunburst, hierarchy: .sunburst(nodes, showsValues: style.showsValues))

        case let .sankey(links, _):
            return .init(
                kind: .sankey,
                identifiers: links.flatMap { [$0.source, $0.target] },
                variants: links.map(\.value)
            )

        case let .candle(data, value, candles, candleWidth, liveCandle, lineData, lineValue):
            return .init(
                kind: .candle,
                shapes: [
                    data.livelineShape(lastValue: data.last?.value ?? 0),
                    candles.livelineShape(lastValue: candles.last?.close ?? 0),
                    lineData.livelineShape(lastValue: lineData.last?.value ?? 0),
                ],
                variants: [
                    value,
                    candleWidth,
                    lineValue ?? .infinity,
                    liveCandle?.time ?? .infinity,
                    liveCandle?.open ?? .infinity,
                    liveCandle?.high ?? .infinity,
                    liveCandle?.low ?? .infinity,
                    liveCandle?.close ?? .infinity,
                ]
            )

        case let .series(series):
            return .init(
                kind: .series,
                shapes: series.map { $0.data.livelineShape(lastValue: $0.value) },
                identifiers: series.flatMap { [$0.id, $0.label ?? ""] },
                variants: series.map { $0.label.presence }
            )
        }
    }
}

/// Retain the roots so a nested edit must copy their storage and an old
/// buffer address cannot be recycled while the fingerprint is live.
enum LivelineHierarchyFingerprint: Equatable {
    case treemap([LivelineTreemapNode], showsValues: Bool)
    case sunburst([LivelineSunburstNode], showsValues: Bool)

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case let (.treemap(a, showA), .treemap(b, showB)):
            return showA == showB && a.matchesHierarchy(b)
        case let (.sunburst(a, showA), .sunburst(b, showB)):
            return showA == showB && a.matchesHierarchy(b)
        default:
            return false
        }
    }
}

private protocol LivelineHierarchyNode {
    var id: String { get }
    var label: String { get }
    var resolvedValue: Double { get }
    var children: [Self] { get }
}

extension LivelineTreemapNode: LivelineHierarchyNode {}
extension LivelineSunburstNode: LivelineHierarchyNode {}

private extension Array where Element: LivelineHierarchyNode {
    func matchesHierarchy(_ other: Self) -> Bool {
        if livelineSharesStorage(with: other) { return true }
        // Compare rebuilt trees one parent at a time. Equal ordered child
        // weights imply equal parent totals, including folded descendants.
        return elementsEqual(other) { a, b in
            guard a.id == b.id, a.label == b.label, a.children.count == b.children.count else { return false }
            if a.children.isEmpty { return a.resolvedValue == b.resolvedValue }
            return a.children.livelineSharesStorage(with: b.children) || a.children.elementsEqual(b.children) {
                $0.id == $1.id && $0.label == $1.label && $0.resolvedValue == $1.resolvedValue
            }
        }
    }
}

private extension Optional where Wrapped == String {
    /// Tells a missing label from an empty one: readers fall back to a
    /// default for `nil` but show `""` as it is.
    var presence: Double { self == nil ? 0 : 1 }
}
