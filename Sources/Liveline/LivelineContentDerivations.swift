import Foundation

// Facts about a chart family's data that preparation, drawing, hover,
// accessibility, and the audio graph all depend on. Each is defined once here
// so those readers cannot disagree about what the chart shows.

extension LivelineRenderer {
    /// How far before the left edge samples still count as in the window. A
    /// line whose samples are further apart is carried in by the last one
    /// before the edge, which is drawn but never counted.
    static let sampleLookbehind: TimeInterval = 2

    /// Samples kept for range and hover when nothing falls inside the window,
    /// so a chart whose data has scrolled out still has a value range.
    static let fallbackSampleCount = 8

    static func sampleRange(leftEdge: TimeInterval, rightEdge: TimeInterval) -> ClosedRange<TimeInterval> {
        (leftEdge - sampleLookbehind)...rightEdge
    }
}

extension Array where Element == LivelinePoint {
    /// The sample that carries a line in over `leftEdge`, unless the samples
    /// read just before the edge already do.
    func livelineCarriedIn(over leftEdge: TimeInterval) -> LivelinePoint? {
        livelineLast(before: leftEdge).flatMap {
            $0.time < leftEdge - LivelineRenderer.sampleLookbehind ? $0 : nil
        }
    }

    /// The samples to interpolate a line's value from anywhere in `range`. Past
    /// the newest sample the line holds the live value, when there is one.
    func livelineLine(across range: ClosedRange<TimeInterval>, liveValue: Double?) -> [LivelinePoint] {
        if let liveValue, let last, last.time < range.lowerBound {
            return [LivelinePoint(time: range.lowerBound, value: liveValue)]
        }
        return livelineConnected(across: range)
    }

    /// The samples `drawLine` curves a line through, live value included.
    func livelineCurve(across range: ClosedRange<TimeInterval>, liveValue: Double?) -> [LivelinePoint] {
        let sampleRange = LivelineRenderer.sampleRange(leftEdge: range.lowerBound, rightEdge: range.upperBound)
        var curve = (livelineCarriedIn(over: range.lowerBound).map { [$0] } ?? []) + livelineVisible(in: sampleRange)
        if let liveValue, let newest = curve.indices.last {
            curve[newest].value = liveValue
            curve.append(LivelinePoint(time: range.upperBound, value: liveValue))
        } else if let next = livelineFirst(after: range.upperBound) {
            curve.append(next)
        }
        return curve
    }
}

extension LivelineSeries {
    /// Whether the line shows in `range`, even with only one sample there or
    /// none: it runs from its first sample to its last, or on to the live value.
    func livelineCrosses(_ range: ClosedRange<TimeInterval>, includesLiveValue: Bool) -> Bool {
        guard livelineIsRenderable, let first = data.first, let last = data.last else { return false }
        return first.time <= range.upperBound && (last.time >= range.lowerBound || includesLiveValue)
    }
}

extension LivelineLayout {
    /// The times the plot shows; marks are drawn for these.
    var visibleRange: ClosedRange<TimeInterval> {
        leftEdge...rightEdge
    }

    /// Whether the plot reaches the live value. Panned into history it does not,
    /// and the live price, dot and badge belong to a moment that is off screen.
    func showsLiveEdge(now: TimeInterval) -> Bool {
        now <= rightEdge
    }

    var sampleRange: ClosedRange<TimeInterval> {
        LivelineRenderer.sampleRange(leftEdge: leftEdge, rightEdge: rightEdge)
    }
}

extension LivelineTimelineItem {
    func livelineOverlaps(_ range: ClosedRange<TimeInterval>) -> Bool {
        end >= range.lowerBound && start <= range.upperBound
    }
}

extension Array where Element == LivelineTimelineItem {
    var livelineLaneCount: Int {
        Swift.max((map(\.lane).max() ?? 0) + 1, 1)
    }

