import SwiftUI

// MARK: - Volume profile

struct LivelineVolumeProfileLayout {
    var levels: [LivelinePriceVolume]
    var plot: CGRect
    var body: CGRect
    var slot: CGFloat
    var maximumVolume: Double
    var widthRatio: CGFloat
    var barSpacing: CGFloat
    var isRTL: Bool

    func rect(at index: Int, reveal: Double = 1) -> CGRect {
        let volume = levels.indices.contains(index) ? levels[index].volume : 0
        let width = body.width * widthRatio * CGFloat(volume / maximumVolume) * CGFloat(reveal)
        return CGRect(
            x: isRTL ? body.maxX - width : body.minX,
            y: body.maxY - CGFloat(index + 1) * slot + barSpacing / 2,
            width: width,
            height: max(slot - barSpacing, 1)
        )
    }
}

extension LivelineAdvancedLayout {
    private static func isNormalizedVolumeProfile(_ levels: [LivelinePriceVolume]) -> Bool {
        var previousPrice = -Double.infinity
        for level in levels {
            guard level.price.isFinite, level.price > previousPrice,
                level.volume.isFinite, level.volume > 0
            else { return false }
            previousPrice = level.price
        }
        return true
    }

    static func volumeProfileLevels(_ levels: [LivelinePriceVolume]) -> [LivelinePriceVolume] {
        // Prepared levels already have one positive volume per price.
        if isNormalizedVolumeProfile(levels) { return levels }

        let positive = levels.filter { $0.volume > 0 }
        let scale = max(positive.map(\.volume).max() ?? 0, Double.leastNonzeroMagnitude)
        var volumeByPrice: [Double: Double] = [:]
        var normalizedVolumeByPrice: [Double: Double] = [:]
        var overflowed = false
        for level in positive {
            let total = volumeByPrice[level.price, default: 0] + level.volume
            if total.isFinite {
                volumeByPrice[level.price] = total
            } else {
                overflowed = true
            }
            normalizedVolumeByPrice[level.price, default: 0] += level.volume / scale
        }
        if overflowed {
            let maximumNormalized = max(normalizedVolumeByPrice.values.max() ?? 0, Double.leastNonzeroMagnitude)
            volumeByPrice = normalizedVolumeByPrice.mapValues { normalized in
                normalized / maximumNormalized * scale
            }
        }
        return volumeByPrice.map { LivelinePriceVolume(price: $0.key, volume: $0.value) }
            .sorted { $0.price < $1.price }
    }

    static func volumeProfile(
        levels: [LivelinePriceVolume],
        style: LivelineVolumeProfileStyle,
        layout: LivelineLayout,
        textScale: LivelineTextScale
    ) -> LivelineVolumeProfileLayout {
        let valid = volumeProfileLevels(levels)
        let plot = LivelineRenderer.advancedPlotRect(layout)
            .livelineInset(dx: textScale.scaled(5), dy: textScale.scaled(5))
        let labelWidth = style.showsValues
            ? min(textScale.scaled(70), max(plot.width - 1, 0))
            : 0
        let body = CGRect(
            x: layout.isRTL ? plot.minX + labelWidth : plot.minX,
            y: plot.minY,
            width: max(plot.width - labelWidth, 1),
            height: plot.height
        )
        return LivelineVolumeProfileLayout(
            levels: valid,
            plot: plot,
            body: body,
            slot: body.height / CGFloat(max(valid.count, 1)),
            maximumVolume: max(valid.map(\.volume).max() ?? 0, Double.leastNonzeroMagnitude),
            widthRatio: style.resolvedWidthRatio,
            barSpacing: min(
                style.resolvedBarSpacing,
                body.height / CGFloat(max(valid.count, 1)) * 0.9
            ),
            isRTL: layout.isRTL
        )
    }
}

// MARK: - Renko

struct LivelineRenkoLayout {
    var bricks: [LivelineRenkoBrick]
    var plot: CGRect
    var slot: CGFloat
    var width: CGFloat
    var brickSpacing: CGFloat

    func rect(at index: Int, layout: LivelineLayout) -> CGRect {
        guard bricks.indices.contains(index) else { return .zero }
        let brick = bricks[index]
        let top = layout.y(for: max(brick.open, brick.close))
        let bottom = layout.y(for: min(brick.open, brick.close))
        let slotX = layout.isRTL
            ? plot.maxX - CGFloat(index + 1) * slot
            : plot.minX + CGFloat(index) * slot
        return CGRect(
            x: slotX + brickSpacing / 2,
            y: min(top, bottom),
            width: width,
            height: max(abs(bottom - top), 1)
        )
    }
}

