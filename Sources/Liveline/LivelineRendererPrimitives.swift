import Foundation
import SwiftUI

extension LivelineRenderer {
    static let maximumBarWidth: CGFloat = 48
    static let maximumBoxPlotWidth: CGFloat = 40

    static func plotClip(_ layout: LivelineLayout) -> Path {
        Path(
            CGRect(
                x: layout.plotLeftX,
                y: layout.padding.top,
                width: layout.chartWidth,
                height: layout.chartHeight
            )
        )
    }

    /// Normalized samples arrive in ascending time order, so the tightest
    /// bucket is the smallest positive gap between neighbours. Walking the
    /// sequence once keeps this measurement off the per-frame allocation path;
    /// callers pass a lazy projection rather than materializing a time array.
    static func bucketWidth<Times: Sequence>(
        sortedTimes: Times,
        layout: LivelineLayout,
        ratio: CGFloat,
        minimum: CGFloat = 2,
        maximum: CGFloat
    ) -> CGFloat where Times.Element == TimeInterval {
        bucketWidth(
            sortedTimes: sortedTimes,
            window: layout.rightEdge - layout.leftEdge,
            plotWidth: layout.chartWidth,
            ratio: ratio,
            minimum: minimum,
            maximum: maximum
        )
    }

    static func bucketWidth<Times: Sequence>(
        sortedTimes: Times,
        window: TimeInterval,
        plotWidth: CGFloat,
        ratio: CGFloat,
        minimum: CGFloat = 2,
        maximum: CGFloat
    ) -> CGFloat where Times.Element == TimeInterval {
        let (smallestDelta, count) = smallestGap(sortedTimes: sortedTimes)
        let bucket = smallestDelta ?? window / Double(max(count, 8))
        let width = CGFloat(bucket / max(window, 0.001)) * plotWidth
        return min(max(width * ratio, minimum), maximum)
    }

    private static func smallestGap<Times: Sequence>(
        sortedTimes: Times
    ) -> (gap: TimeInterval?, count: Int) where Times.Element == TimeInterval {
        var count = 0
        var previous: TimeInterval?
        var smallestDelta: TimeInterval?
        for time in sortedTimes {
            count += 1
            if let previous {
                let delta = time - previous
                if delta > 0, delta < smallestDelta ?? .infinity {
                    smallestDelta = delta
                }
            }
            previous = time
        }
        return (smallestDelta, count)
    }

    /// Seconds to leave past the live edge so the newest mark is drawn whole.
    /// It uses the width the mark is drawn at, and at most 1/8 of the window so
    /// sparse data does not open a large gap.
    static func liveMarkRoom(
        content: LivelineChartContent,
        anchor: TimeInterval,
        window: TimeInterval,
        plotWidth: CGFloat
    ) -> TimeInterval {
        func room<Element: LivelineTimedDatum>(
            _ data: [Element],
            width: (LazyMapSequence<ArraySlice<Element>, TimeInterval>) -> CGFloat
        ) -> TimeInterval {
            let limit = window / 8
            var room = 0.0
            // Room moves the left edge too. A sample that leaves there can only
            // widen the marks, so growing the room until it holds always ends.
            while room < limit {
                let right = anchor + max(room, window * windowBufferNoBadge)
                let times = data.livelineVisibleSlice(in: (right - window)...right).lazy.map(\.time)
                let needed = min(Double((width(times) / 2 + 2) / plotWidth) * window, limit)
                guard needed > room else { break }
                room = needed
            }
            return room
        }

        guard window.isFinite, window > 0, anchor.isFinite else { return 0 }
        switch content {
        case let .bars(data, style):
            return room(data) {
                bucketWidth(sortedTimes: $0, window: window, plotWidth: plotWidth, ratio: style.resolvedWidthRatio, minimum: 1, maximum: maximumBarWidth)
            }
        case let .stackedBars(data, style):
            return room(data) {
                bucketWidth(sortedTimes: $0, window: window, plotWidth: plotWidth, ratio: style.resolvedWidthRatio, maximum: maximumBarWidth)
            }
        case let .waterfall(data, style):
            return room(data) {
                bucketWidth(sortedTimes: $0, window: window, plotWidth: plotWidth, ratio: style.resolvedWidthRatio, maximum: maximumBarWidth)
            }
        case let .boxPlots(data, style):
            return room(data) {
                bucketWidth(sortedTimes: $0, window: window, plotWidth: plotWidth, ratio: style.resolvedWidthRatio, minimum: 3, maximum: maximumBoxPlotWidth)
            }
        case let .heatmap(data, style):
            return room(data) {
                bucketWidth(sortedTimes: Set($0).sorted(), window: window, plotWidth: plotWidth, ratio: style.resolvedCellWidthRatio, maximum: .greatestFiniteMagnitude)
            }
        default:
            return 0
        }
    }

    /// The vertical hover guide for charts whose tooltip carries the values.
    static func drawHoverGuide(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        hover: LivelineHoverPoint?,
        alpha: Double
    ) {
        guard let hover, alpha > 0.01 else { return }
        var layer = context
        layer.opacity *= alpha
        var vertical = Path()
        vertical.move(to: CGPoint(x: hover.x, y: layout.padding.top))
        vertical.addLine(to: CGPoint(x: hover.x, y: layout.bottomY))
        layer.stroke(vertical, with: .color(palette.crosshairLine), lineWidth: 1)
    }

    static func drawBaseline(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        value: Double
    ) {
        let y = LivelineMath.clamp(
            layout.y(for: value),
            layout.padding.top,
            layout.bottomY
        )
        var path = Path()
        path.move(to: CGPoint(x: layout.plotLeftX, y: y))
        path.addLine(to: CGPoint(x: layout.rightX, y: y))
        context.stroke(
            path,
            with: .color(palette.referenceLine),
            style: StrokeStyle(lineWidth: 1, dash: [3, 4])
        )
    }
}
