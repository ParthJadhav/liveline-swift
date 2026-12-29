import Foundation
import SwiftUI

/// One cursor per visible point keeps temporary storage independent of band count.
struct LivelineStackedAreaColumn {
    private var values: [Double].Iterator
    private var stack: LivelineStackAccumulator
    private let offset: Double?
    private var collapsed = 0.0

    init(values: [Double], mode: LivelineStackMode, baseline: LivelineStackBaseline) {
        self.values = values.makeIterator()
        stack = LivelineStackAccumulator(values: values, mode: mode)
        if baseline == .centered {
            // Sum the actual normalized segments in order to preserve rounding.
            var complete = stack
            for value in values { _ = complete.append(value) }
            offset = complete.centeredOffset
        } else {
            offset = nil
        }
    }

    mutating func nextSegment() -> LivelineStackSegment {
        guard let value = values.next() else {
            return LivelineStackSegment(lower: collapsed, upper: collapsed)
        }
        var segment = stack.append(value)
        if let offset {
            segment.lower += offset
            segment.upper += offset
            // Missing centered bands follow the last upper edge, even for a
            // negative final value or a centered stack with zero offset.
            collapsed = segment.upper
        }
        return segment
    }
}

extension LivelineRenderer {
    static func drawErrorBars(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        points: [LivelineErrorBarPoint],
        style: LivelineErrorBarStyle,
        reveal: Double
    ) {
        let progress = LivelineMath.easedReveal(reveal)
        guard !points.isEmpty, progress > 0.001 else { return }
        var layer = context
        layer.clip(to: plotClip(layout))

        for (index, point) in points.enumerated() {
            let localReveal = LivelineMath.staggeredReveal(index: index, count: points.count, reveal: reveal)
            guard localReveal > 0.001 else { continue }
            let x = layout.x(for: point.time)
            let center = CGPoint(x: x, y: layout.y(for: point.value))
            let local = CGFloat(localReveal)
            let lowerY = center.y + (layout.y(for: point.lower) - center.y) * local
            let upperY = center.y + (layout.y(for: point.upper) - center.y) * local
            let capWidth = style.resolvedCapWidth * local

            if style.resolvedLineWidth > 0 {
                var whisker = Path()
                whisker.move(to: CGPoint(x: x, y: lowerY))
                whisker.addLine(to: CGPoint(x: x, y: upperY))
                whisker.move(to: CGPoint(x: x - capWidth / 2, y: lowerY))
                whisker.addLine(to: CGPoint(x: x + capWidth / 2, y: lowerY))
                whisker.move(to: CGPoint(x: x - capWidth / 2, y: upperY))
                whisker.addLine(to: CGPoint(x: x + capWidth / 2, y: upperY))
                layer.stroke(
                    whisker,
                    with: .color(palette.line.opacity(0.72)),
                    style: StrokeStyle(lineWidth: style.resolvedLineWidth, lineCap: .round)
                )
            }

            let marker = scatterSymbolPath(symbol: style.pointSymbol, center: center, size: style.resolvedPointSize * local)
            layer.fill(marker, with: .color(palette.line.opacity(style.resolvedFillOpacity)))
            layer.stroke(marker, with: .color(palette.line), lineWidth: max(1, style.resolvedLineWidth * 0.7))
        }
    }

