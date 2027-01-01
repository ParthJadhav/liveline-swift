import Foundation
import SwiftUI

enum LivelineInteractionBuilder {
    static func snapshot(
        content: LivelineChartContent,
        prepared: LivelinePreparedChart,
        layout: LivelineLayout,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        hiddenSeries: Set<String>,
        behavior: LivelineHoverBehavior,
        includeTargets: Bool = true,
        targetLocation: CGPoint? = nil,
        textScale: LivelineTextScale = .standard,
        displayScale: CGFloat? = nil,
        state: LivelineRenderState? = nil
    ) -> LivelineInteractionSnapshot {
        var snapshot = LivelineInteractionSnapshot(
            layout: layout,
            points: behavior == .discrete
                ? prepared.hoverPoints.livelineVisible(in: layout.visibleRange)
                : prepared.hoverPoints,
            behavior: behavior,
            isEnabled: configuration.resolvesTooltipSelection,
            targetScope: targetScope(for: content, at: targetLocation),
            centeredStackBounds: centeredStackBounds(for: content, prepared: prepared)
        )
        if includeTargets {
            snapshot.targets = targets(
                content: content,
                prepared: prepared,
                layout: layout,
                palette: palette,
                configuration: configuration,
                hiddenSeries: hiddenSeries,
                targetLocation: targetLocation,
                textScale: textScale,
                displayScale: displayScale,
                state: state,
                recordMarks: { snapshot.hoverMarks = $0 }
            )
        }
        return snapshot
    }

    private static func centeredStackBounds(
        for content: LivelineChartContent, prepared: LivelinePreparedChart
    ) -> [LivelinePoint] {
        guard case let .stackedAreas(_, style) = content, style.baseline == .centered else { return [] }
        return prepared.rangePoints
    }

    private static func targetScope(
        for content: LivelineChartContent, at location: CGPoint?
    ) -> LivelineInteractionSnapshot.TargetScope {
        guard let location else { return .all }
        switch content {
        case .advanced(.contour), .advanced(.calendarHeatmap), .timeline, .heatmap, .histogram, .treemap:
            return .location(location)
        case .candle, .advanced(.horizon), .advanced(.heikinAshi), .advanced(.ohlcVolume), .advanced(.bump):
            return .x(location.x)
        case .advanced(.ecdf), .advanced(.gantt), .advanced(.parallelCoordinates), .advanced(.marketDepth),
             .advanced(.renko), .advanced(.ternary):
            return .location(location)
        default:
            return .all
        }
    }

    private static func targets(
        content: LivelineChartContent,
        prepared: LivelinePreparedChart,
        layout: LivelineLayout,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        hiddenSeries: Set<String>,
        targetLocation: CGPoint?,
        textScale: LivelineTextScale,
        displayScale: CGFloat?,
        state: LivelineRenderState?,
        recordMarks: ([LivelineAdvancedInteractionBuilder.DirectMark]) -> Void
    ) -> [LivelineInteractionTarget] {
        let value = configuration.formatValue
        let time = configuration.formatTime
        // Only what the plot shows can be selected. Samples just before it are
        // read to draw what enters the plot, and to fit the value axis.
        let visibleRange = layout.visibleRange

        switch content {
        case .line:
            return interactionSlice(prepared.primaryVisible.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                xTarget(point: $0, anchorValue: $0.value, heading: time($0.time), rows: [
                    row(LivelineStrings.labelValue, value($0.value), palette.line),
                ], layout: layout)
            }

        case let .bars(data, style):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                let color = $0.value >= style.resolvedBaseline ? (style.positiveColor ?? palette.line) : style.negativeColor
                return xTarget(point: $0, anchorValue: $0.value, heading: time($0.time), rows: [
                    row(LivelineStrings.labelValue, value($0.value), color),
                ], layout: layout)
            }

        case let .range(data, _):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                xTarget(
                    point: LivelinePoint(time: $0.time, value: $0.midpoint),
                    anchorValue: $0.upper,
                    heading: time($0.time),
                    rows: [
                        row(LivelineStrings.labelLower, value($0.lower), palette.line.opacity(0.65)),
                        row(LivelineStrings.labelUpper, value($0.upper), palette.line),
                    ],
                    layout: layout
                )
            }

