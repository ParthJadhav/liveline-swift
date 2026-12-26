import CoreGraphics
import Foundation
import SwiftUI

struct LivelineWaterfallSegment: Equatable {
    var time: TimeInterval
    var start: Double
    var end: Double
    var delta: Double
}

extension LivelineWaterfallSegment: LivelineTimedDatum {}

enum LivelineMath {
    static func barRangePoints(points: [LivelinePoint], baseline: Double) -> [LivelinePoint] {
        guard let last = points.last else { return [] }
        return points + [LivelinePoint(time: last.time, value: baseline)]
    }

    static func clamp<T: Comparable>(_ value: T, _ lower: T, _ upper: T) -> T {
        min(max(value, lower), upper)
    }

    static func verticalRangeMarkerRect(
        x: CGFloat,
        upperY: CGFloat,
        lowerY: CGFloat,
        width: CGFloat
    ) -> CGRect {
        let resolvedWidth = max(width, 1)
        let midpoint = (upperY + lowerY) / 2
        let height = max(abs(lowerY - upperY), resolvedWidth)
        return CGRect(
            x: x - resolvedWidth / 2,
            y: midpoint - height / 2,
            width: resolvedWidth,
            height: height
        )
    }

    static func uniqueFormattedGridLabelKeys<Key: Hashable & Comparable>(
        candidates: [(key: Key, value: Double, priority: Double)],
        formatValue: (Double) -> String
    ) -> Set<Key> {
        var selections: [String: (key: Key, priority: Double)] = [:]

        for candidate in candidates {
            let label = formatValue(candidate.value)
            guard let current = selections[label] else {
                selections[label] = (candidate.key, candidate.priority)
                continue
            }

            if candidate.priority > current.priority
                || (candidate.priority == current.priority && candidate.key < current.key) {
                selections[label] = (candidate.key, candidate.priority)
            }
        }

        return Set(selections.values.map(\.key))
    }

    static func stepScreenPoints(
        points: [CGPoint],
        position: LivelineStepPosition
    ) -> [CGPoint] {
        guard let first = points.first else { return [] }
        guard points.count > 1 else { return [first] }

        var result = [first]
        result.reserveCapacity(points.count * 3)

        for (left, right) in zip(points, points.dropFirst()) {
            switch position {
            case .leading:
                result.append(CGPoint(x: left.x, y: right.y))
                result.append(right)
            case .center:
                let midpointX = (left.x + right.x) / 2
                result.append(CGPoint(x: midpointX, y: left.y))
                result.append(CGPoint(x: midpointX, y: right.y))
                result.append(right)
            case .trailing:
                result.append(CGPoint(x: right.x, y: left.y))
                result.append(right)
            }
        }

        return result
    }

    static func bubbleDiameter(
        magnitude: Double,
        minimumMagnitude: Double,
        maximumMagnitude: Double,
        minimumSize: CGFloat,
        maximumSize: CGFloat,
        scale: LivelineBubbleScale
    ) -> CGFloat {
        guard maximumMagnitude > minimumMagnitude else {
            return (minimumSize + maximumSize) / 2
        }

        let progress = clamp(
            (magnitude - minimumMagnitude) / (maximumMagnitude - minimumMagnitude),
            0,
            1
        )
        switch scale {
        case .area:
            let minimumSquared = Double(minimumSize * minimumSize)
            let maximumSquared = Double(maximumSize * maximumSize)
            return CGFloat(sqrt(minimumSquared + progress * (maximumSquared - minimumSquared)))
        case .diameter:
            return minimumSize + CGFloat(progress) * (maximumSize - minimumSize)
        }
    }

    /// Pass the live render state to reuse the previous frame's segments while
    /// the underlying samples are unchanged.
    static func waterfallSegments(
        points: [LivelinePoint],
        initialValue: Double,
        state: LivelineRenderState?
    ) -> [LivelineWaterfallSegment] {
        guard let state else {
            return waterfallSegments(points: points, initialValue: initialValue)
        }
        return state.waterfallSegments(points: points, initialValue: initialValue)
    }