    static func drawDumbbells(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        points: [LivelineDumbbellPoint],
        style: LivelineDumbbellStyle,
        reveal: Double
    ) {
        let progress = LivelineMath.easedReveal(reveal)
        guard !points.isEmpty, progress > 0.001 else { return }
        var layer = context
        layer.clip(to: plotClip(layout))
        let startColor = style.startColor ?? palette.gridLabel
        let endColor = style.endColor ?? palette.line

        for (index, point) in points.enumerated() {
            let localReveal = LivelineMath.staggeredReveal(index: index, count: points.count, reveal: reveal)
            guard localReveal > 0.001 else { continue }
            let x = layout.x(for: point.time)
            let start = CGPoint(x: x, y: layout.y(for: point.start))
            let targetEnd = CGPoint(x: x, y: layout.y(for: point.end))
            let end = CGPoint(
                x: x,
                y: start.y + (targetEnd.y - start.y) * CGFloat(localReveal)
            )

            if style.resolvedLineWidth > 0 {
                var connector = Path()
                connector.move(to: start)
                connector.addLine(to: end)
                layer.stroke(
                    connector,
                    with: .linearGradient(
                        Gradient(colors: [startColor, endColor]),
                        startPoint: start,
                        endPoint: end
                    ),
                    style: StrokeStyle(lineWidth: style.resolvedLineWidth, lineCap: .round)
                )
            }

            let startMarker = scatterSymbolPath(
                symbol: style.pointSymbol,
                center: start,
                size: style.resolvedPointSize * CGFloat(min(localReveal * 2, 1))
            )
            let endMarker = scatterSymbolPath(
                symbol: style.pointSymbol,
                center: end,
                size: style.resolvedPointSize * CGFloat(localReveal)
            )
            layer.fill(startMarker, with: .color(startColor))
            layer.fill(endMarker, with: .color(endColor))
            layer.stroke(startMarker, with: .color(palette.backgroundRGB.color), lineWidth: 1)
            layer.stroke(endMarker, with: .color(palette.backgroundRGB.color), lineWidth: 1)

            if style.showsDirection, abs(end.y - start.y) > style.resolvedPointSize * 2.5 {
                let direction: CGFloat = end.y < start.y ? -1 : 1
                let midpoint = CGPoint(x: x, y: (start.y + end.y) / 2)
                var arrow = Path()
                arrow.move(to: CGPoint(x: midpoint.x - 3, y: midpoint.y - direction * 3))
                arrow.addLine(to: midpoint)
                arrow.addLine(to: CGPoint(x: midpoint.x + 3, y: midpoint.y - direction * 3))
                layer.stroke(arrow, with: .color(endColor), lineWidth: max(1, style.resolvedLineWidth))
            }
        }
    }

    static func drawStackedBars(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        points: [LivelineStackedPoint],
        style: LivelineStackedBarStyle,
        baseline: LivelineStackBaseline = .zero,
        reveal: Double
    ) {
        let progress = LivelineMath.easedReveal(reveal)
        guard !points.isEmpty, progress > 0.001 else { return }
        let width = bucketWidth(sortedTimes: points.lazy.map(\.time), layout: layout, ratio: style.resolvedWidthRatio, maximum: maximumBarWidth)
        var layer = context
        layer.clip(to: plotClip(layout))

        if style.showsBaseline {
            var baselineLayer = layer
            baselineLayer.opacity *= min(progress * 2, 1)
            drawBaseline(context: &baselineLayer, layout: layout, palette: palette, value: 0)
        }

        for (pointIndex, point) in points.enumerated() {
            let localReveal = LivelineMath.staggeredReveal(index: pointIndex, count: points.count, reveal: reveal)
            guard localReveal > 0.001 else { continue }
            let x = layout.x(for: point.time)
            for (index, segment) in LivelineMath.stackedSegments(
                values: point.values,
                mode: style.mode,
                baseline: baseline
            ).enumerated() {
                let lowerY = layout.y(for: segment.lower * localReveal)
                let upperY = layout.y(for: segment.upper * localReveal)
                let height = max(abs(lowerY - upperY) - style.resolvedSegmentSpacing, 1)
                var top = min(lowerY, upperY) + style.resolvedSegmentSpacing / 2
                // Keep the sliver of an empty segment on the axis. A segment that
                // reaches below the plot, as while the range eases, is clipped.
                if max(lowerY, upperY) <= layout.bottomY { top = min(top, layout.bottomY - height) }
                let rect = CGRect(x: x - width / 2, y: top, width: width, height: height)
                let radius = min(style.resolvedCornerRadius, width / 2, height / 2)
                layer.fill(
                    Path(roundedRect: rect, cornerRadius: radius),
                    with: .color(extendedSeriesColor(index: index, colors: style.colors, palette: palette))
                )
            }
        }
    }