    func livelineOverlapping(_ range: ClosedRange<TimeInterval>) -> [LivelineTimelineItem] {
        filter { $0.livelineOverlaps(range) }
    }
}

extension Array where Element == LivelineHeatmapCell {
    var livelineCellRowCount: Int {
        reduce(0) { Swift.max($0, $1.row) } + 1
    }

    func livelineRowCount(rowLabels: [String], state: LivelineRenderState? = nil) -> Int {
        let rows = state?.heatmapCellRowCount(self) ?? livelineCellRowCount
        return Swift.max(rows, rowLabels.count)
    }
}

extension LivelineHeatmapStyle {
    func rowName(_ row: Int) -> String {
        rowLabels.indices.contains(row)
            ? rowLabels[row]
            : String(format: LivelineStrings.labelRowFormat, row + 1)
    }
}

extension Array where Element == LivelineRadarPoint {
    /// A radar needs a polygon, so fewer than three spokes draw nothing.
    var livelineDrawable: [LivelineRadarPoint] {
        count >= 3 ? self : []
    }
}

extension Array where Element == LivelineCategoryValue {
    /// Donut segments and funnel stages exist only for positive values.
    var livelinePositive: [LivelineCategoryValue] {
        filter { $0.value > 0 }
    }
}

extension Array where Element == LivelineSeries {
    func livelineRenderable(hiding hiddenSeries: Set<String>) -> [LivelineSeries] {
        filter { !hiddenSeries.contains($0.id) && $0.livelineIsRenderable }
    }

    /// The series whose value and momentum the chart reports: the first one
    /// drawn in the window when there is one, else the best remaining
    /// candidate so controls and summaries still have a subject.
    func livelinePrimary(
        windowed: LivelineSeries?,
        visible: [LivelineSeries],
        renderable: [LivelineSeries]
    ) -> LivelineSeries? {
        windowed
            ?? renderable.first
            ?? visible.first
            ?? first(where: \.livelineIsRenderable)
            ?? first
    }
}

extension LivelineMath {
    /// Each layer's own signed amount. Stacking turns layers into spans, so
    /// readers need the span's height back with the sign of the raw value.
    static func stackedLayerValues(values: [Double], segments: [LivelineStackSegment]) -> [Double] {
        zip(values, segments).map { rawValue, segment in
            rawValue < 0
                ? segment.lower - segment.upper
                : segment.upper - segment.lower
        }
    }

    static func stackedLayerValues(point: LivelineStackedPoint, mode: LivelineStackMode) -> [Double] {
        stackedLayerValues(
            values: point.values,
            segments: stackedSegments(values: point.values, mode: mode)
        )
    }

    /// Settled candles with the live candle merged in, replacing the settled
    /// candle it shares a timestamp with, in time order.
    static func candles(
        _ candles: [LivelineCandle],
        including liveCandle: LivelineCandle?
    ) -> [LivelineCandle] {
        var values = candles
        if let liveCandle {
            if let index = values.firstIndex(where: { $0.time == liveCandle.time }) {
                values[index] = liveCandle
            } else {
                values.append(liveCandle)
            }
        }
        return values.sorted { $0.time < $1.time }
    }

    static func candleIsVisible(
        _ candle: LivelineCandle,
        width: TimeInterval,
        in range: ClosedRange<TimeInterval>
    ) -> Bool {
        candle.time + width >= range.lowerBound && candle.time <= range.upperBound
    }
}

extension LivelineSankeyGraph {
    func routeLabel(_ link: LivelineSankeyResolvedLink) -> String {
        String(
            format: LivelineStrings.labelFlowRouteFormat,
            nodes[link.sourceIndex].label,
            nodes[link.targetIndex].label
        )
    }
}

extension LivelineFormatters {
    /// A share of a whole in percent, to one decimal place, without the sign.
    static func share(_ percent: Double) -> String {
        percent.formatted(.number.precision(.fractionLength(1)))
    }
}