    static func waterfallSegments(
        points: [LivelinePoint],
        initialValue: Double
    ) -> [LivelineWaterfallSegment] {
        var running = initialValue
        return points.map { point in
            let start = running
            running += point.value
            return LivelineWaterfallSegment(
                time: point.time,
                start: start,
                end: running,
                delta: point.value
            )
        }
    }

    static func lerp(_ current: Double, _ target: Double, speed: Double, deltaTime: TimeInterval) -> Double {
        guard deltaTime > 0 else { return current }
        if speed >= 1 { return target }
        let clampedSpeed = min(max(speed, 0), 1)
        let normalized = 1 - pow(1 - clampedSpeed, deltaTime / 16.667)
        let delta = target - current
        if delta.isFinite { return current + delta * normalized }
        return current * (1 - normalized) + target * normalized
    }

    static func lerpCGFloat(_ current: CGFloat, _ target: CGFloat, speed: Double, deltaTime: TimeInterval) -> CGFloat {
        CGFloat(lerp(Double(current), Double(target), speed: speed, deltaTime: deltaTime))
    }

    static func computeRange(
        points: [LivelinePoint],
        currentValue: Double,
        includesCurrentValue: Bool = true,
        referenceValue: Double?,
        exaggerate: Bool
    ) -> ClosedRange<Double> {
        var pointsMinimum = Double.infinity
        var pointsMaximum = -Double.infinity

        for point in points {
            pointsMinimum = min(pointsMinimum, point.value)
            pointsMaximum = max(pointsMaximum, point.value)
        }

        return computeRange(
            pointsMinimum: pointsMinimum,
            pointsMaximum: pointsMaximum,
            currentValue: currentValue,
            includesCurrentValue: includesCurrentValue,
            referenceValue: referenceValue,
            exaggerate: exaggerate
        )
    }

    /// The range computation with the point scan already done, so a prepared
    /// chart's cached bounds make the per-frame cost O(1).
    ///
    /// With `includesCurrentValue` off, `currentValue` only centers the range
    /// when there is nothing else to fit.
    static func computeRange(
        pointsMinimum: Double,
        pointsMaximum: Double,
        currentValue: Double,
        includesCurrentValue: Bool = true,
        referenceValue: Double?,
        exaggerate: Bool
    ) -> ClosedRange<Double> {
        var targetMin = pointsMinimum
        var targetMax = pointsMaximum

        if includesCurrentValue {
            targetMin = min(targetMin, currentValue)
            targetMax = max(targetMax, currentValue)
        }

        if let referenceValue {
            targetMin = min(targetMin, referenceValue)
            targetMax = max(targetMax, referenceValue)
        }

        if !targetMin.isFinite || !targetMax.isFinite {
            targetMin = currentValue - 0.2
            targetMax = currentValue + 0.2
        }

        let rawRange = targetMax - targetMin
        let marginFactor = exaggerate ? 0.01 : 0.12
        let minRange = rawRange * (exaggerate ? 0.02 : 0.10)
        let floorRange = exaggerate ? 0.04 : 0.40
        let requiredRange = minRange == 0 ? floorRange : minRange

        if rawRange < requiredRange {
            let mid = (targetMin + targetMax) / 2
            targetMin = mid - requiredRange / 2
            targetMax = mid + requiredRange / 2
        } else {
            let margin = rawRange * marginFactor
            targetMin -= margin
            targetMax += margin
        }

        return LivelineScalar.nondegenerateRange(
            lower: targetMin,
            upper: targetMax,
            fallback: -0.2...0.2
        )
    }

    static func interpolate(points: [LivelinePoint], at time: TimeInterval) -> Double? {
        interpolateOrdered(points: LivelineInputNormalizer.points(points), at: time)
    }