extension LivelineAdvancedLayout {
    static func renko(
        bricks: [LivelineRenkoBrick],
        style: LivelineRenkoStyle,
        layout: LivelineLayout
    ) -> LivelineRenkoLayout {
        let plot = LivelineRenderer.advancedPlotRect(layout)
        let slot = plot.width / CGFloat(max(bricks.count, 1))
        let brickSpacing = min(style.resolvedBrickSpacing, slot * 0.5)
        return LivelineRenkoLayout(
            bricks: bricks,
            plot: plot,
            slot: slot,
            width: max(slot - brickSpacing, CGFloat.ulpOfOne),
            brickSpacing: brickSpacing
        )
    }
}

// MARK: - Point and figure

struct LivelinePointFigureLayout {
    var columns: [LivelinePointFigureColumn]
    var plot: CGRect
    var body: CGRect
    var slot: CGFloat
    var box: CGFloat
    var valueDomain: ClosedRange<Double>
    var isRTL: Bool

    func x(column: LivelinePointFigureColumn) -> CGFloat {
        let offset = slot * (CGFloat(column.index) + 0.5)
        return isRTL ? body.maxX - offset : body.minX + offset
    }

    func y(_ value: Double) -> CGFloat {
        LivelineRenderer.mapped(value, from: valueDomain, to: (body.maxY, body.minY))
    }

    /// At most one symbol per visible pixel row is useful. Bounding this list
    /// also prevents tiny public box sizes from turning one column into millions
    /// of paths on the render thread.
    func symbolIndices(for column: LivelinePointFigureColumn) -> [Int] {
        // Symbols sit one box apart, so n of them need only n - 1 boxes of height.
        let capacity = min(Int(body.height / max(box, 1)) + 1, 2_048)
        guard column.boxCount > capacity else { return Array(0..<column.boxCount) }
        guard capacity > 1 else { return [0] }
        // Double(Int.max - 1) rounds up past Int.max. Divide the integer
        // interval first so all samples, including the final one, stay exact
        // and intermediate multiplication cannot overflow.
        let last = column.boxCount - 1
        let intervals = capacity - 1
        let stride = last / intervals
        let remainder = last % intervals
        return (0..<capacity).map { sample in
            sample * stride + (sample * remainder + intervals / 2) / intervals
        }
    }
}

extension LivelineAdvancedLayout {
    static func pointAndFigure(
        columns: [LivelinePointFigureColumn],
        style: LivelinePointAndFigureStyle,
        layout: LivelineLayout,
        textScale: LivelineTextScale
    ) -> LivelinePointFigureLayout {
        let plot = LivelineRenderer.advancedPlotRect(layout)
        let body = plot
        let slot = body.width / CGFloat(max(columns.count, 1))
        let valueDomain = layout.minValue...max(layout.maxValue, layout.minValue)
        let span = max(valueDomain.upperBound - valueDomain.lowerBound, .leastNonzeroMagnitude)
        return LivelinePointFigureLayout(
            columns: columns,
            plot: plot,
            body: body,
            slot: slot,
            box: max(
                min(
                    slot - min(style.resolvedColumnSpacing, slot * 0.9),
                    body.height * CGFloat(style.resolvedBoxSize / span)
                ),
                0.1
            ),
            valueDomain: valueDomain,
            isRTL: layout.isRTL
        )
    }
}

// MARK: - Market depth

struct LivelineMarketDepthLayout {
    var curve: LivelineMarketDepthCurve
    var labelY: CGFloat?
    var plot: CGRect
    var priceDomain: ClosedRange<Double>
    var maximumSize: Double
    var isRTL: Bool

    enum Side: CaseIterable { case bid, ask }

    func levels(for side: Side) -> [LivelinePoint] {
        side == .bid ? curve.bids : curve.asks
    }

    // Walk outwards from the spread. Each level owns the rise at its price
    // and the plateau out to the next price, independent of screen direction.
    func step(at index: Int, for side: Side) -> (start: CGPoint, center: CGPoint, end: CGPoint) {
        let levels = levels(for: side)
        let direction = side == .bid ? -1 : 1
        let inner = index - direction
        let outer = index + direction
        let center = point(levels[index])
        var start = center
        var end = center
        if levels.indices.contains(inner) { start.y = point(levels[inner]).y }
        if levels.indices.contains(outer) {
            end.x = x(price: levels[outer].time)
        } else if levels.count == 1 {
            end.x = side == .bid ? bidBoundaryX : askBoundaryX
        }
        return (start, center, end)
    }

    func paths(for side: Side) -> (line: Path, area: Path)? {
        let levels = levels(for: side)
        let count = levels.count
        guard count > 0 else { return nil }
        let first = side == .bid ? count - 1 : 0
        let last = side == .bid ? 0 : count - 1
        var line = Path()
        for index in stride(from: first, through: last, by: side == .bid ? -1 : 1) {
            let step = step(at: index, for: side)
            if index == first { line.move(to: step.center) }
            else { line.addLine(to: step.center) }
            if step.end != step.center { line.addLine(to: step.end) }
        }
        var area = line
        guard let end = line.currentPoint else { return nil }
        area.addLine(to: CGPoint(x: end.x, y: plot.maxY))
        area.addLine(to: CGPoint(x: x(price: levels[first].time), y: plot.maxY))
        area.closeSubpath()
        return (line, area)
    }