    static func drawStackedAreas(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        points: [LivelineStackedPoint],
        style: LivelineStackedAreaStyle,
        reveal: Double
    ) {
        let progress = LivelineMath.easedReveal(reveal)
        guard !points.isEmpty, progress > 0.001 else { return }
        let sorted = points.sorted { $0.time < $1.time }
        if sorted.count == 1 {
            drawStackedBars(
                context: &context,
                layout: layout,
                palette: palette,
                points: sorted,
                style: LivelineStackedBarStyle(
                    mode: style.mode,
                    widthRatio: 0.4,
                    cornerRadius: 2,
                    segmentSpacing: 0,
                    colors: style.colors,
                    showsBaseline: style.showsBaseline && style.baseline == .zero
                ),
                baseline: style.baseline,
                reveal: reveal
            )
            return
        }
        let maximumSegments = sorted.map { $0.values.count }.max() ?? 0
        var layer = context
        layer.clip(to: plotClip(layout))

        // A centered stack has no meaningful zero line to draw against.
        if style.showsBaseline, style.baseline == .zero {
            var baselineLayer = layer
            baselineLayer.opacity *= min(progress * 2, 1)
            drawBaseline(context: &baselineLayer, layout: layout, palette: palette, value: 0)
        }

        var columns = sorted.map {
            LivelineStackedAreaColumn(values: $0.values, mode: style.mode, baseline: style.baseline)
        }
        for index in 0..<maximumSegments {
            var upperPoints = [CGPoint]()
            var lowerPoints = [CGPoint]()
            upperPoints.reserveCapacity(sorted.count)
            lowerPoints.reserveCapacity(sorted.count)
            for i in columns.indices {
                let segment = columns[i].nextSegment()
                let x = layout.x(for: sorted[i].time)
                upperPoints.append(CGPoint(x: x, y: layout.y(for: segment.upper)))
                lowerPoints.append(CGPoint(x: x, y: layout.y(for: segment.lower)))
            }
            let visibleUpper = LivelineMath.revealedPoints(upperPoints, reveal: progress)
            let visibleLower = LivelineMath.revealedPoints(lowerPoints, reveal: progress)
            guard !visibleUpper.isEmpty else { continue }

            var area = Path()
            area.move(to: visibleUpper[0])
            for point in visibleUpper.dropFirst() { area.addLine(to: point) }
            for point in visibleLower.reversed() { area.addLine(to: point) }
            area.closeSubpath()

            let color = extendedSeriesColor(index: index, colors: style.colors, palette: palette)
            layer.fill(area, with: .color(color.opacity(style.resolvedFillOpacity)))

            if style.resolvedBoundaryLineWidth > 0 {
                var boundary = Path()
                boundary.move(to: visibleUpper[0])
                for point in visibleUpper.dropFirst() { boundary.addLine(to: point) }
                layer.stroke(
                    boundary,
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: style.resolvedBoundaryLineWidth,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }
        }
    }

    static func drawTimeline(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        geometry: LivelineTimelineGeometry,
        style: LivelineTimelineStyle,
        textScale: LivelineTextScale,
        drawLabels: Bool = true
    ) {
        guard !geometry.marks.isEmpty, geometry.progress > 0.001 else { return }
        let layer = context

        if style.showsLaneGuides {
            var guideLayer = layer
            guideLayer.opacity *= min(geometry.progress * 2, 1)
            for lane in 0..<geometry.laneCount {
                let y = layout.padding.top + CGFloat(lane + 1) * geometry.laneHeight
                var guide = Path()
                guide.move(to: CGPoint(x: layout.plotLeftX, y: y))
                guide.addLine(to: CGPoint(x: layout.rightX, y: y))
                guideLayer.stroke(guide, with: .color(palette.gridLine), lineWidth: 1)
            }
        }

        var bars = layer
        bars.clip(to: plotClip(layout))
        for mark in geometry.marks {
            bars.fill(
                Path(roundedRect: mark.rect, cornerRadius: min(style.resolvedCornerRadius, geometry.barHeight / 2)),
                with: .color(mark.color.opacity(0.86))
            )
        }
        if drawLabels {
            drawTimelineLabels(context: &bars, geometry: geometry, style: style, textScale: textScale)
        }
    }

    static func drawTimelineLabels(
        context: inout GraphicsContext,
        geometry: LivelineTimelineGeometry,
        style: LivelineTimelineStyle,
        textScale: LivelineTextScale
    ) {
        guard style.showsLabels else { return }
        let font = textScale.font(9, weight: .semibold)
        for mark in geometry.marks where mark.reveal > 0.72 {
            let visible = mark.rect.intersection(geometry.plotRect)
            guard visible.width > 30 else { continue }
            let label = sampleLabel(mark.item.label, context: context, font: font, width: visible.width - 12)
            guard !label.isEmpty, label != "…" else { continue }
            var labelLayer = context
            labelLayer.opacity *= LivelineMath.easedReveal((mark.reveal - 0.72) / 0.28)
            drawText(
                label,
                context: &labelLayer,
                at: CGPoint(x: visible.midX, y: mark.rect.midY),
                anchor: .center,
                color: .white.opacity(0.92),
                font: font
            )
        }
    }

    static func drawHeatmap(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        geometry: LivelineHeatmapGeometry,
        style: LivelineHeatmapStyle,
        formatValue: (Double) -> String,
        textScale: LivelineTextScale,
        drawLabels: Bool = true
    ) {
        guard !geometry.marks.isEmpty, geometry.progress > 0.001 else { return }

        var layer = context
        var clipped = layer
        clipped.clip(to: plotClip(layout))

        for mark in geometry.marks {
            clipped.fill(
                Path(
                    roundedRect: mark.rect,
                    cornerRadius: min(style.resolvedCornerRadius, mark.rect.width / 2, mark.rect.height / 2)
                ),
                with: .color(mark.color)
            )
        }

        if drawLabels {
            drawHeatmapLabels(
                context: &layer,
                layout: layout,
                palette: palette,
                geometry: geometry,
                style: style,
                formatValue: formatValue,
                textScale: textScale
            )
        }
    }

    static func drawHeatmapLabels(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        geometry: LivelineHeatmapGeometry,
        style: LivelineHeatmapStyle,
        formatValue: (Double) -> String,
        textScale: LivelineTextScale
    ) {
        if style.showsValues, geometry.cellWidth > 25, geometry.cellHeight > 14 {
            var clipped = context
            clipped.clip(to: plotClip(layout))
            for mark in geometry.marks where mark.reveal > 0.8 {
                var valueLayer = clipped
                valueLayer.opacity *= LivelineMath.easedReveal((mark.reveal - 0.8) / 0.2)
                drawText(
                    formatValue(mark.cell.value),
                    context: &valueLayer,
                    at: CGPoint(x: mark.rect.midX, y: mark.rect.midY),
                    anchor: .center,
                    color: mark.opacity > 0.55 ? .white.opacity(0.9) : palette.gridLabel,
                    font: textScale.font(8, weight: .medium, design: .monospaced)
                )
            }
        }

        var labelLayer = context
        labelLayer.opacity *= min(geometry.progress * 2, 1)
        for row in 0..<min(geometry.rowCount, style.rowLabels.count) {
            let y = layout.padding.top + (CGFloat(row) + 0.5) * geometry.rowHeight
            drawText(
                style.rowLabels[row],
                context: &labelLayer,
                at: CGPoint(x: layout.pastEdgeX - 5 * layout.forwardXDirection, y: y),
                anchor: layout.isRTL ? .leading : .trailing,
                color: palette.gridLabel,
                font: textScale.font(9, weight: .medium)
            )
        }
    }

    static func drawRadar(
        context: inout GraphicsContext,
        palette: LivelinePalette,
        geometry: LivelineRadarGeometry,
        points: [LivelineRadarPoint],
        style: LivelineRadarStyle,
        textScale: LivelineTextScale,
        drawLabels: Bool = true
    ) {
        guard !points.livelineDrawable.isEmpty, geometry.progress > 0.001 else { return }
        let layer = context

        var gridLayer = layer
        gridLayer.opacity *= min(geometry.progress * 1.8, 1)
        for level in 1...style.resolvedGridLevels {
            let levelRadius = geometry.radius * CGFloat(level) / CGFloat(style.resolvedGridLevels)
            var polygon = Path()
            for index in points.indices {
                let point = LivelineMath.polarPoint(
                    center: geometry.center,
                    radius: levelRadius,
                    angle: geometry.startAngle + Double(index) * geometry.angleStep
                )
                index == points.startIndex ? polygon.move(to: point) : polygon.addLine(to: point)
            }
            polygon.closeSubpath()
            gridLayer.stroke(polygon, with: .color(palette.gridLine), lineWidth: 1)
        }

        for index in points.indices {
            let angle = geometry.startAngle + Double(index) * geometry.angleStep
            let endpoint = LivelineMath.polarPoint(center: geometry.center, radius: geometry.radius, angle: angle)
            var spoke = Path()
            spoke.move(to: geometry.center)
            spoke.addLine(to: endpoint)
            gridLayer.stroke(spoke, with: .color(palette.gridLine), lineWidth: 1)
        }

        var valuePath = Path()
        for (index, point) in geometry.valuePoints.enumerated() {
            index == 0 ? valuePath.move(to: point) : valuePath.addLine(to: point)
        }
        valuePath.closeSubpath()
        layer.fill(valuePath, with: .color(palette.line.opacity(style.resolvedFillOpacity)))
        if style.resolvedLineWidth > 0 {
            layer.stroke(valuePath, with: .color(palette.line), style: StrokeStyle(lineWidth: style.resolvedLineWidth, lineJoin: .round))
        }

        if style.resolvedPointSize > 0 {
            for point in geometry.valuePoints {
                let marker = Path(ellipseIn: CGRect(
                    x: point.x - style.resolvedPointSize * CGFloat(geometry.progress) / 2,
                    y: point.y - style.resolvedPointSize * CGFloat(geometry.progress) / 2,
                    width: style.resolvedPointSize * CGFloat(geometry.progress),
                    height: style.resolvedPointSize * CGFloat(geometry.progress)
                ))
                layer.fill(marker, with: .color(palette.line))
            }
        }

        if drawLabels {
            drawRadarLabels(context: &context, palette: palette, geometry: geometry, points: points, style: style, textScale: textScale)
        }
    }

    static func drawRadarLabels(
        context: inout GraphicsContext,
        palette: LivelinePalette,
        geometry: LivelineRadarGeometry,
        points: [LivelineRadarPoint],
        style: LivelineRadarStyle,
        textScale: LivelineTextScale
    ) {
        guard style.showsLabels else { return }
        var labelLayer = context
        labelLayer.opacity *= LivelineMath.easedReveal((geometry.progress - 0.45) / 0.55)
        for (index, point) in points.enumerated() {
            let angle = geometry.startAngle + Double(index) * geometry.angleStep
            let labelPoint = LivelineMath.polarPoint(center: geometry.center, radius: geometry.radius + 14, angle: angle)
            drawText(
                point.label,
                context: &labelLayer,
                at: labelPoint,
                anchor: extendedRadialAnchor(angle: angle),
                color: palette.gridLabel,
                font: textScale.font(9, weight: .medium)
            )
        }
    }

    static func drawDonut(
        context: inout GraphicsContext,
        palette: LivelinePalette,
        geometry: LivelineDonutGeometry,
        style: LivelineDonutStyle,
        formatValue: (Double) -> String,
        textScale: LivelineTextScale,
        drawLabels: Bool = true
    ) {
        guard !geometry.segments.isEmpty, geometry.total > 0, geometry.progress > 0.001 else { return }
        var layer = context

        for segment in geometry.segments where segment.endDegrees > segment.startDegrees {
                var arc = Path()
                arc.addArc(
                    center: geometry.center,
                    radius: geometry.pathRadius,
                    startAngle: .degrees(segment.startDegrees),
                    endAngle: .degrees(segment.endDegrees),
                    clockwise: false
                )
                layer.stroke(
                    arc,
                    with: .color(segment.color),
                    style: StrokeStyle(lineWidth: geometry.ringWidth, lineCap: .butt)
                )
        }

        if drawLabels {
            drawDonutLabels(
                context: &layer,
                palette: palette,
                geometry: geometry,
                style: style,
                formatValue: formatValue,
                textScale: textScale
            )
        }
    }

    static func drawDonutLabels(
        context: inout GraphicsContext,
        palette: LivelinePalette,
        geometry: LivelineDonutGeometry,
        style: LivelineDonutStyle,
        formatValue: (Double) -> String,
        textScale: LivelineTextScale
    ) {
        if style.showsLabels {
            for segment in geometry.segments where segment.isFullyRevealed {
                let labelPoint = LivelineMath.polarPoint(
                    center: geometry.center,
                    radius: geometry.outerRadius + 13,
                    angle: segment.middleAngle
                )
                let label = style.showsValues
                    ? "\(segment.entry.label) \(formatValue(segment.entry.value))"
                    : segment.entry.label
                drawText(
                    label,
                    context: &context,
                    at: labelPoint,
                    anchor: extendedRadialAnchor(angle: segment.middleAngle),
                    color: palette.gridLabel,
                    font: textScale.font(9, weight: .medium)
                )
            }
        }

        let total = formatValue(geometry.total)
        let fitted = fittedFontSize(
            total,
            preferred: min(max(15, geometry.innerRadius * 0.34), 32),
            minimum: 15,
            maximumWidth: geometry.innerRadius * 1.5,
            context: context,
            textScale: textScale
        )
        // Without a hole there is no ring to stay clear of.
        guard let size = geometry.innerRadius <= 0 ? fitted : ringClearFontSize(
            total,
            size: fitted,
            minimum: 15,
            at: geometry.center,
            ringCenter: geometry.center,
            ringRadius: geometry.pathRadius,
            ringWidth: geometry.ringWidth,
            degrees: 0...360,
            context: context,
            textScale: textScale
        ) else { return }
        var valueLayer = context
        valueLayer.opacity *= LivelineMath.easedReveal((geometry.progress - 0.55) / 0.45)
        drawText(
            total,
            context: &valueLayer,
            at: geometry.center,
            anchor: .center,
            color: palette.tooltipText,
            font: textScale.font(size, weight: .semibold, design: .rounded)
        )
    }

    static func drawGauge(
        context: inout GraphicsContext,
        palette: LivelinePalette,
        geometry: LivelineGaugeRenderGeometry,
        style: LivelineGaugeStyle,
        formatValue: (Double) -> String,
        textScale: LivelineTextScale,
        drawLabels: Bool = true
    ) {
        guard geometry.revealProgress > 0.001 else { return }
        let layer = context
        let center = geometry.gauge.center
        let radius = geometry.gauge.radius

        var trackLayer = layer
        trackLayer.opacity *= min(geometry.revealProgress * 2, 1)
        var track = Path()
        track.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(geometry.startDegrees),
            endAngle: .degrees(geometry.endDegrees),
            clockwise: false
        )
        trackLayer.stroke(
            track,
            with: .color(palette.tooltipText.opacity(style.resolvedTrackOpacity)),
            style: StrokeStyle(lineWidth: style.resolvedLineWidth, lineCap: .round)
        )

        if geometry.valueProgress > 0 {
            var progressPath = Path()
            progressPath.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(geometry.startDegrees),
                endAngle: .degrees(
                    geometry.startDegrees
                        + style.resolvedSweepDegrees * geometry.valueProgress * geometry.revealProgress
                ),
                clockwise: false
            )
            layer.stroke(
                progressPath,
                with: .color(style.progressColor ?? palette.line),
                style: StrokeStyle(lineWidth: style.resolvedLineWidth, lineCap: .round)
            )
        }