    static func interpolateOrdered(points: [LivelinePoint], at time: TimeInterval) -> Double? {
        guard let first = points.first else { return nil }
        if time <= first.time { return first.value }
        guard let last = points.last else { return nil }
        if time >= last.time { return last.value }

        var low = 0
        var high = points.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if points[mid].time <= time {
                low = mid
            } else {
                high = mid
            }
        }

        let left = points[low]
        let right = points[high]
        let delta = right.time - left.time
        guard delta != 0 else { return left.value }

        let t = (time - left.time) / delta
        return left.value + (right.value - left.value) * t
    }

    static let momentumLookback = 20

    static func detectMomentum(points: [LivelinePoint], lookback: Int = momentumLookback) -> LivelineMomentum {
        guard points.count >= 5 else { return .flat }

        let start = max(0, points.count - lookback)
        var minValue = Double.infinity
        var maxValue = -Double.infinity
        for index in start..<points.count {
            let value = points[index].value
            if value < minValue { minValue = value }
            if value > maxValue { maxValue = value }
        }
        guard minValue <= maxValue else { return .flat }

        let range = maxValue - minValue
        guard range != 0 else { return .flat }

        let tailStart = max(start, points.count - 5)
        let first = points[tailStart].value
        let last = points[points.count - 1].value
        let threshold = range * 0.12
        let delta = last - first

        if delta > threshold { return .up }
        if delta < -threshold { return .down }
        return .flat
    }

    static func monotoneSplinePath(points: [CGPoint]) -> Path {
        var path = Path()
        appendMonotoneSpline(points: points, to: &path)
        return path
    }

    static func appendMonotoneSpline(
        points: [CGPoint],
        to path: inout Path,
        connectToFirst: Bool = false
    ) {
        guard let first = points.first else { return }
        connectToFirst ? path.addLine(to: first) : path.move(to: first)

        guard points.count > 1 else { return }
        if points.count == 2 {
            path.addLine(to: points[1])
            return
        }

        let tangents = monotoneTangents(points: points)
        for index in 0..<(points.count - 1) {
            let width = points[index + 1].x - points[index].x
            path.addCurve(
                to: points[index + 1],
                control1: CGPoint(x: points[index].x + width / 3, y: points[index].y + tangents[index] * width / 3),
                control2: CGPoint(x: points[index + 1].x - width / 3, y: points[index + 1].y - tangents[index + 1] * width / 3)
            )
        }
    }

    /// The height at `x` of the path above, in its stretch from the point at `index` to the next.
    static func monotoneSplineY(points: [CGPoint], from index: Int, at x: CGFloat) -> CGFloat {
        let tangents = monotoneTangents(points: points)
        let start = points[index], end = points[index + 1]
        let width = end.x - start.x
        let t = (x - start.x) / width
        // Heights over the start, so a flat stretch comes out exactly flat. Off by
        // a rounding error, it would lose the margin a flat axis gets.
        let rise = end.y - start.y
        let control1 = tangents[index] * width / 3
        let control2 = rise - tangents[index + 1] * width / 3
        let s = 1 - t
        return start.y + 3 * s * s * t * control1 + 3 * s * t * t * control2 + t * t * t * rise
    }

    private static func monotoneTangents(points: [CGPoint]) -> [CGFloat] {
        let count = points.count
        var delta = Array(repeating: CGFloat.zero, count: count - 1)

        for index in 0..<(count - 1) {
            let h = points[index + 1].x - points[index].x
            delta[index] = h == 0 ? 0 : (points[index + 1].y - points[index].y) / h
        }

        var tangents = Array(repeating: CGFloat.zero, count: count)
        tangents[0] = delta[0]
        tangents[count - 1] = delta[count - 2]

        if count > 2 {
            for index in 1..<(count - 1) {
                tangents[index] = delta[index - 1] * delta[index] <= 0 ? 0 : (delta[index - 1] + delta[index]) / 2
            }
        }

        for index in 0..<(count - 1) {
            if delta[index] == 0 {
                tangents[index] = 0
                tangents[index + 1] = 0
            } else {
                let alpha = tangents[index] / delta[index]
                let beta = tangents[index + 1] / delta[index]
                let squareSum = alpha * alpha + beta * beta
                if squareSum > 9 {
                    let scale = 3 / sqrt(squareSum)
                    tangents[index] = scale * alpha * delta[index]
                    tangents[index + 1] = scale * beta * delta[index]
                }
            }
        }

        return tangents
    }

    static func loadingY(progress: CGFloat, centerY: CGFloat, amplitude: CGFloat, phase: Double) -> CGFloat {
        let t = Double(progress)
        return centerY + amplitude * CGFloat(
            sin(t * 9.4 + phase) * 0.55 +
            sin(t * 15.7 + phase * 1.3) * 0.30 +
            sin(t * 4.2 + phase * 0.7) * 0.15
        )
    }

    static func loadingBreath(_ time: TimeInterval) -> Double {
        0.22 + 0.08 * sin(time / 1.2 * .pi)
    }
}