    var bidBoundaryX: CGFloat { isRTL ? plot.maxX : plot.minX }
    var askBoundaryX: CGFloat { isRTL ? plot.minX : plot.maxX }

    func x(price: Double) -> CGFloat {
        LivelineRenderer.mapped(
            price,
            from: priceDomain,
            to: isRTL ? (plot.maxX, plot.minX) : (plot.minX, plot.maxX)
        )
    }

    func point(_ value: LivelinePoint) -> CGPoint {
        CGPoint(
            x: x(price: value.time),
            y: LivelineRenderer.mapped(value.value, from: 0...maximumSize, to: (plot.maxY, plot.minY))
        )
    }
}

extension LivelineAdvancedLayout {
    static func marketDepth(
        levels: [LivelineOrderBookLevel],
        layout: LivelineLayout,
        textScale: LivelineTextScale
    ) -> LivelineMarketDepthLayout? {
        let curve = LivelineAdvancedMath.marketDepthCurve(levels)
        let all = curve.bids + curve.asks
        guard !all.isEmpty else { return nil }
        var plot = LivelineRenderer.advancedPlotRect(layout)
            .livelineInset(dx: textScale.scaled(8), dy: textScale.scaled(8))
        // The tallest step reaches the top of the plot. Keep price text
        // outside the marks, sharing the reduced plot with hit testing.
        let header = textScale.scaled(17)
        let labelY = plot.height >= 3 * header ? plot.minY : nil
        if labelY != nil {
            plot.origin.y += header
            plot.size.height -= header
        }
        let minimum = all.map(\.time).min() ?? 0
        let maximum = all.map(\.time).max() ?? 1
        let priceDomain: ClosedRange<Double>
        if minimum == maximum {
            let padding = max(abs(minimum) * 0.01, 1)
            let lower = max(minimum - padding, -Double.greatestFiniteMagnitude)
            let upper = min(maximum + padding, Double.greatestFiniteMagnitude)
            priceDomain = lower...upper
        } else {
            priceDomain = minimum...maximum
        }
        return LivelineMarketDepthLayout(
            curve: curve,
            labelY: labelY,
            plot: plot,
            priceDomain: priceDomain,
            maximumSize: max(all.map(\.value).max() ?? 0, Double.leastNonzeroMagnitude),
            isRTL: layout.isRTL
        )
    }
}

// MARK: - OHLC and volume

struct LivelineOHLCVolumeLayout {
    var values: [LivelineCandleVolume]
    var plot: CGRect
    var priceRect: CGRect
    var volumeRect: CGRect
    var priceDomain: ClosedRange<Double>
    var maximumVolume: Double
    var candleWidth: CGFloat

    func priceY(_ value: Double) -> CGFloat {
        LivelineRenderer.mapped(value, from: priceDomain, to: (priceRect.maxY, priceRect.minY))
    }
}

extension LivelineAdvancedLayout {
    static func ohlcVolume(
        values: [LivelineCandleVolume],
        style: LivelineOHLCVolumeStyle,
        layout: LivelineLayout
    ) -> LivelineOHLCVolumeLayout? {
        let visible = values.filter { $0.time >= layout.leftEdge - 2 && $0.time <= layout.rightEdge }
        guard !visible.isEmpty else { return nil }
        let plot = LivelineRenderer.advancedPlotRect(layout)
        let volumeHeight = plot.height * style.resolvedVolumeHeightRatio
        let low = visible.map(\.low).min() ?? 0
        let high = visible.map(\.high).max() ?? 1
        let priceDomain: ClosedRange<Double>
        if low == high {
            let padding = max(abs(low) * 0.05, 0.5)
            let lower = max(low - padding, -Double.greatestFiniteMagnitude)
            let upper = min(high + padding, Double.greatestFiniteMagnitude)
            priceDomain = lower...upper
        } else {
            priceDomain = low...high
        }
        return LivelineOHLCVolumeLayout(
            values: visible,
            plot: plot,
            priceRect: CGRect(
                x: plot.minX,
                y: plot.minY,
                width: plot.width,
                height: max(plot.height - volumeHeight - style.resolvedPaneSpacing, 1)
            ),
            volumeRect: CGRect(
                x: plot.minX,
                y: plot.maxY - volumeHeight,
                width: plot.width,
                height: volumeHeight
            ),
            priceDomain: priceDomain,
            maximumVolume: max(visible.map(\.volume).max() ?? 0, Double.leastNonzeroMagnitude),
            candleWidth: LivelineRenderer.bucketWidth(
                sortedTimes: visible.lazy.map(\.time),
                layout: layout,
                ratio: style.resolvedCandleWidthRatio,
                maximum: 24
            )
        )
    }
}