        if style.showsTicks {
            let lastIndex = style.resolvedTickCount - 1
            for index in 0...lastIndex {
                let tickReveal = LivelineMath.staggeredReveal(
                    index: index,
                    count: style.resolvedTickCount,
                    reveal: geometry.reveal
                )
                guard tickReveal > 0.001 else { continue }
                let angle = (
                    geometry.startDegrees + style.resolvedSweepDegrees * Double(index) / Double(lastIndex)
                ) * Double.pi / 180
                let isMajor = index == 0 || index == lastIndex || index * 2 == lastIndex
                let innerRadius = radius + style.resolvedLineWidth / 2 + 5
                let outerRadius = innerRadius + (isMajor ? 7 : 4)
                let inside = LivelineMath.polarPoint(center: center, radius: innerRadius, angle: angle)
                let outside = LivelineMath.polarPoint(center: center, radius: outerRadius, angle: angle)
                var tick = Path()
                tick.move(to: inside)
                tick.addLine(to: outside)
                var tickLayer = layer
                tickLayer.opacity *= tickReveal
                tickLayer.stroke(
                    tick,
                    with: .color(palette.tooltipText.opacity(isMajor ? 0.42 : 0.26)),
                    style: StrokeStyle(lineWidth: isMajor ? 1.5 : 1, lineCap: .round)
                )
            }
        }