/// Reduces a dense run of samples to what a stroked path can actually show.
///
/// Only the drawn geometry is decimated: hover targets, tooltips, momentum,
/// and accessibility keep reading the full-resolution samples.
enum LivelineDecimator {
    /// Two samples per horizontal point leaves room for a min/max pair in every
    /// column, which is what keeps spikes from disappearing.
    static let samplesPerPoint = 2

    static func sampleLimit(plotWidth: CGFloat) -> Int {
        let width = plotWidth.isFinite ? Swift.max(1, Double(plotWidth)) : 1
        return Swift.max(2, Int(width.rounded(.down)) * samplesPerPoint)
    }

    /// Min/max per horizontal column. The first and last samples always
    /// survive, as do both extremes of every column, so the stroked shape is
    /// indistinguishable from the full-resolution path at render scale.
    /// Deterministic: the same input and width always produce the same output.
    static func decimated(points: [LivelinePoint], plotWidth: CGFloat) -> [LivelinePoint] {
        let limit = sampleLimit(plotWidth: plotWidth)
        guard points.count > limit,
              let first = points.first,
              let last = points.last
        else {
            return points
        }

        let span = last.time - first.time
        guard span.isFinite, span > 0 else { return points }

        let columns = Swift.max(1, limit / samplesPerPoint)
        var result: [LivelinePoint] = []
        result.reserveCapacity(limit + 2)
        result.append(first)

        var currentColumn = -1
        var minimum = first
        var maximum = first

        func append(_ point: LivelinePoint) {
            guard result.last != point else { return }
            result.append(point)
        }

        func flush() {
            guard currentColumn >= 0 else { return }
            if minimum.time <= maximum.time {
                append(minimum)
                append(maximum)
            } else {
                append(maximum)
                append(minimum)
            }
        }

        for point in points {
            let progress = (point.time - first.time) / span
            let column = Swift.min(columns - 1, Swift.max(0, Int(progress * Double(columns))))
            if column != currentColumn {
                flush()
                currentColumn = column
                minimum = point
                maximum = point
            } else {
                if point.value < minimum.value { minimum = point }
                if point.value > maximum.value { maximum = point }
            }
        }
        flush()

        if result.last != last { result.append(last) }
        return result
    }
}

struct LivelineLayout {
    var size: CGSize
    var padding: LivelineResolvedPadding
    var minValue: Double
    var maxValue: Double
    var leftEdge: TimeInterval
    var rightEdge: TimeInterval
    var dataLeftReserve: CGFloat = 0
    var dataRightReserve: CGFloat = 0
    /// Right-to-left layouts read the time axis backwards: the newest sample
    /// sits at the reading start — the left edge of the plot — and history
    /// trails off to the right.
    ///
    /// The flip is an explicit coordinate reflection rather than a mirrored
    /// graphics context so that glyphs stay upright: everything horizontal
    /// passes through ``mirrored(_:)-(CGFloat)`` and every drawn label picks the
    /// mirrored anchor instead of being flipped twice.
    var isRTL: Bool = false