        case let .scatter(data, _, _), let .steps(data, _, _):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                xTarget(point: $0, anchorValue: $0.value, heading: time($0.time), rows: [
                    row(LivelineStrings.labelValue, value($0.value), palette.line),
                ], layout: layout)
            }

        case let .lollipops(data, style):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                let color = $0.value >= style.resolvedBaseline ? (style.positiveColor ?? palette.line) : style.negativeColor
                return xTarget(point: $0, anchorValue: $0.value, heading: time($0.time), rows: [
                    row(LivelineStrings.labelValue, value($0.value), color),
                ], layout: layout)
            }

        case let .bubbles(data, _):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                xTarget(
                    point: LivelinePoint(time: $0.time, value: $0.value),
                    anchorValue: $0.value,
                    heading: time($0.time),
                    rows: [
                        row(LivelineStrings.labelValue, value($0.value), palette.line),
                        row(LivelineStrings.labelMagnitude, value($0.magnitude), palette.line.opacity(0.65)),
                    ],
                    layout: layout
                )
            }

        case let .boxPlots(data, _):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                xTarget(
                    point: LivelinePoint(time: $0.time, value: $0.median),
                    anchorValue: $0.maximum,
                    heading: time($0.time),
                    rows: [
                        row(LivelineStrings.labelMaximum, value($0.maximum), palette.line),
                        row(LivelineStrings.labelUpperQuartile, value($0.upperQuartile), palette.line.opacity(0.82)),
                        row(LivelineStrings.labelMedian, value($0.median), palette.line),
                        row(LivelineStrings.labelLowerQuartile, value($0.lowerQuartile), palette.line.opacity(0.82)),
                        row(LivelineStrings.labelMinimum, value($0.minimum), palette.line.opacity(0.65)),
                    ],
                    layout: layout
                )
            }

        case let .waterfall(data, style):
            let segments = LivelineMath.waterfallSegments(points: data, initialValue: style.resolvedInitialValue)
                .livelineVisible(in: visibleRange)
            return interactionSlice(segments, nearestTo: targetLocation, layout: layout)
                .map { segment in
                    let color = segment.delta >= 0 ? (style.positiveColor ?? palette.line) : style.negativeColor
                    return xTarget(
                        point: LivelinePoint(time: segment.time, value: segment.end),
                        anchorValue: max(segment.start, segment.end),
                        heading: time(segment.time),
                        rows: [
                            row(LivelineStrings.labelStart, value(segment.start), palette.gridLabel),
                            row(LivelineStrings.labelChange, value(segment.delta), color),
                            row(LivelineStrings.labelEnd, value(segment.end), color),
                        ],
                        layout: layout
                    )
                }

        case let .errorBars(data, _):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                xTarget(
                    point: LivelinePoint(time: $0.time, value: $0.value),
                    anchorValue: $0.upper,
                    heading: time($0.time),
                    rows: [
                        row(LivelineStrings.labelUpper, value($0.upper), palette.line.opacity(0.72)),
                        row(LivelineStrings.labelValue, value($0.value), palette.line),
                        row(LivelineStrings.labelLower, value($0.lower), palette.line.opacity(0.72)),
                    ],
                    layout: layout
                )
            }

        case let .dumbbells(data, style):
            return interactionSlice(data.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout).map {
                xTarget(
                    point: LivelinePoint(time: $0.time, value: $0.end),
                    anchorValue: max($0.start, $0.end),
                    heading: time($0.time),
                    rows: [
                        row(LivelineStrings.labelStart, value($0.start), style.startColor ?? palette.gridLabel),
                        row(LivelineStrings.labelEnd, value($0.end), style.endColor ?? palette.line),
                    ],
                    layout: layout
                )
            }

        case let .stackedBars(data, style):
            return stackedTargets(data: data.livelineVisible(in: visibleRange), mode: style.mode, colors: style.colors, layout: layout, palette: palette, targetLocation: targetLocation, value: value, time: time)

        case let .stackedAreas(data, style):
            return stackedTargets(data: data.livelineVisible(in: visibleRange), mode: style.mode, baseline: style.baseline, colors: style.colors, layout: layout, palette: palette, targetLocation: targetLocation, value: value, time: time)

        case let .timeline(items, style):
            let geometry = LivelineRenderer.timelineGeometry(
                items: items,
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            return interactionMarks(geometry.marks, nearestTo: targetLocation, rect: \.rect).map { mark in
                return target(
                    time: mark.item.start,
                    value: mark.item.end - mark.item.start,
                    anchor: CGPoint(x: mark.rect.midX, y: mark.rect.minY),
                    heading: mark.item.label,
                    rows: [
                        row(LivelineStrings.labelStart, time(mark.item.start), mark.color.opacity(0.7)),
                        row(LivelineStrings.labelEnd, time(mark.item.end), mark.color),
                        row(LivelineStrings.labelDuration, value(mark.item.end - mark.item.start), mark.color),
                    ],
                    region: .rect(mark.rect)
                )
            }

        case let .heatmap(cells, style):
            let visible = cells.livelineVisible(in: layout.visibleRange)
            let geometry = LivelineRenderer.heatmapGeometry(
                cells: visible,
                totalRowCount: cells.livelineRowCount(rowLabels: style.rowLabels, state: state),
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            return interactionMarks(geometry.marks, nearestTo: targetLocation, rect: \.rect).map { mark in
                target(
                    time: mark.cell.time,
                    value: mark.cell.value,
                    anchor: CGPoint(x: mark.rect.midX, y: mark.rect.midY),
                    heading: time(mark.cell.time),
                    rows: [row(style.rowName(mark.cell.row), value(mark.cell.value), mark.color)],
                    region: .rect(mark.rect)
                )
            }

        case let .radar(points, style):
            guard !points.livelineDrawable.isEmpty else { return [] }
            let geometry = LivelineRenderer.radarGeometry(points: points, style: style, layout: layout, reveal: 1)
            return points.enumerated().map { index, point in
                let angle = geometry.startAngle + Double(index) * geometry.angleStep
                return target(
                    time: Double(index),
                    value: point.value,
                    anchor: geometry.valuePoints[index],
                    heading: point.label,
                    rows: [row(LivelineStrings.labelValue, value(point.value), palette.line)],
                    region: .sector(
                        center: geometry.center,
                        innerRadius: 0,
                        outerRadius: geometry.radius + 22,
                        startAngle: angle - geometry.angleStep / 2,
                        endAngle: angle + geometry.angleStep / 2
                    )
                )
            }

        case let .donut(data, style):
            let geometry = LivelineRenderer.donutGeometry(
                data: data,
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            guard geometry.total > 0 else { return [] }
            return geometry.segments.enumerated().map { index, segment in
                return target(
                    time: Double(index),
                    value: segment.entry.value,
                    anchor: LivelineMath.polarPoint(
                        center: geometry.center,
                        radius: geometry.outerRadius,
                        angle: segment.middleAngle
                    ),
                    heading: segment.entry.label,
                    rows: [
                        row(LivelineStrings.labelValue, value(segment.entry.value), segment.color),
                        row(
                            LivelineStrings.labelShare,
                            percentage(segment.entry.value / geometry.total * 100),
                            segment.color
                        ),
                    ],
                    region: .sector(
                        center: geometry.center,
                        innerRadius: geometry.innerRadius - 8,
                        outerRadius: geometry.outerRadius + 10,
                        startAngle: segment.fullStartAngle,
                        endAngle: segment.fullEndAngle
                    )
                )
            }

        case let .gauge(gaugeValue, range, style):
            let geometry = LivelineRenderer.gaugeRenderGeometry(
                value: gaugeValue,
                range: range,
                style: style,
                layout: layout,
                reveal: 1
            )
            let angle = (geometry.startDegrees + style.resolvedSweepDegrees * geometry.valueProgress) * Double.pi / 180
            var rows = [row(LivelineStrings.labelValue, value(gaugeValue), style.progressColor ?? palette.line)]
            if let targetValue = style.resolvedTarget {
                rows.append(row(LivelineStrings.labelTarget, value(targetValue), style.targetColor ?? palette.tooltipText))
            }
            return [target(
                time: 0,
                value: gaugeValue,
                anchor: LivelineMath.polarPoint(center: geometry.gauge.center, radius: geometry.gauge.radius, angle: angle),
                heading: LivelineStrings.labelGauge,
                rows: rows,
                region: .rect(geometry.plotRect)
            )]

        case let .funnel(data, style):
            let geometry = LivelineRenderer.funnelGeometry(
                data: data,
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            return geometry.stages.enumerated().map { index, stage in
                return target(
                    time: Double(index),
                    value: stage.entry.value,
                    anchor: CGPoint(x: stage.rect.midX, y: stage.rect.minY),
                    heading: stage.entry.label,
                    rows: [row(LivelineStrings.labelValue, value(stage.entry.value), stage.color)],
                    region: .rect(stage.rect)
                )
            }

        case let .histogram(values, style):
            let bins = state?.histogramBins(values: values, binning: style.binning)
                ?? LivelineMath.histogramBins(values: values, binning: style.binning)
            let geometry = LivelineRenderer.histogramGeometry(
                bins: bins,
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            return interactionMarks(geometry.bars, nearestTo: targetLocation, rect: \.rect).map { bar in
                target(
                    time: bar.bin.midpoint,
                    value: Double(bar.bin.count),
                    anchor: CGPoint(x: bar.rect.midX, y: bar.rect.minY),
                    heading: String(
                        format: LivelineStrings.labelBinRangeFormat,
                        value(bar.bin.lowerBound),
                        value(bar.bin.upperBound)
                    ),
                    rows: [
                        row(
                            LivelineStrings.labelCount,
                            String(format: LivelineStrings.labelSampleCountFormat, bar.bin.count),
                            geometry.color
                        ),
                    ],
                    region: .rect(bar.rect)
                )
            }

        case let .bullet(style):
            let geometry = LivelineRenderer.bulletGeometry(
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            var rows = [row(LivelineStrings.labelMeasure, value(style.resolvedMeasure), style.measureColor ?? palette.line)]
            if let targetValue = style.resolvedTarget {
                rows.append(row(LivelineStrings.labelTarget, value(targetValue), style.targetColor ?? palette.tooltipText))
            }
            for (index, band) in geometry.bands.enumerated() {
                rows.append(row(
                    band.range.label ?? String(format: LivelineStrings.labelBandFormat, index + 1),
                    value(band.range.value),
                    band.color
                ))
            }
            return [target(
                time: 0,
                value: style.resolvedMeasure,
                anchor: CGPoint(x: geometry.measureRect.maxX, y: geometry.trackRect.minY),
                heading: style.label ?? LivelineStrings.labelBullet,
                rows: rows,
                region: .rect(geometry.plotRect)
            )]

        case let .treemap(nodes, style):
            let plotRect = CGRect(
                x: layout.plotLeftX,
                y: layout.padding.top,
                width: layout.chartWidth,
                height: layout.chartHeight
            )
            let geometry = LivelineRenderer.treemapGeometry(
                nodes: nodes,
                tiling: LivelineMath.treemapLayout(
                    nodes: nodes,
                    in: plotRect,
                    padding: style.resolvedPadding,
                    groupPadding: style.resolvedGroupPadding,
                    groupHeaderHeight: style.resolvedGroupHeaderHeight
                ),
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            return interactionMarks(geometry.cells, nearestTo: targetLocation, rect: \.rect)
                .enumerated()
                .map { index, cell in
                    target(
                        time: Double(index),
                        value: cell.value,
                        anchor: CGPoint(x: cell.rect.midX, y: cell.rect.minY),
                        heading: cell.node.label,
                        rows: [
                            row(LivelineStrings.labelValue, value(cell.value), cell.color),
                            row(LivelineStrings.labelShare, percentage(cell.share * 100), cell.color),
                        ],
                        region: .rect(cell.rect)
                    )
                }

        case let .sunburst(nodes, style):
            let geometry = LivelineRenderer.sunburstGeometry(
                nodes: nodes,
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            guard geometry.total > 0 else { return [] }
            return geometry.segments.enumerated().map { index, segment in
                target(
                    time: Double(index),
                    value: segment.value,
                    anchor: LivelineMath.polarPoint(
                        center: geometry.center,
                        radius: segment.pathRadius,
                        angle: segment.span.middle * Double.pi / 180
                    ),
                    heading: segment.label,
                    rows: [
                        row(LivelineStrings.labelValue, value(segment.value), segment.color),
                        row(LivelineStrings.labelShare, percentage(segment.share * 100), segment.color),
                    ],
                    region: .sector(
                        center: geometry.center,
                        innerRadius: segment.innerRadius,
                        outerRadius: segment.outerRadius,
                        startAngle: segment.span.fullStart * Double.pi / 180,
                        endAngle: segment.span.fullEnd * Double.pi / 180
                    )
                )
            }

        case let .sankey(links, style):
            let geometry = LivelineRenderer.sankeyGeometry(
                links: links,
                graph: LivelineMath.sankeyGraph(links: links),
                style: style,
                layout: layout,
                palette: palette,
                reveal: 1
            )
            // A link's ribbon is a curve; its bounding box is the closest a
            // rect region can get, and node bars take precedence because they
            // sit on top of every ribbon that touches them.
            let linkTargets = geometry.links.enumerated().map { index, link in
                target(
                    time: Double(index),
                    value: link.link.value,
                    anchor: link.anchor,
                    heading: String(
                        format: LivelineStrings.labelFlowRouteFormat,
                        link.sourceLabel,
                        link.targetLabel
                    ),
                    rows: [row(LivelineStrings.labelFlow, value(link.link.value), link.color)],
                    region: .rect(link.path.boundingRect)
                )
            }
            let nodeTargets = geometry.nodes.map { mark in
                target(
                    time: Double(mark.index),
                    value: mark.node.throughput,
                    anchor: CGPoint(x: mark.rect.midX, y: mark.rect.minY),
                    heading: mark.node.label,
                    rows: [
                        row(LivelineStrings.labelInbound, value(mark.node.inflow), mark.color),
                        row(LivelineStrings.labelOutbound, value(mark.node.outflow), mark.color),
                    ],
                    region: .rect(mark.rect)
                )
            }
            return linkTargets + nodeTargets

        case let .advanced(content):
            return LivelineAdvancedInteractionBuilder.targets(
                content: content,
                layout: layout,
                palette: palette,
                configuration: configuration,
                targetLocation: targetLocation,
                textScale: textScale,
                displayScale: displayScale,
                state: state,
                recordMarks: recordMarks
            )

        case let .candle(_, _, candles, candleWidth, liveCandle, lineData, _):
            // Once candles have morphed into line mode, the visible geometry is
            // the dense line series rather than the candle highs and bodies.
            // Build the interaction model from that same series so the marker,
            // guide, and tooltip remain attached to the rendered path.
            if configuration.lineMode, !lineData.isEmpty {
                let visible = lineData.livelineVisible(in: visibleRange)
                return interactionSlice(visible, nearestTo: targetLocation, layout: layout).map { point in
                    xTarget(
                        point: point,
                        anchorValue: point.value,
                        heading: time(point.time),
                        rows: [row(LivelineStrings.labelValue, value(point.value), palette.line)],
                        layout: layout
                    )
                }
            }

            let visible = LivelineMath.candles(
                candles.livelineVisible(in: visibleRange, candleWidth: candleWidth),
                including: liveCandle.flatMap {
                    LivelineMath.candleIsVisible($0, width: candleWidth, in: visibleRange) ? $0 : nil
                }
            )
            let candidates = candleCandidates(visible, width: candleWidth, nearestTo: targetLocation, layout: layout)
            return candidates.map { candle in
                let color = LivelineRenderer.candleColor(isUp: candle.close >= candle.open).color
                let centerTime = candle.time + candleWidth / 2
                return xTarget(
                    point: LivelinePoint(time: centerTime, value: candle.close),
                    anchorValue: candle.high,
                    heading: time(candle.time),
                    rows: [
                        row(LivelineStrings.labelOpen, value(candle.open), color.opacity(0.72)),
                        row(LivelineStrings.labelHigh, value(candle.high), color),
                        row(LivelineStrings.labelLow, value(candle.low), color.opacity(0.72)),
                        row(LivelineStrings.labelClose, value(candle.close), color),
                    ],
                    layout: layout
                )
            }

        case let .series(series):
            let lines = LivelineSeriesSelector.drawnLines(
                series: series.filter { !hiddenSeries.contains($0.id) },
                leftEdge: layout.leftEdge,
                rightEdge: layout.rightEdge,
                includesLiveValue: state?.includesLiveValue ?? true
            ).filter(\.hasVisibleSlice)
            // Any line's sample can be selected, so one that stops reporting or
            // reports rarely does not hold the others back.
            var samples: [LivelinePoint] = []
            for sample in lines.flatMap({
                interactionSlice($0.points.livelineVisible(in: visibleRange), nearestTo: targetLocation, layout: layout)
            }).sorted(by: { $0.time < $1.time }) where sample.time != samples.last?.time {
                // Report the first line's value there, as `onHover` does.
                let value = lines.first.flatMap { LivelineMath.interpolateOrdered(points: $0.line, at: sample.time) }
                samples.append(LivelinePoint(time: sample.time, value: value ?? sample.value))
            }
            return interactionSlice(samples, nearestTo: targetLocation, layout: layout).map { point in
                let rows = lines.compactMap { entry -> LivelineTooltipRow? in
                    guard let interpolated = LivelineMath.interpolateOrdered(
                        points: entry.line,
                        at: point.time
                    ) else {
                        return nil
                    }
                    return row(
                        entry.series.label ?? entry.series.id,
                        value(interpolated),
                        entry.series.color
                    )
                }
                let anchorValue = lines.compactMap {
                    LivelineMath.interpolateOrdered(points: $0.line, at: point.time)
                }.max() ?? point.value
                return xTarget(
                    point: point,
                    anchorValue: rows.isEmpty ? point.value : anchorValue,
                    heading: time(point.time),
                    rows: rows,
                    layout: layout
                )
            }
        }
    }

    /// Search the same projected centres the resolver compares. Keep both
    /// neighbours in time order so an exact tie still selects the earlier one.
    private static func candleCandidates(
        _ candles: [LivelineCandle],
        width: TimeInterval,
        nearestTo location: CGPoint?,
        layout: LivelineLayout
    ) -> [LivelineCandle] {
        guard let location, candles.count > 1 else { return candles }
        func centerX(_ index: Int) -> CGFloat {
            layout.x(for: candles[index].time + width / 2)
        }

        var lower = 0
        var upper = candles.count
        while lower < upper {
            let middle = (lower + upper) / 2
            let x = centerX(middle)
            if layout.isRTL ? x > location.x : x < location.x {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        if lower == 0 { return [candles[0]] }

        // Duplicate times or rounding can give several earlier candles the
        // same distance. The full scan keeps the first of those too.
        var before = lower - 1
        let distance = abs(centerX(before) - location.x)
        while before > 0, abs(centerX(before - 1) - location.x) == distance {
            before -= 1
        }
        if lower == candles.count { return [candles[before]] }
        return [candles[before], candles[lower]]
    }

    private static func interactionSlice<Element: LivelineTimedDatum>(
        _ elements: [Element],
        nearestTo location: CGPoint?,
        layout: LivelineLayout
    ) -> [Element] {
        guard let location, !elements.isEmpty else { return elements }
        let targetTime = layout.time(for: location.x)
        var lower = 0
        var upper = elements.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if elements[middle].time < targetTime {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        if lower == 0 { return [elements[0]] }
        if lower == elements.count { return [elements[elements.count - 1]] }
        let before = elements[lower - 1]
        let after = elements[lower]
        return [targetTime - before.time <= after.time - targetTime ? before : after]
    }

    /// Rect-region kinds cannot be narrowed by time, but the resolver only ever
    /// selects a mark whose slack-expanded rect contains the pointer. Everything
    /// outside that box would have its rows formatted and then discarded.
    static func interactionMarks<Element>(
        _ marks: [Element],
        nearestTo location: CGPoint?,
        rect: (Element) -> CGRect
    ) -> [Element] {
        guard let location else { return marks }
        let slack = LivelineInteractionRegion.rectHitSlack
        return marks.filter { rect($0).insetBy(dx: -slack, dy: -slack).contains(location) }
    }

    private static func stackedTargets(
        data: [LivelineStackedPoint],
        mode: LivelineStackMode,
        baseline: LivelineStackBaseline = .zero,
        colors: [Color],
        layout: LivelineLayout,
        palette: LivelinePalette,
        targetLocation: CGPoint?,
        value: (Double) -> String,
        time: (TimeInterval) -> String
    ) -> [LivelineInteractionTarget] {
        return interactionSlice(data, nearestTo: targetLocation, layout: layout).map { point in
            let segments = LivelineMath.stackedSegments(values: point.values, mode: mode, baseline: baseline)
            let signedValues = LivelineMath.stackedLayerValues(values: point.values, segments: segments)
            var rows = signedValues.enumerated().map { index, signedValue in
                row(
                    String(format: LivelineStrings.labelSeriesFormat, index + 1),
                    value(signedValue),
                    LivelineRenderer.extendedSeriesColor(index: index, colors: colors, palette: palette)
                )
            }
            let total = signedValues.reduce(0, +)
            rows.append(row(LivelineStrings.labelTotal, value(total), palette.tooltipText))
            return xTarget(
                point: LivelinePoint(
                    time: point.time,
                    value: baseline == .centered ? (segments.map(\.upper).max() ?? total) : total
                ),
                anchorValue: segments.map(\.upper).max() ?? total,
                heading: time(point.time),
                rows: rows,
                layout: layout
            )
        }
    }

    private static func xTarget(
        point: LivelinePoint,
        anchorValue: Double,
        heading: String?,
        rows: [LivelineTooltipRow],
        layout: LivelineLayout
    ) -> LivelineInteractionTarget {
        let x = layout.x(for: point.time)
        let anchor = CGPoint(
            x: x,
            y: layout.clampedY(for: anchorValue)
        )
        return LivelineInteractionTarget(
            selection: LivelineTooltipSelection(
                hover: LivelineHoverPoint(
                    time: point.time,
                    value: point.value,
                    x: x,
                    y: layout.clampedY(for: point.value)
                ),
                heading: heading,
                rows: rows,
                anchor: anchor
            ),
            region: .x
        )
    }

    private static func target(
        time: TimeInterval,
        value: Double,
        anchor: CGPoint,
        heading: String?,
        rows: [LivelineTooltipRow],
        region: LivelineInteractionRegion
    ) -> LivelineInteractionTarget {
        LivelineInteractionTarget(
            selection: LivelineTooltipSelection(
                hover: LivelineHoverPoint(time: time, value: value, x: anchor.x, y: anchor.y),
                heading: heading,
                rows: rows,
                anchor: anchor
            ),
            region: region
        )
    }

    /// A share of a whole, to one decimal place — the same phrasing the donut
    /// chart's tooltip uses.
    private static func percentage(_ value: Double) -> String {
        LivelineFormatters.share(value) + "%"
    }

    private static func row(_ label: String, _ value: String, _ color: Color) -> LivelineTooltipRow {
        LivelineTooltipRow(label: label, value: value, color: color)
    }

}
