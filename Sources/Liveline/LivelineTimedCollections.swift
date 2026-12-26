import Foundation

protocol LivelineTimedDatum {
    var time: TimeInterval { get }
}

extension LivelineCandleVolume: LivelineTimedDatum {}
extension LivelinePoint: LivelineTimedDatum {}
extension LivelineRangePoint: LivelineTimedDatum {}
extension LivelineBubblePoint: LivelineTimedDatum {}
extension LivelineBoxPlotPoint: LivelineTimedDatum {}
extension LivelineCandle: LivelineTimedDatum {}
extension LivelineErrorBarPoint: LivelineTimedDatum {}
extension LivelineDumbbellPoint: LivelineTimedDatum {}
extension LivelineStackedPoint: LivelineTimedDatum {}
extension LivelineHeatmapCell: LivelineTimedDatum {}

extension Array where Element: LivelineTimedDatum {
    func livelineVisible(in range: ClosedRange<TimeInterval>) -> [Element] {
        Array(livelineVisibleSlice(in: range))
    }

    func livelineVisibleSlice(in range: ClosedRange<TimeInterval>) -> ArraySlice<Element> {
        let lower = lowerBound(for: range.lowerBound)
        let upper = upperBound(for: range.upperBound)
        guard lower < upper else { return [] }
        return self[lower..<upper]
    }

    func livelineVisibleIncludingBoundaryPoints(
        in range: ClosedRange<TimeInterval>
    ) -> [Element] {
        guard !isEmpty else { return [] }
        let lower = lowerBound(for: range.lowerBound)
        let upper = upperBound(for: range.upperBound)
        let start = Swift.max(lower - 1, 0)
        let end = Swift.min(Swift.max(upper + 1, lower + 1), count)
        guard start < end else { return [] }
        return Array(self[start..<end])
    }

    func livelineFirst(after time: TimeInterval) -> Element? {
        let index = upperBound(for: time)
        return index < count ? self[index] : nil
    }

    func livelineLast(before time: TimeInterval) -> Element? {
        let index = lowerBound(for: time)
        return index > 0 ? self[index - 1] : nil
    }

    /// What a chart that connects its samples draws of `range`: the samples in
    /// it, carried in by the last one before it. A range between two samples is
    /// crossed from one to the other.
    func livelineConnected(across range: ClosedRange<TimeInterval>) -> [Element] {
        let lower = lowerBound(for: range.lowerBound)
        let upper = upperBound(for: range.upperBound)
        if lower < upper { return Array(self[Swift.max(lower - 1, 0)..<upper]) }
        return lower > 0 && upper < count ? [self[lower - 1], self[upper]] : []
    }

    private func lowerBound(for time: TimeInterval) -> Int {
        var lower = 0
        var upper = count
        while lower < upper {
            let middle = (lower + upper) / 2
            if self[middle].time < time {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower
    }

    private func upperBound(for time: TimeInterval) -> Int {
        var lower = 0
        var upper = count
        while lower < upper {
            let middle = (lower + upper) / 2
            if self[middle].time <= time {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower
    }
}

extension Array {
    func livelineSuffix(_ maximumLength: Int) -> [Element] {
        Array(suffix(Swift.max(maximumLength, 0)))
    }

    /// Opaque address of the backing buffer. Only ever compared, never
    /// dereferenced, so it cheaply identifies one array storage allocation
    /// without walking its elements. Any cache that persists this identity
    /// must also retain the source array: that prevents address reuse and makes
    /// a caller's next mutation take Swift's copy-on-write path.
    var livelineStorageIdentity: UInt {
        withUnsafeBufferPointer { buffer in
            buffer.baseAddress.map { UInt(bitPattern: UnsafeRawPointer($0)) } ?? 0
        }
    }

    func livelineSharesStorage(with other: [Element]) -> Bool {
        count == other.count && livelineStorageIdentity == other.livelineStorageIdentity
    }
}

extension Array where Element == LivelineCandle {
    func livelineVisible(in range: ClosedRange<TimeInterval>, candleWidth: TimeInterval)
        -> [LivelineCandle]
    {
        let width = LivelineScalar.positiveDuration(candleWidth, fallback: 1)
        return livelineVisible(in: (range.lowerBound - width)...range.upperBound)
            .filter { $0.time + width >= range.lowerBound }
    }
}