    var plotLeftX: CGFloat { padding.left + dataLeftReserve }
    var chartWidth: CGFloat { max(1, size.width - padding.left - padding.right - dataLeftReserve - dataRightReserve) }
    var chartHeight: CGFloat { max(1, size.height - padding.top - padding.bottom) }
    var bottomY: CGFloat { size.height - padding.bottom }
    var rightX: CGFloat { size.width - padding.right - dataRightReserve }

    func valueAxisLabelX(offset: CGFloat) -> CGFloat {
        isRTL
            ? plotLeftX - dataLeftReserve - offset
            : rightX + dataRightReserve + offset
    }

    /// Reflects a horizontal coordinate across the plot when the layout reads
    /// right-to-left. The identity in a left-to-right layout, so call sites can
    /// wrap unconditionally without changing LTR output by a single pixel.
    func mirrored(_ x: CGFloat) -> CGFloat {
        isRTL ? plotLeftX + rightX - x : x
    }

    /// The rectangle equivalent of ``mirrored(_:)-(CGFloat)``: same width, the
    /// far edge becoming the near one.
    func mirrored(_ rect: CGRect) -> CGRect {
        guard isRTL else { return rect }
        return CGRect(x: mirrored(rect.maxX), y: rect.minY, width: rect.width, height: rect.height)
    }

    /// Mirrors a whole path — used for shapes that are easier to build in
    /// left-to-right coordinates and then reflect, such as the live badge.
    func mirrored(_ path: Path) -> Path {
        guard isRTL else { return path }
        return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: plotLeftX + rightX, ty: 0))
    }

    /// The edge the newest data hugs: the right in LTR, the left in RTL.
    var liveEdgeX: CGFloat { isRTL ? plotLeftX : rightX }

    /// The edge that data scrolls off: the left in LTR, the right in RTL.
    var pastEdgeX: CGFloat { isRTL ? rightX : plotLeftX }

    /// The horizontal step that moves toward newer data: `+1` in LTR, `-1` in RTL.
    var forwardXDirection: CGFloat { isRTL ? -1 : 1 }

    func x(for time: TimeInterval) -> CGFloat {
        let denominator = max(0.001, rightEdge - leftEdge)
        let t = (time - leftEdge) / denominator
        return mirrored(plotLeftX + CGFloat(t) * chartWidth)
    }

    func y(for value: Double) -> CGFloat {
        let range = maxValue - minValue
        guard range > 0 else { return bottomY }
        let y = bottomY - CGFloat((value - minValue) / range) * chartHeight
        if range.isFinite && y.isFinite { return y }

        // During range easing, a finite sample can be far beyond the old
        // bounds. Only clamp when the usual extrapolation cannot be drawn.
        guard minValue < maxValue else { return bottomY }
        let t = LivelineScalar.unitPosition(value, in: minValue...maxValue)
        return bottomY - CGFloat(t) * chartHeight
    }

    func clampedY(for value: Double) -> CGFloat {
        LivelineMath.clamp(y(for: value), padding.top, bottomY)
    }

    func time(for x: CGFloat) -> TimeInterval {
        let t = Double((mirrored(x) - plotLeftX) / chartWidth)
        return leftEdge + (rightEdge - leftEdge) * t
    }
}

extension LivelineResolvedPadding {
    /// Swaps the horizontal insets. The value-axis gutter and the badge's room
    /// are resolved in left-to-right terms; in an RTL layout they belong on the
    /// other side, and swapping here keeps every downstream `plotLeftX` /
    /// `rightX` computation honest.
    func mirroredHorizontally() -> LivelineResolvedPadding {
        LivelineResolvedPadding(top: top, right: left, bottom: bottom, left: right)
    }
}

extension LivelineLegendSide {
    /// The physical side this logical side lands on for a given direction.
    func resolved(isRTL: Bool) -> LivelineLegendSide {
        guard isRTL else { return self }
        return self == .leading ? .trailing : .leading
    }
}
