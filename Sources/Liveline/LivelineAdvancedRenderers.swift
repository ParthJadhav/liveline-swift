import SwiftUI

extension LivelineRenderer {
    static func drawAdvancedContent(
        context: inout GraphicsContext,
        state: LivelineRenderState,
        content: LivelineAdvancedChartContent,
        layout: LivelineLayout,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        reveal: Double,
        textScale: LivelineTextScale,
        drawLabels: Bool
    ) {
        drawAdvanced(
            context: &context,
            state: state,
            content: content,
            layout: layout,
            palette: palette,
            configuration: configuration,
            reveal: reveal,
            textScale: textScale,
            drawMarks: true,
            drawLabels: drawLabels
        )
    }

    static func drawAdvancedLabels(
        context: inout GraphicsContext,
        state: LivelineRenderState,
        content: LivelineAdvancedChartContent,
        layout: LivelineLayout,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        reveal: Double,
        textScale: LivelineTextScale
    ) {
        drawAdvanced(
            context: &context,
            state: state,
            content: content,
            layout: layout,
            palette: palette,
            configuration: configuration,
            reveal: reveal,
            textScale: textScale,
            drawMarks: false,
            drawLabels: true
        )
    }

    private static func drawAdvanced(
        context: inout GraphicsContext,
        state: LivelineRenderState,
        content: LivelineAdvancedChartContent,
        layout: LivelineLayout,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        reveal: Double,
        textScale: LivelineTextScale,
        drawMarks: Bool,
        drawLabels: Bool
    ) {
        switch content {
        case .ecdf, .stripPlot:
            drawSampleChart(context: &context, state: state, content: content, layout: layout, palette: palette, configuration: configuration, reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .violin(let data, let style):
            drawViolins(
                context: &context, series: data, style: style, layout: layout, palette: palette,
                profiles: state.distributionProfiles(series: data, bandwidth: style.bandwidth),
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .ridgeline(let data, let style):
            drawRidgelines(
                context: &context, series: data, style: style, layout: layout, palette: palette,
                profiles: state.distributionProfiles(series: data, bandwidth: style.bandwidth),
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .calendarHeatmap(let data, let style):
            drawCalendarHeatmap(
                context: &context, values: data, style: style, layout: layout, palette: palette,
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .gantt(let data, let style):
            drawGantt(
                context: &context, state: state, tasks: data, style: style, layout: layout, palette: palette,
                configuration: configuration, reveal: reveal, textScale: textScale, drawMarks: drawMarks,
                drawLabels: drawLabels)
        case .bump(let data, let style):
            drawBump(
                context: &context, state: state, series: data, style: style, layout: layout, palette: palette,
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .horizon(let data, let style):
            drawHorizon(
                context: &context, points: data, style: style, layout: layout, palette: palette,
                reveal: reveal, drawMarks: drawMarks)
        case .chord(let data, let style):
            drawChord(
                context: &context, links: data, style: style, layout: layout, palette: palette,
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .parallelCoordinates(let data, let style):
            drawParallelCoordinates(
                context: &context, records: data, style: style, layout: layout, palette: palette,
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .hexbin(let data, let style):
            drawHexbin(
                context: &context, points: data, style: style, layout: layout, palette: palette,
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .marimekko(let data, let style):
            drawMarimekko(
                context: &context, columns: data, style: style, layout: layout, palette: palette,
                configuration: configuration, reveal: reveal, textScale: textScale, drawMarks: drawMarks,
                drawLabels: drawLabels)
        case .polarArea(let data, let style):
            drawPolarArea(
                context: &context, values: data, style: style, layout: layout, palette: palette,
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .network(let nodes, let edges, let style):
            drawNetwork(
                context: &context, nodes: nodes, edges: edges, style: style, layout: layout,
                palette: palette, reveal: reveal, textScale: textScale, drawMarks: drawMarks,
                drawLabels: drawLabels)
        case .contour(let data, let style):
            drawContour(
                context: &context, state: state, samples: data, style: style, layout: layout, palette: palette,
                configuration: configuration, reveal: reveal, textScale: textScale, drawMarks: drawMarks,
                drawLabels: drawLabels)
        case .ternary(let data, let style):
            drawTernary(
                context: &context, points: data, style: style, layout: layout, palette: palette,
                reveal: reveal, textScale: textScale, drawMarks: drawMarks, drawLabels: drawLabels)
        case .waffle(let data, let style):
            drawWaffle(
                context: &context, values: data, style: style, layout: layout, palette: palette,
                configuration: configuration, reveal: reveal, textScale: textScale, drawMarks: drawMarks,
                drawLabels: drawLabels)
        case .volumeProfile, .renko, .heikinAshi, .marketDepth, .ohlcVolume, .pointAndFigure:
            drawAdvancedFinance(
                context: &context,
                content: content,
                layout: layout,
                palette: palette,
                configuration: configuration,
                reveal: reveal,
                textScale: textScale,
                drawMarks: drawMarks,
                drawLabels: drawLabels
            )
        }
    }

    static func advancedPlotRect(_ layout: LivelineLayout) -> CGRect {
        CGRect(
            x: layout.plotLeftX,
            y: layout.padding.top,
            width: max(layout.chartWidth, 1),
            height: max(layout.chartHeight, 1)
        )
    }

    /// How many leading marks a reveal animation has uncovered.
    ///
    /// `reveal` is 0...1 progress, so the *count* is what scales with it.
    /// Rounding `reveal` itself snaps every in-flight frame to 1 and makes the
    /// whole series appear at once, which is the bug this replaced.
    static func revealedCount(_ total: Int, reveal: Double) -> Int {
        guard total > 0, reveal > 0 else { return 0 }
        guard reveal < 1 else { return total }
        return min(Int((Double(total) * reveal).rounded(.up)), total)
    }

    static func horizontalRevealClip(
        in rect: CGRect,
        reveal: Double,
        isRTL: Bool
    ) -> CGRect {
        let width = rect.width * CGFloat(reveal.livelineClamped(0, 1, fallback: 1))
        return CGRect(
            x: isRTL ? rect.maxX - width : rect.minX,
            y: rect.minY,
            width: width,
            height: rect.height
        )
    }

    static func advancedColor(index: Int, colors: [Color], palette: LivelinePalette) -> Color {
        extendedSeriesColor(index: index, colors: colors, palette: palette)
    }
}

// MARK: - Distribution and planning

extension LivelineRenderer {
    static func drawViolins(
        context: inout GraphicsContext,
        series: [LivelineDistributionSeries],
        style: LivelineViolinStyle,
        layout: LivelineLayout,
        palette: LivelinePalette,
        profiles: [LivelineDistributionProfile],
        reveal: Double,
        textScale: LivelineTextScale,
        drawMarks: Bool,
        drawLabels: Bool
    ) {
        let geometry = LivelineAdvancedLayout.violin(
            series: series, style: style, layout: layout, textScale: textScale, profiles: profiles)
        guard !geometry.profiles.isEmpty else { return }
        let halfWidth = geometry.halfWidth(ratio: style.resolvedWidthRatio)

        for (index, item) in geometry.profiles.enumerated() {
            let centerX = geometry.centerX(at: index)
            let vertical = { (value: Double) in
                mapped(
                    value, from: geometry.valueDomain,
                    to: (geometry.bodyBottom, geometry.plot.minY))
            }
            let color = advancedColor(index: index, colors: style.colors, palette: palette)
            if drawMarks {
                var markLayer = context
                markLayer.opacity *= reveal
                let profile = item.profile
                var outline: [CGPoint] = []
                outline.reserveCapacity(profile.samples.count * 2)
                for sample in profile.samples {
                    let x = centerX - halfWidth * CGFloat(sample.density / profile.peakDensity)
                    outline.append(CGPoint(x: x, y: vertical(sample.value)))
                }
                for sample in profile.samples.reversed() {
                    let x = centerX + halfWidth * CGFloat(sample.density / profile.peakDensity)
                    outline.append(CGPoint(x: x, y: vertical(sample.value)))
                }
                let path = LivelineVisualGeometry.smoothPath(points: outline, closed: true)
                markLayer.fill(path, with: .color(color.opacity(style.resolvedFillOpacity)))
                markLayer.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: style.resolvedLineWidth, lineCap: .round, lineJoin: .round))

                if style.showsQuartiles {
                    var quartile = Path()
                    quartile.move(to: CGPoint(x: centerX, y: vertical(profile.lowerQuartile)))
                    quartile.addLine(to: CGPoint(x: centerX, y: vertical(profile.upperQuartile)))
                    markLayer.stroke(
                        quartile, with: .color(color.opacity(0.9)), lineWidth: max(style.resolvedLineWidth, 2))
                }
                if style.showsMedian {
                    let y = vertical(profile.median)
                    markLayer.fill(
                        Path(ellipseIn: CGRect(x: centerX - 3, y: y - 3, width: 6, height: 6)),
                        with: .color(color))
                }
            }
            if drawLabels, style.showsLabels {
                drawText(
                    item.series.label, context: &context,
                    at: CGPoint(x: centerX, y: geometry.plot.maxY - textScale.scaled(5)), anchor: .bottom,
                    color: palette.gridLabel, font: textScale.font(10, weight: .medium))
            }
        }
    }

    static func drawRidgelines(
        context: inout GraphicsContext,
        series: [LivelineDistributionSeries],
        style: LivelineRidgelineStyle,
        layout: LivelineLayout,
        palette: LivelinePalette,
        profiles: [LivelineDistributionProfile],
        reveal: Double,
        textScale: LivelineTextScale,
        drawMarks: Bool,
        drawLabels: Bool
    ) {
        let geometry = LivelineAdvancedLayout.ridgeline(
            series: series, style: style, layout: layout, textScale: textScale, profiles: profiles)
        guard !geometry.profiles.isEmpty else { return }
        let body = geometry.body
        let ridgeHeight = geometry.ridgeHeight

        for (index, item) in geometry.profiles.enumerated().reversed() {
            let baseline = geometry.baseline(at: index)
            let color = advancedColor(index: index, colors: style.colors, palette: palette)
            if drawMarks {
                let profile = item.profile
                let ridgePoints = profile.samples.map { sample in
                    let x = geometry.x(value: sample.value, isRTL: layout.isRTL)
                    let y =
                        baseline - ridgeHeight * CGFloat(sample.density / profile.peakDensity)
                    return CGPoint(x: x, y: y)
                }
                var path = LivelineMath.monotoneSplinePath(points: ridgePoints)
                guard let first = ridgePoints.first, let last = ridgePoints.last else { continue }
                path.addLine(to: CGPoint(x: last.x, y: baseline))
                path.addLine(to: CGPoint(x: first.x, y: baseline))
                path.closeSubpath()
                var markLayer = context
                markLayer.clip(to: Path(horizontalRevealClip(
                    in: body, reveal: reveal, isRTL: layout.isRTL)))
                markLayer.fill(path, with: .color(color.opacity(style.resolvedFillOpacity)))
                markLayer.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: style.resolvedLineWidth, lineCap: .round, lineJoin: .round))
            }
            if drawLabels, style.showsLabels {
                drawText(
                    item.series.label, context: &context,
                    at: CGPoint(
                        x: layout.isRTL
                            ? body.maxX + textScale.scaled(7)
                            : body.minX - textScale.scaled(7),
                        y: baseline - textScale.scaled(2)),
                    anchor: layout.isRTL ? .leading : .trailing,
                    color: palette.gridLabel, font: textScale.font(10, weight: .medium))
            }
        }
    }

    static func drawCalendarHeatmap(
        context: inout GraphicsContext,
        values: [LivelineCalendarValue],
        style: LivelineCalendarHeatmapStyle,
        layout: LivelineLayout,
        palette: LivelinePalette,
        reveal: Double,
        textScale: LivelineTextScale,
        drawMarks: Bool,
        drawLabels: Bool
    ) {
        guard
            let geometry = LivelineAdvancedLayout.calendar(
                values: values, style: style, layout: layout, textScale: textScale)
        else { return }
        let calendar = geometry.calendar
        let body = geometry.body
        let valuesByDay = LivelineAdvancedLayout.calendarValuesByDay(values, calendar: calendar)
        // A DateFormatter costs far more to build than to use, and the month
        // labels are drawn from inside the day loop. Build it once, and only
        // when a month label will actually be drawn.
        let monthFormatter: DateFormatter? = {
            guard drawLabels, style.showsMonthLabels else { return nil }
            let formatter = DateFormatter()
            formatter.locale = calendar.locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "MMM"
            return formatter
        }()

        var labelledMonths: Set<Int> = []
        for dayOffset in 0..<geometry.totalDays {
            guard
                let date = LivelineAdvancedLayout.calendarDay(
                    dayOffset, from: geometry.firstDay, calendar: calendar)
            else { continue }
            let rect = geometry.rect(dayOffset: dayOffset)
            let entry = valuesByDay[date]
            let ratio = max(entry?.value ?? 0, 0) / geometry.maximumValue
            let color = calendarHeatColor(ratio: ratio, style: style, palette: palette)
            if drawMarks {
                let radius = min(style.resolvedCornerRadius, geometry.cell / 3)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: radius),
                    with: .color(
                        color.opacity((entry == nil ? style.resolvedEmptyOpacity : max(0.16, ratio)) * reveal)))
            }
            guard let monthFormatter else { continue }
            let monthComponents = calendar.dateComponents([.era, .year, .month], from: date)
            let monthKey =
                (monthComponents.era ?? 0) * 100_000 + (monthComponents.year ?? 0) * 100
                + (monthComponents.month ?? 0)
            if labelledMonths.insert(monthKey).inserted {
                drawText(
                    monthFormatter.string(from: date), context: &context,
                    at: CGPoint(
                        x: geometry.isRTL ? rect.maxX : rect.minX,
                        y: body.minY - textScale.scaled(6)
                    ),
                    anchor: geometry.isRTL ? .bottomTrailing : .bottomLeading,
                    color: palette.gridLabel, font: textScale.font(9, weight: .medium))
            }
        }

        if drawLabels, style.showsWeekdayLabels {
            let labels = calendar.veryShortWeekdaySymbols
            for row in [0, 2, 4, 6] {
                let index = (calendar.firstWeekday - 1 + row) % 7
                drawText(
                    labels[index], context: &context,
                    at: CGPoint(
                        x: geometry.isRTL
                            ? body.maxX + textScale.scaled(5)
                            : body.minX - textScale.scaled(5),
                        y: body.minY + CGFloat(row) * (geometry.cell + geometry.spacing) + geometry.cell / 2),
                    anchor: geometry.isRTL ? .leading : .trailing,
                    color: palette.gridLabel, font: textScale.font(8, weight: .regular))
            }
        }
    }

    static func calendarHeatColor(
        ratio: Double, style: LivelineCalendarHeatmapStyle, palette: LivelinePalette
    ) -> Color {
        guard !style.colorScale.isEmpty else { return palette.line }
        let index = min(
            Int((ratio * Double(style.colorScale.count)).rounded(.down)), style.colorScale.count - 1)
        return style.colorScale[max(index, 0)]
    }

    static func drawGantt(
        context: inout GraphicsContext,
        state: LivelineRenderState,
        tasks: [LivelineGanttTask],
        style: LivelineGanttStyle,
        layout: LivelineLayout,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        reveal: Double,
        textScale: LivelineTextScale,
        drawMarks: Bool,
        drawLabels: Bool
    ) {
        guard !tasks.isEmpty else { return }
        let geometry = LivelineAdvancedLayout.gantt(
            tasks: tasks, style: style, layout: layout, textScale: textScale)
        var context = context
        context.clip(to: Path(geometry.plot))
        let visibleTaskIndices = LivelineAdvancedLayout.ganttTaskIndicesIntersectingViewport(
            tasks, layout: layout)

        if drawMarks, style.showsDependencies,
           visibleTaskIndices.contains(where: { !tasks[$0].dependencyIDs.isEmpty }) {
            let indexByID = state.ganttTaskIndicesByID(tasks)
            var connectors = context
            connectors.opacity *= reveal
            for index in visibleTaskIndices {
                let task = tasks[index]
                for dependencyID in task.dependencyIDs {
                    guard let dependencyIndex = indexByID[dependencyID] else { continue }
                    let dependency = tasks[dependencyIndex]
                    let start = CGPoint(
                        x: layout.x(for: dependency.end), y: geometry.laneCenterY(dependency.lane))
                    let end = CGPoint(x: layout.x(for: task.start), y: geometry.laneCenterY(task.lane))
                    var path = Path()
                    path.move(to: start)
                    let bend = (start.x + end.x) / 2
                    path.addLine(to: CGPoint(x: bend, y: start.y))
                    path.addLine(to: CGPoint(x: bend, y: end.y))
                    path.addLine(to: end)
                    connectors.stroke(
                        path, with: .color(palette.referenceLine),
                        style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                }
            }
        }

        for index in visibleTaskIndices {
            let task = tasks[index]
            let rect = geometry.rect(for: task, layout: layout, reveal: reveal)
            let color = advancedColor(index: index, colors: style.colors, palette: palette)
            if drawMarks {
                let radius = min(style.resolvedCornerRadius, rect.height / 2)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: radius), with: .color(color.opacity(0.24)))
                if style.showsProgress, task.progress > 0 {
                    let progressWidth = rect.width * CGFloat(task.progress)
                    let progress = CGRect(
                        x: layout.isRTL ? rect.maxX - progressWidth : rect.minX,
                        y: rect.minY, width: progressWidth,
                        height: rect.height)
                    var clipped = context
                    clipped.clip(to: Path(roundedRect: rect, cornerRadius: radius))
                    clipped.fill(Path(progress), with: .color(color.opacity(0.82)))
                } else {
                    context.stroke(
                        Path(roundedRect: rect, cornerRadius: radius), with: .color(color), lineWidth: 1.25)
                }
            }
            let visible = rect.intersection(geometry.plot)
            if drawLabels, style.showsLabels, visible.width >= textScale.scaled(34) {
                let rect = visible
                var labelLayer = context
                labelLayer.clip(to: Path(rect.insetBy(dx: 3, dy: 0)))
                drawText(
                    task.label, context: &labelLayer,
                    at: CGPoint(
                        x: layout.isRTL
                            ? rect.maxX - textScale.scaled(5)
                            : rect.minX + textScale.scaled(5),
                        y: rect.midY
                    ),
                    anchor: layout.isRTL ? .trailing : .leading,
                    color: palette.tooltipText, font: textScale.font(9, weight: .medium))
            }
        }
    }

    static func drawBump(
        context: inout GraphicsContext,
        state: LivelineRenderState,
        series: [LivelineRankSeries],
        style: LivelineBumpStyle,
        layout: LivelineLayout,
        palette: LivelinePalette,
        reveal: Double,
        textScale: LivelineTextScale,
        drawMarks: Bool,
        drawLabels: Bool
    ) {
        guard
            let geometry = LivelineAdvancedLayout.bump(
                series: series, style: style, layout: layout, textScale: textScale, state: state)
        else { return }
        let body = geometry.body
        for (index, entry) in series.enumerated() where !entry.points.isEmpty {
            let color = advancedColor(index: index, colors: style.colors, palette: palette)
            guard
                let lineRange = geometry.visibleIndexRange(
                    in: entry.points, includingBoundaryPoints: true)
            else {
                continue
            }
            var path = Path()
            for (pointIndex, point) in geometry.clippedPoints(in: entry.points).enumerated() {
                let x = geometry.x(time: point.time)
                let y = geometry.y(rank: point.rank)
                pointIndex == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
                if drawMarks, style.showsPoints, geometry.timeDomain.contains(entry.points[lineRange.lowerBound + pointIndex].time) {
                    let size = style.resolvedPointSize * CGFloat(reveal)
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)),
                        with: .color(color))
                }
            }
            if drawMarks {
                var layer = context
                layer.clip(to: Path(body))
                layer.opacity *= reveal
                layer.stroke(
                    path, with: .color(color),
                    style: StrokeStyle(lineWidth: style.resolvedLineWidth, lineCap: .round, lineJoin: .round))
            }
        }
        if drawLabels, style.showsEndLabels {
            let spacing = textScale.scaled(13)
            let labels = series.enumerated().compactMap { index, entry -> (String, Color, CGFloat)? in
                guard
                    let visible = geometry.visibleIndexRange(
                        in: entry.points, includingBoundaryPoints: false)
                else {
                    return nil
                }
                let last = entry.points[visible.upperBound]
                return (
                    entry.label, advancedColor(index: index, colors: style.colors, palette: palette),
                    geometry.y(rank: last.rank)
                )
            }
            let positions = LivelineVisualGeometry.distributedLabelPositions(
                labels.map { $0.2 },
                minimum: body.minY,
                maximum: body.maxY,
                spacing: spacing
            )
            for (label, y) in zip(labels, positions) {
                let labelX = geometry.isRTL
                    ? body.minX - textScale.scaled(7)
                    : body.maxX + textScale.scaled(7)
                drawText(
                    label.0, context: &context, at: CGPoint(x: labelX, y: y),
                    anchor: geometry.isRTL ? .trailing : .leading,
                    color: label.1, font: textScale.font(9, weight: .semibold))
            }
        }
    }

    // Interpolate once in signed band units. Clipping this same curve to each
    // band preserves zero crossings and avoids interpolating clamped samples.
    static func horizonArea(points: [LivelinePoint], layout: LivelineLayout, bandHeight: Double) -> Path {
        guard let first = points.first, let last = points.last, bandHeight > 0 else { return Path() }
        var area = LivelineMath.monotoneSplinePath(points: points.map {
            CGPoint(x: layout.x(for: $0.time), y: CGFloat($0.value / bandHeight))
        })
        area.addLine(to: CGPoint(x: layout.x(for: last.time), y: 0))
        area.addLine(to: CGPoint(x: layout.x(for: first.time), y: 0))
        area.closeSubpath()
        return area
    }

    static func horizonBand(_ area: Path, plot: CGRect, band: Int, positive: Bool) -> Path {
        area.applying(CGAffineTransform(
            a: 1, b: 0, c: 0, d: positive ? -plot.height : plot.height,
            tx: 0, ty: plot.maxY + CGFloat(band) * plot.height))
    }

    static func drawHorizon(
        context: inout GraphicsContext,
        points: [LivelinePoint],
        style: LivelineHorizonStyle,
        layout: LivelineLayout,
        palette: LivelinePalette,
        reveal: Double,
        drawMarks: Bool
    ) {
        guard drawMarks, points.count >= 2 else { return }
        let visible = points.livelineVisibleIncludingBoundaryPoints(
            in: layout.leftEdge...layout.rightEdge)
        guard !visible.isEmpty else { return }
        let plot = advancedPlotRect(layout)
        let maximum = max(visible.map { abs($0.value) }.max() ?? 0, 0.000_001)
        let bandHeight = maximum / Double(style.resolvedBandCount)
        let area = horizonArea(points: visible, layout: layout, bandHeight: bandHeight)
        let positive = style.positiveColor ?? palette.line
        var layer = context
        layer.clip(to: Path(plot))
        for band in 0..<style.resolvedBandCount {
            let opacity =
                (0.28 + 0.62 * Double(band + 1) / Double(style.resolvedBandCount)) * reveal
            layer.fill(
                horizonBand(area, plot: plot, band: band, positive: true),
                with: .color(positive.opacity(opacity)))
            layer.fill(
                horizonBand(area, plot: plot, band: band, positive: false),
                with: .color(style.negativeColor.opacity(opacity)))
        }
        if style.showsBaseline {
            var baseline = Path()
            baseline.move(to: CGPoint(x: plot.minX, y: plot.maxY))
            baseline.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
            layer.stroke(
                baseline, with: .color(palette.referenceLine),
                style: StrokeStyle(
                    lineWidth: style.resolvedLineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

extension LivelineRenderer {
    static func mapped(
        _ value: Double, from domain: ClosedRange<Double>, to range: ClosedRange<CGFloat>
    ) -> CGFloat {
        let t = domain.lowerBound == domain.upperBound
            ? 0
            : LivelineScalar.unitPosition(value, in: domain)
        return range.lowerBound + CGFloat(t) * (range.upperBound - range.lowerBound)
    }

    static func mapped(
        _ value: Double, from domain: ClosedRange<Double>, to range: (CGFloat, CGFloat)
    ) -> CGFloat {
        let t = domain.lowerBound == domain.upperBound
            ? 0
            : LivelineScalar.unitPosition(value, in: domain)
        return range.0 + CGFloat(t) * (range.1 - range.0)
    }
}