        if let targetProgress = geometry.targetProgress {
            let targetReveal = LivelineMath.easedReveal((geometry.revealProgress - 0.72) / 0.28)
            let angle = (geometry.startDegrees + style.resolvedSweepDegrees * targetProgress) * Double.pi / 180
            let markerColor = style.targetColor ?? palette.tooltipText
            let markerCenter = LivelineMath.polarPoint(
                center: center,
                radius: radius + style.resolvedLineWidth / 2 + 6,
                angle: angle
            )
            let targetPin = scatterSymbolPath(symbol: .diamond, center: markerCenter, size: 8)
            var targetLayer = layer
            targetLayer.opacity *= targetReveal
            targetLayer.fill(targetPin, with: .color(markerColor))
            targetLayer.stroke(targetPin, with: .color(palette.backgroundRGB.color), lineWidth: 1)
        }

        if drawLabels {
            drawGaugeLabel(
                context: &context,
                palette: palette,
                geometry: geometry,
                style: style,
                formatValue: formatValue,
                textScale: textScale
            )
        }
    }

    static func drawGaugeLabel(
        context: inout GraphicsContext,
        palette: LivelinePalette,
        geometry: LivelineGaugeRenderGeometry,
        style: LivelineGaugeStyle,
        formatValue: (Double) -> String,
        textScale: LivelineTextScale
    ) {
        guard style.showsValue else { return }
        let center = CGPoint(
            x: geometry.gauge.center.x,
            y: geometry.gauge.center.y + min(10, geometry.gauge.radius * 0.08)
        )
        func fontSize(_ text: String) -> CGFloat? {
            ringClearFontSize(
                text,
                size: fittedFontSize(
                    text,
                    preferred: min(max(24, geometry.gauge.radius * 0.26), 44),
                    minimum: 24,
                    maximumWidth: geometry.gauge.radius * 1.4,
                    context: context,
                    textScale: textScale
                ),
                minimum: 24,
                at: center,
                ringCenter: geometry.gauge.center,
                ringRadius: geometry.gauge.radius,
                ringWidth: style.resolvedLineWidth,
                degrees: geometry.startDegrees...geometry.endDegrees,
                context: context,
                textScale: textScale
            )
        }
        // The value to come must fit as well, or the number would count up and
        // then vanish.
        if geometry.displayedValue != geometry.value, fontSize(formatValue(geometry.value)) == nil { return }
        let value = formatValue(geometry.displayedValue)
        guard let size = fontSize(value) else { return }
        var valueLayer = context
        valueLayer.opacity *= LivelineMath.easedReveal((geometry.revealProgress - 0.35) / 0.65)
        drawText(
            value,
            context: &valueLayer,
            at: center,
            anchor: .center,
            color: palette.tooltipText,
            font: textScale.font(size, weight: .semibold, design: .rounded)
        )
    }

    /// The size for the number inside a ring: `preferred`, or less when the
    /// text is wider than `maximumWidth`, but never below `minimum`. Every digit
    /// is measured as a zero so a counting value keeps its size.
    static func fittedFontSize(
        _ text: String,
        preferred: CGFloat,
        minimum: CGFloat,
        maximumWidth: CGFloat,
        context: GraphicsContext,
        textScale: LivelineTextScale
    ) -> CGFloat {
        guard preferred > minimum else { return minimum }
        let width = numberWidth(text, size: preferred, context: context, textScale: textScale)
        guard width > maximumWidth else { return preferred }
        return max(preferred * maximumWidth / width, minimum)
    }

    /// `size` when the number, centred on `center`, stays clear of the ring
    /// around it. Enlarged text falls back to its regular `minimum`. A number
    /// that touches the ring even then is left out, which `nil` stands for.
    static func ringClearFontSize(
        _ text: String,
        size: CGFloat,
        minimum: CGFloat,
        at center: CGPoint,
        ringCenter: CGPoint,
        ringRadius: CGFloat,
        ringWidth: CGFloat,
        degrees: ClosedRange<Double>,
        context: GraphicsContext,
        textScale: LivelineTextScale
    ) -> CGFloat? {
        [size, minimum / textScale.factor].first { size in
            let halfWidth = numberWidth(text, size: size, context: context, textScale: textScale) / 2
            // Digits are about 0.7 of the font size high.
            let halfHeight = textScale.scaled(size) * 0.35
            return !stride(from: degrees.lowerBound, through: degrees.upperBound, by: 2).contains { angle in
                let point = LivelineMath.polarPoint(center: ringCenter, radius: ringRadius, angle: angle * .pi / 180)
                return hypot(
                    max(abs(point.x - center.x) - halfWidth, 0),
                    max(abs(point.y - center.y) - halfHeight, 0)
                ) < ringWidth / 2
            }
        }
    }

    /// The width of a number with every digit measured as a zero.
    private static func numberWidth(
        _ text: String,
        size: CGFloat,
        context: GraphicsContext,
        textScale: LivelineTextScale
    ) -> CGFloat {
        measureText(
            String(text.map { $0.isWholeNumber ? "0" : $0 }),
            context: context,
            font: textScale.font(size, weight: .semibold, design: .rounded)
        ).width
    }
}
