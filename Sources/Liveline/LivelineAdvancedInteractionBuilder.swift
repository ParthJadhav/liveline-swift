import SwiftUI

/// Builds hover targets for advanced charts.
///
/// Every case here reads its geometry from `LivelineAdvancedLayout`, the same
/// place the renderers read it from, so a hit region cannot drift away from the
/// mark it belongs to.
enum LivelineAdvancedInteractionBuilder {
    static func targets(
        content: LivelineAdvancedChartContent,
        layout: LivelineLayout,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        targetLocation: CGPoint?,
        textScale: LivelineTextScale,
        displayScale: CGFloat? = nil,
        state: LivelineRenderState? = nil,
        recordMarks: ([DirectMark]) -> Void = { _ in }
    ) -> [LivelineInteractionTarget] {
        switch content {
        case .ecdf(let data, let style):
            let series = data.filter { !$0.values.isEmpty }
            let body = LivelineSampleChartGeometry.ecdfBody(layout: layout, textScale: textScale, style: style, count: series.count)
            let domain = LivelineSampleChartGeometry.domain(series)
            let profiles = state?.ecdfSeries(series) ?? series.map { LivelineECDFSeries(series: $0, steps: LivelineSampleChartGeometry.cumulative($0.values)) }
            var hits = DirectTargets(location: targetLocation, count: profiles.reduce(0) { $0 + $1.steps.count })
            for (group, entry) in profiles.enumerated() {
                let color = LivelineRenderer.advancedColor(index: group, colors: style.colors, palette: palette)
                for (index, step) in entry.steps.enumerated() {
                    let anchor = CGPoint(x: LivelineSampleChartGeometry.x(step.value, domain: domain, body: body, rtl: layout.isRTL), y: body.maxY - CGFloat(step.probability) * body.height)
                    let previousProbability = index == 0 ? 0 : entry.steps[index - 1].probability
                    let nextX = index + 1 < entry.steps.count
                        ? LivelineSampleChartGeometry.x(entry.steps[index + 1].value, domain: domain, body: body, rtl: layout.isRTL)
                        : (layout.isRTL ? body.minX : body.maxX)
                    let startY = body.maxY - CGFloat(previousProbability) * body.height
                    let mark = DirectMark(
                        time: step.value, value: step.probability, anchor: anchor,
                        shape: .step(startY: startY, endX: nextX, width: 16))
                    guard let region = hits.region(for: mark) else { continue }
                    hits.append(mark.target(heading: entry.series.label,
                        rows: [row(LivelineStrings.labelValue, configuration.formatValue(step.value), color),
                               row(LivelineStrings.labelCumulativeProbability, percent(step.probability), color),
                               row(LivelineStrings.labelSamples, "\(step.count)", color)],
                        region: region))
                }
            }
            return hits.targets(recordMarks: recordMarks)

        case .stripPlot(let data, let style):
            let series = data.filter { !$0.values.isEmpty }
            let body = LivelineSampleChartGeometry.body(layout: layout, textScale: textScale, leftGutter: style.showsLabels ? textScale.scaled(82) : 0, inset: style.resolvedPointRadius)
            return LivelineSampleChartGeometry.stripMarks(series: series, style: style, body: body, rtl: layout.isRTL).enumerated().map { offset, mark in
                let color = LivelineRenderer.advancedColor(index: mark.group, colors: style.colors, palette: palette)
                return target(time: Double(offset), value: mark.value, anchor: mark.center, heading: series[mark.group].label,
                              rows: [row(LivelineStrings.labelValue, configuration.formatValue(mark.value), color)],
                              region: .circle(center: mark.center, radius: max(mark.radius, 6)))
            }

        case .violin(let series, let style):
            let profiles = state?.distributionProfiles(series: series, bandwidth: style.bandwidth)
            let geometry = LivelineAdvancedLayout.violin(
                series: series, style: style, layout: layout, textScale: textScale,
                profiles: profiles)
            return geometry.profiles.enumerated().map { index, item in
                let rect = geometry.slotRect(at: index)
                let color = LivelineRenderer.advancedColor(
                    index: index, colors: style.colors, palette: palette)
                return target(
                    time: Double(index), value: item.profile.median,
                    anchor: CGPoint(x: rect.midX, y: rect.midY), heading: item.series.label,
                    rows: [
                        row(LivelineStrings.labelSamples, "\(item.series.values.count)", color),
                        row(
                            LivelineStrings.labelLowerQuartile,
                            configuration.formatValue(item.profile.lowerQuartile), color.opacity(0.7)),
                        row(
                            LivelineStrings.labelMedian, configuration.formatValue(item.profile.median), color),
                        row(
                            LivelineStrings.labelUpperQuartile,
                            configuration.formatValue(item.profile.upperQuartile), color.opacity(0.7)),
                    ], region: .rect(rect))
            }

        case .ridgeline(let series, let style):
            let profiles = state?.distributionProfiles(series: series, bandwidth: style.bandwidth)
            let geometry = LivelineAdvancedLayout.ridgeline(
                series: series, style: style, layout: layout, textScale: textScale,
                profiles: profiles)
            return geometry.profiles.enumerated().map { index, item in
                let rect = geometry.rowRect(at: index)
                let color = LivelineRenderer.advancedColor(
                    index: index, colors: style.colors, palette: palette)
                return target(
                    time: Double(index), value: item.profile.median,
                    anchor: CGPoint(x: rect.midX, y: rect.midY), heading: item.series.label,
                    rows: [
                        row(LivelineStrings.labelSamples, "\(item.series.values.count)", color),
                        row(
                            LivelineStrings.labelMedian, configuration.formatValue(item.profile.median), color),
                    ], region: .rect(rect))
            }

        case .calendarHeatmap(let values, let style):
            guard
                let geometry = LivelineAdvancedLayout.calendar(
                    values: values, style: style, layout: layout, textScale: textScale)
            else { return [] }
            let collapsed = LivelineAdvancedLayout.calendarValuesByDay(
                LivelineAdvancedLayout.calendarValuesInSupportedSpan(
                    values, calendar: geometry.calendar),
                calendar: geometry.calendar).values.sorted { $0.date < $1.date }
            return collapsed.compactMap { entry in
                let day = LivelineAdvancedLayout.calendarDayOffset(
                    from: geometry.firstDay, to: entry.date, calendar: geometry.calendar)
                guard day >= 0, day < geometry.totalDays else { return nil }
                let rect = geometry.rect(dayOffset: day)
                return target(
                    time: entry.date.timeIntervalSince1970, value: entry.value,
                    anchor: CGPoint(x: rect.midX, y: rect.midY),
                    heading: entry.label ?? configuration.formatTime(entry.date.timeIntervalSince1970),
                    rows: [
                        row(LivelineStrings.labelValue, configuration.formatValue(entry.value), palette.line)
                    ], region: .rect(rect))
            }

        case .gantt(let tasks, let style):
            let geometry = LivelineAdvancedLayout.gantt(
                tasks: tasks, style: style, layout: layout, textScale: textScale)
            let indices = LivelineAdvancedLayout.ganttTaskIndicesIntersectingViewport(
                tasks, layout: layout
            )
            // Keep the deferred tooltip from copying the entire configuration and palette.
            let formatTime = configuration.formatTime
            let gridLabel = palette.gridLabel
            let line = palette.line
            var hits = DirectTargets(location: targetLocation, count: indices.count)
            for index in indices {
                let task = tasks[index]
                let rect = geometry.rect(for: task, layout: layout).intersection(geometry.plot)
                guard !rect.isEmpty else { continue }
                let mark = DirectMark(
                    time: task.start,
                    value: task.end - task.start,
                    anchor: CGPoint(x: rect.midX, y: rect.midY),
                    shape: .rect(rect))
                guard let region = hits.region(for: mark) else { continue }
                hits.append(mark.target(
                    heading: task.label,
                    rows: [
                        row(LivelineStrings.labelStart, formatTime(task.start), gridLabel),
                        row(LivelineStrings.labelEnd, formatTime(task.end), line),
                        row(
                            LivelineStrings.labelProgress,
                            (task.progress * 100).formatted(.number.precision(.fractionLength(0))) + "%",
                            line),
                    ],
                    region: region))
            }
            return hits.targets(recordMarks: recordMarks)

        case .bump(let series, let style):
            guard
                let geometry = LivelineAdvancedLayout.bump(
                    series: series, style: style, layout: layout, textScale: textScale, state: state)
            else { return [] }
            return series.enumerated().flatMap { index, entry -> [LivelineInteractionTarget] in
                let color = LivelineRenderer.advancedColor(
                    index: index, colors: style.colors, palette: palette)
                let line = geometry.clippedPoints(in: entry.points)
                guard !line.isEmpty else { return [] }
                let lineRegion = polylineRegion(
                    line.map { CGPoint(x: geometry.x(time: $0.time), y: geometry.y(rank: $0.rank)) },
                    hitWidth: max(style.resolvedLineWidth, 12))
                let markers = geometry.visibleIndexRange(in: entry.points, includingBoundaryPoints: false)
                let inspectLine = !style.showsPoints || markers == nil
                let candidates = markers.map { Array(entry.points[$0]) } ?? line
                let selected: [LivelineRankPoint]
                if let targetLocation {
                    let time = geometry.time(at: targetLocation.x)
                    if inspectLine, line.count > 1 {
                        // A connecting segment is visible even when neither observation is.
                        let right = line.firstIndex { $0.time >= time } ?? line.count - 1
                        let a = line[max(0, right - 1)]
                        let b = line[right]
                        let t = LivelineScalar.unitPosition(time, in: a.time...b.time)
                        selected = [.init(time: min(b.time, max(a.time, time)), rank: (1 - t) * a.rank + t * b.rank)]
                    } else {
                        selected = candidates.min { abs($0.time - time) < abs($1.time - time) }.map { [$0] } ?? []
                    }
                } else {
                    selected = candidates
                }
                return selected.map { point in
                    let center = CGPoint(
                        x: geometry.x(time: point.time), y: geometry.y(rank: point.rank))
                    return target(
                        time: point.time,
                        value: point.rank,
                        anchor: center,
                        heading: entry.label,
                        rows: [
                            row(
                                LivelineStrings.labelTime, configuration.formatTime(point.time),
                                palette.gridLabel),
                            row(LivelineStrings.labelRank, configuration.formatValue(point.rank), color),
                        ],
                        region: !inspectLine
                            ? .circle(center: center, radius: max(style.resolvedPointSize / 2, 5))
                            : lineRegion
                    )
                }
            }

        case .horizon(let points, let style):
            let plot = LivelineRenderer.advancedPlotRect(layout)
            let visible = points.livelineVisibleIncludingBoundaryPoints(
                in: layout.leftEdge...layout.rightEdge)
            let maximum = max(visible.map { abs($0.value) }.max() ?? 0, 0.000_001)
            let bandHeight = maximum / Double(style.resolvedBandCount)
            return nearestTimed(
                visible, targetLocation: targetLocation, layout: layout, time: \.time
            ).map {
                point in
                let foldedHeight = LivelineAdvancedLayout.horizonFoldedHeight(
                    value: point.value,
                    band: 0,
                    bandHeight: bandHeight,
                    plotHeight: plot.height)
                let center = CGPoint(
                    x: layout.x(for: point.time),
                    y: plot.maxY - foldedHeight)
                return target(
                    time: point.time, value: point.value, anchor: center,
                    heading: configuration.formatTime(point.time),
                    rows: [
                        row(LivelineStrings.labelValue, configuration.formatValue(point.value), palette.line)
                    ], region: .x)
            }

        case .chord(let links, let style):
            let geometry = LivelineAdvancedLayout.chord(
                links: links, style: style, layout: layout, textScale: textScale)
            let nodeTotals = Dictionary(
                uniqueKeysWithValues: LivelineAdvancedLayout.chordNodeTotals(links))
            let ribbonTargets = geometry.ribbons.map { ribbon in
                let path = ribbon.path(
                    center: geometry.center, radius: max(geometry.innerRadius - 1, 0))
                let bounds = path.boundingRect
                let anchor = CGPoint(x: bounds.midX, y: bounds.midY)
                let colorIndex = geometry.arcs.first { $0.label == ribbon.link.source }?.index ?? 0
                return target(
                    time: Double(ribbon.index), value: ribbon.link.value, anchor: anchor,
                    heading: String(
                        format: LivelineStrings.labelFlowRouteFormat,
                        ribbon.link.source, ribbon.link.target),
                    rows: [
                        row(
                            LivelineStrings.labelValue,
                            configuration.formatValue(ribbon.link.value),
                            LivelineRenderer.advancedColor(
                                index: colorIndex, colors: style.colors, palette: palette))
                    ],
                    region: .path(path))
            }
            let nodeTargets = geometry.arcs.map { arc in
                let total = nodeTotals[arc.label] ?? arc.value
                let anchor = LivelineMath.polarPoint(
                    center: geometry.center,
                    radius: (geometry.innerRadius + geometry.outerRadius) / 2,
                    angle: arc.middle)
                return target(
                    time: Double(arc.index), value: total, anchor: anchor, heading: arc.label,
                    rows: [
                        row(
                            LivelineStrings.labelTotal, configuration.formatValue(total),
                            LivelineRenderer.advancedColor(
                                index: arc.index, colors: style.colors, palette: palette))
                    ],
                    region: .sector(
                        center: geometry.center, innerRadius: geometry.innerRadius,
                        outerRadius: geometry.outerRadius, startAngle: arc.start, endAngle: arc.end))
            }
            return ribbonTargets + nodeTargets

        case .parallelCoordinates(let records, let style):
            guard
                let geometry = LivelineAdvancedLayout.parallelCoordinates(
                    records: records, layout: layout, textScale: textScale)
            else { return [] }
            var hits = DirectTargets(location: targetLocation, count: records.count)
            for (index, record) in records.enumerated() {
                guard let last = record.values.last else { continue }
                let points = record.values.enumerated().map { axis, value in
                    CGPoint(x: geometry.x(axis: axis), y: geometry.y(value, axis: axis))
                }
                guard let anchor = points.last else { continue }
                let mark = DirectMark(
                    time: Double(index), value: last, anchor: anchor, shape: .polyline(points))
                guard let region = hits.region(for: mark) else { continue }
                let color = LivelineRenderer.advancedColor(
                    index: index, colors: style.colors, palette: palette)
                hits.append(mark.target(
                    heading: record.label,
                    rows: record.values.enumerated().map { axis, value in
                        row(
                            LivelineAdvancedLayout.axisLabel(style.axisLabels, at: axis),
                            configuration.formatValue(value), color)
                    }, region: region))
            }
            return hits.targets(recordMarks: recordMarks)

        case .hexbin(let points, let style):
            // The chart draws one hexagon per bin, not one mark per point, so the
            // hover targets and the tooltip totals have to describe bins too.
            guard
                let geometry = LivelineAdvancedLayout.hexbin(
                    points: points, style: style, layout: layout, textScale: textScale)
            else { return [] }
            return geometry.cells.map { cell in
                target(
                    time: Double(cell.column), value: cell.weight, anchor: cell.center,
                    heading: cell.count == 1 ? (cell.label ?? LivelineStrings.labelPoint) : nil,
                    rows: [
                        row(LivelineStrings.labelCount, "\(cell.count)", palette.line),
                        row(
                            LivelineStrings.labelWeight, configuration.formatValue(cell.weight),
                            palette.gridLabel),
                    ], region: .path(geometry.path(for: cell)))
            }

        case .marimekko(let columns, let style):
            let geometry = LivelineAdvancedLayout.marimekko(
                columns: columns, style: style, layout: layout, textScale: textScale,
                displayScale: displayScale)
            var targets: [LivelineInteractionTarget] = []
            for columnGeometry in geometry.geometry {
                let column = geometry.columns[columnGeometry.columnIndex]
                for segmentGeometry in columnGeometry.segments {
                    let segment = column.segments[segmentGeometry.segmentIndex]
                    let rect = segmentGeometry.rect
                    targets.append(
                        target(
                            time: Double(targets.count), value: segment.value,
                            anchor: CGPoint(x: rect.midX, y: rect.midY),
                            heading: "\(column.label), \(segment.label)",
                            rows: [
                                row(
                                    LivelineStrings.labelColumnWidth, configuration.formatValue(column.width),
                                    palette.gridLabel),
                                row(
                                    LivelineStrings.labelSegment, configuration.formatValue(segment.value),
                                    LivelineRenderer.advancedColor(
                                        index: geometry.colorIndexBySegmentID[segment.id] ?? 0,
                                        colors: style.colors, palette: palette)),
                            ], region: .rect(rect)))
                }
            }
            return targets

        case .polarArea(let values, let style):
            let geometry = LivelineAdvancedLayout.polarArea(
                values: values, style: style, layout: layout, textScale: textScale)
            return geometry.wedges.map { wedge in
                let anchor = LivelineMath.polarPoint(
                    center: geometry.center, radius: (geometry.innerRadius + wedge.radius) / 2,
                    angle: wedge.middle)
                return target(
                    time: Double(wedge.index), value: wedge.value.value, anchor: anchor,
                    heading: wedge.value.label,
                    rows: [
                        row(
                            LivelineStrings.labelValue, configuration.formatValue(wedge.value.value),
                            LivelineRenderer.advancedColor(
                                index: wedge.index, colors: style.colors, palette: palette))
                    ],
                    region: .sector(
                        center: geometry.center, innerRadius: geometry.innerRadius,
                        outerRadius: wedge.radius, startAngle: wedge.start, endAngle: wedge.end))
            }

        case .network(let nodes, let edges, let style):
            guard
                let geometry = LivelineAdvancedLayout.network(
                    nodes: nodes, edges: edges, style: style, layout: layout, textScale: textScale)
            else { return [] }
            var labelsByID: [String: String] = [:]
            for node in nodes where labelsByID[node.id] == nil { labelsByID[node.id] = node.label }
            let maximumEdge = max(edges.map(\.value).max() ?? 0, 0.000_001)
            let edgeTargets = edges.enumerated().compactMap { index, edge -> LivelineInteractionTarget? in
                guard edge.value > 0,
                    let start = geometry.positionsByID[edge.source],
                    let end = geometry.positionsByID[edge.target]
                else { return nil }
                let anchor = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
                let lineWidth = max(CGFloat(edge.value / maximumEdge) * 3, 0.75)
                return target(
                    time: Double(index), value: edge.value, anchor: anchor,
                    heading: String(
                        format: LivelineStrings.labelFlowRouteFormat,
                        labelsByID[edge.source] ?? edge.source,
                        labelsByID[edge.target] ?? edge.target),
                    rows: [
                        row(
                            LivelineStrings.labelWeight, configuration.formatValue(edge.value),
                            palette.gridLabel)
                    ],
                    region: networkEdgeRegion(
                        from: start, to: end, hitWidth: max(lineWidth, 10)))
            }
            let nodeTargets = geometry.placements.map { placement in
                let color = LivelineRenderer.advancedColor(
                    index: placement.colorIndex, colors: style.colors, palette: palette)
                return target(
                    time: Double(placement.colorIndex), value: placement.node.weight,
                    anchor: placement.center, heading: placement.node.label,
                    rows: [
                        row(
                            LivelineStrings.labelWeight, configuration.formatValue(placement.node.weight),
                            color),
                        row(LivelineStrings.labelConnections, "\(placement.connections)", palette.gridLabel),
                    ],
                    region: .circle(center: placement.center, radius: max(placement.size / 2, 8)))
            }
            return edgeTargets + nodeTargets

        case .contour(let samples, _):
            guard
                let geometry = LivelineAdvancedLayout.contour(
                    samples: samples, layout: layout, textScale: textScale)
            else { return [] }
            let collapsed = LivelineAdvancedLayout.contourSamplesByCoordinate(samples)
            if let targetLocation,
                let sample = geometry.interpolatedSample(at: targetLocation, samples: collapsed)
            {
                return [
                    target(
                        time: sample.x, value: sample.value, anchor: targetLocation,
                        heading: "\(configuration.formatValue(sample.x)), \(configuration.formatValue(sample.y))",
                        rows: [
                            row(
                                LivelineStrings.labelValue, configuration.formatValue(sample.value),
                                palette.line)
                        ],
                        region: .rect(geometry.plot))
                ]
            }
            return collapsed.map { sample in
                let point = geometry.point(x: sample.x, y: sample.y)
                return target(
                    time: sample.x, value: sample.value, anchor: point,
                    heading: "\(configuration.formatValue(sample.x)), \(configuration.formatValue(sample.y))",
                    rows: [
                        row(LivelineStrings.labelValue, configuration.formatValue(sample.value), palette.line)
                    ], region: .circle(center: point, radius: 8))
            }

        case .ternary(let points, let style):
            let valid = points.filter { $0.total > 0 }
            guard !valid.isEmpty else { return [] }
            let geometry = LivelineAdvancedLayout.ternary(
                style: style, layout: layout, textScale: textScale)
            let magnitudes = LivelineTernaryMagnitudeScale(valid)
            var hits = DirectTargets(location: targetLocation, count: valid.count)
            for (index, value) in valid.enumerated() {
                let center = geometry.point(value)
                let radius = max(10, magnitudes.diameter(value, style: style) / 2)
                let mark = DirectMark(
                    time: Double(index), value: value.magnitude, anchor: center, shape: .circle(radius))
                guard let region = hits.region(for: mark) else { continue }
                let proportions = value.proportions
                let color = LivelineRenderer.advancedColor(
                    index: index, colors: style.colors, palette: palette)
                hits.append(mark.target(
                    heading: value.label,
                    rows: [
                        row(geometry.labels[0], percent(proportions.a), color),
                        row(geometry.labels[1], percent(proportions.b), color),
                        row(geometry.labels[2], percent(proportions.c), color),
                        row(LivelineStrings.labelMagnitude, configuration.formatValue(value.magnitude), color),
                    ], region: region))
            }
            return hits.targets(recordMarks: recordMarks)

        case .waffle(let values, let style):
            let geometry = LivelineAdvancedLayout.waffle(
                values: values, style: style, layout: layout, textScale: textScale)
            guard !geometry.values.isEmpty else { return [] }
            let shares = LivelineAdvancedMath.proportions(geometry.values.map(\.value))
            let starts = geometry.categoryStartIndices
            return geometry.values.enumerated().compactMap { index, value in
                guard geometry.allocations[index] > 0 else { return nil }
                let cellIndex = min(
                    starts[index] + max(geometry.allocations[index] / 2, 0), geometry.cellCount - 1)
                let rect = geometry.rect(cellIndex: cellIndex)
                let center = CGPoint(x: rect.midX, y: rect.midY)
                var allocatedCells = Path()
                for allocatedIndex in starts[index]..<(starts[index] + geometry.allocations[index]) {
                    allocatedCells.addRect(geometry.rect(cellIndex: allocatedIndex))
                }
                return target(
                    time: Double(index), value: value.value, anchor: center, heading: value.label,
                    rows: [
                        row(
                            LivelineStrings.labelValue, configuration.formatValue(value.value),
                            LivelineRenderer.advancedColor(index: index, colors: style.colors, palette: palette)),
                        row(LivelineStrings.labelShare, percent(shares[index]), palette.gridLabel),
                    ], region: .path(allocatedCells))
            }

        case .volumeProfile(let levels, let style):
            let geometry = LivelineAdvancedLayout.volumeProfile(
                levels: levels, style: style, layout: layout, textScale: textScale)
            guard !geometry.levels.isEmpty else { return [] }
            return geometry.levels.enumerated().map { index, level in
                let rect = geometry.rect(at: index)
                return target(
                    time: level.price, value: level.volume, anchor: CGPoint(x: rect.midX, y: rect.midY),
                    heading: configuration.formatValue(level.price),
                    rows: [
                        row(LivelineStrings.labelVolume, configuration.formatValue(level.volume), palette.line)
                    ], region: .rect(rect))
            }

        case .renko(let series, let style):
            let bricks = series.bricks
            guard !bricks.isEmpty else { return [] }
            let geometry = LivelineAdvancedLayout.renko(bricks: bricks, style: style, layout: layout)
            var hits = DirectTargets(location: targetLocation, count: bricks.count)
            for (index, brick) in bricks.enumerated() {
                let rect = geometry.rect(at: index, layout: layout)
                let anchor = CGPoint(x: rect.midX, y: rect.midY)
                let mark = DirectMark(
                    time: Double(index), value: brick.close, anchor: anchor, shape: .rect(rect))
                guard let region = hits.region(for: mark) else { continue }
                let color = brick.isRising ? (style.upColor ?? palette.line) : style.downColor
                func rows() -> [LivelineTooltipRow] {
                    var rows = [
                        row(LivelineStrings.labelOpen, configuration.formatValue(brick.open), color),
                        row(LivelineStrings.labelClose, configuration.formatValue(brick.close), color),
                    ]
                    if style.showsWicks {
                        rows.append(row(LivelineStrings.labelHigh, configuration.formatValue(brick.sourceHigh), color))
                        rows.append(row(LivelineStrings.labelLow, configuration.formatValue(brick.sourceLow), color))
                    }
                    return rows
                }
                hits.append(mark.target(
                    heading: configuration.formatTime(brick.time), rows: rows(), region: region))
            }
            return hits.targets(recordMarks: recordMarks)

        case .marketDepth(let levels, let style):
            guard
                let geometry = LivelineAdvancedLayout.marketDepth(
                    levels: levels, layout: layout, textScale: textScale)
            else { return [] }
            var hits = DirectTargets(location: targetLocation, count: geometry.curve.bids.count + geometry.curve.asks.count)
            for side in LivelineMarketDepthLayout.Side.allCases {
                let label = side == .bid ? LivelineStrings.labelBid : LivelineStrings.labelAsk
                let color = side == .bid ? style.bidColor : style.askColor
                let points = geometry.levels(for: side)
                for (index, point) in points.enumerated() {
                    let step = geometry.step(at: index, for: side)
                    let mark = DirectMark(
                        time: point.time, value: point.value, anchor: step.center,
                        shape: .step(startY: step.start.y, endX: step.end.x, width: max(12, style.resolvedLineWidth)))
                    guard let region = hits.region(for: mark) else { continue }
                    hits.append(mark.target(
                        heading: configuration.formatValue(point.time),
                        rows: [row(label, configuration.formatValue(point.value), color)],
                        region: region))
                }
            }
            return hits.targets(recordMarks: recordMarks)

        case .pointAndFigure(let series, let style):
            let columns = series.columns
            guard !columns.isEmpty else { return [] }
            let geometry = LivelineAdvancedLayout.pointAndFigure(
                columns: columns, style: style, layout: layout, textScale: textScale)
            return columns.map { column in
                let top = geometry.y(column.high)
                let bottom = geometry.y(column.low)
                let minY = min(top, bottom) - geometry.box / 2
                let maxY = max(top, bottom) + geometry.box / 2
                let rect = CGRect(
                    x: geometry.x(column: column) - geometry.slot / 2,
                    y: minY, width: geometry.slot,
                    height: max(maxY - minY, geometry.box))
                let center = CGPoint(x: rect.midX, y: rect.midY)
                let color = column.isRising ? (style.risingColor ?? palette.line) : style.fallingColor
                return target(
                    time: Double(column.index), value: column.high, anchor: center,
                    heading: String(format: LivelineStrings.labelColumnFormat, column.index + 1),
                    rows: [
                        row(LivelineStrings.labelLow, configuration.formatValue(column.low), color),
                        row(LivelineStrings.labelHigh, configuration.formatValue(column.high), color),
                        row(LivelineStrings.labelBoxes, "\(column.boxCount)", color),
                    ], region: .rect(rect))
            }

        case .heikinAshi(let series, _):
            let visible = series.candles
                .filter { $0.time >= layout.leftEdge - 2 && $0.time <= layout.rightEdge }
            return nearestTimed(
                visible, targetLocation: targetLocation, layout: layout, time: \.time
            )
                .map { candle in
                    let center = CGPoint(
                        x: layout.x(for: candle.time), y: layout.y(for: candle.close))
                    return target(
                        time: candle.time,
                        value: candle.close,
                        anchor: center,
                        heading: configuration.formatTime(candle.time),
                        rows: ohlcRows(candle, palette: palette, configuration: configuration),
                        region: .x
                    )
                }

        case .ohlcVolume(let values, let style):
            guard
                let geometry = LivelineAdvancedLayout.ohlcVolume(
                    values: values, style: style, layout: layout)
            else { return [] }
            return nearestTimed(
                geometry.values, targetLocation: targetLocation, layout: layout, time: \.time
            ).map { value in
                let center = CGPoint(
                    x: layout.x(for: value.time), y: geometry.priceY(value.close))
                let color = value.close >= value.open ? (style.upColor ?? palette.line) : style.downColor
                let candle = LivelineCandle(
                    time: value.time, open: value.open, high: value.high, low: value.low,
                    close: value.close)
                return target(
                    time: value.time, value: value.close, anchor: center,
                    heading: configuration.formatTime(value.time),
                    rows: ohlcRows(
                        candle, palette: palette, configuration: configuration, accent: color)
                        + [
                            row(
                                LivelineStrings.labelVolume, configuration.formatValue(value.volume),
                                palette.gridLabel)
                        ],
                    region: .x)
            }
        }
    }

    private static func ohlcRows(
        _ candle: LivelineCandle,
        palette: LivelinePalette,
        configuration: LivelineChartConfiguration,
        accent: Color? = nil
    ) -> [LivelineTooltipRow] {
        let highlight = accent ?? palette.line
        return [
            row(LivelineStrings.labelOpen, configuration.formatValue(candle.open), palette.gridLabel),
            row(LivelineStrings.labelHigh, configuration.formatValue(candle.high), highlight),
            row(LivelineStrings.labelLow, configuration.formatValue(candle.low), palette.gridLabel),
            row(LivelineStrings.labelClose, configuration.formatValue(candle.close), highlight),
        ]
    }

    private static func nearestTimed<Element>(
        _ elements: [Element],
        targetLocation: CGPoint?,
        layout: LivelineLayout,
        time: KeyPath<Element, TimeInterval>
    ) -> [Element] {
        guard let targetLocation, !elements.isEmpty else { return elements }
        let targetTime = layout.time(for: targetLocation.x)
        var lower = 0
        var upper = elements.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if elements[middle][keyPath: time] < targetTime {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        if lower == 0 { return [elements[0]] }
        if lower == elements.count { return [elements[elements.count - 1]] }
        let before = elements[lower - 1]
        let after = elements[lower]
        return targetTime - before[keyPath: time] <= after[keyPath: time] - targetTime
            ? [before] : [after]
    }

    private static func networkEdgeRegion(
        from start: CGPoint,
        to end: CGPoint,
        hitWidth: CGFloat
    ) -> LivelineInteractionRegion {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > CGFloat.ulpOfOne else {
            return .circle(center: start, radius: hitWidth / 2)
        }
        let halfWidth = hitWidth / 2
        let offset = CGPoint(x: -dy / length * halfWidth, y: dx / length * halfWidth)
        var path = Path()
        path.move(to: CGPoint(x: start.x + offset.x, y: start.y + offset.y))
        path.addLine(to: CGPoint(x: end.x + offset.x, y: end.y + offset.y))
        path.addLine(to: CGPoint(x: end.x - offset.x, y: end.y - offset.y))
        path.addLine(to: CGPoint(x: start.x - offset.x, y: start.y - offset.y))
        path.closeSubpath()
        return .path(path)
    }

    /// Geometry from one frame, with no tooltip strings, formatters or view state.
    /// Keep step endpoints inline so a dense staircase needs no array per step.
    struct DirectMark {
        enum Shape {
            case step(startY: CGFloat, endX: CGFloat, width: CGFloat)
            case polyline([CGPoint])
            case circle(CGFloat)
            case rect(CGRect)
        }

        let time: TimeInterval
        let value: Double
        let anchor: CGPoint
        let shape: Shape

        func target(heading: String?, rows: [LivelineTooltipRow], region: LivelineInteractionRegion)
            -> LivelineInteractionTarget {
            LivelineAdvancedInteractionBuilder.target(
                time: time, value: value, anchor: anchor, heading: heading, rows: rows, region: region)
        }

        func region(near location: CGPoint?) -> LivelineInteractionRegion? {
            switch shape {
            case let .step(startY, endX, width):
                let start = CGPoint(x: anchor.x, y: startY)
                let end = CGPoint(x: endX, y: anchor.y)
                return strokeRegion([start, anchor, end], width: width, at: location)
            case .polyline(let points):
                return strokeRegion(points, width: 12, at: location)
            case .circle(let radius):
                return .circle(center: anchor, radius: radius)
            case .rect(let rect):
                return .rect(rect)
            }
        }

        // Both the frame and any later pointer events use this exact test.
        // Strict comparison preserves the first hit when anchors tie.
        func hit(at location: CGPoint, bestDistance: inout CGFloat) -> LivelineInteractionRegion? {
            let distance = LivelineHoverResolver.distanceSquared(location, anchor)
            guard distance < bestDistance, let region = region(near: location),
                  LivelineHoverResolver.contains(location, region: region) else { return nil }
            bestDistance = distance
            return region
        }

        static func hover(at location: CGPoint, in marks: [Self]) -> LivelineHoverPoint? {
            var bestDistance = CGFloat.infinity
            var best: LivelineHoverPoint?
            for mark in marks where mark.hit(at: location, bestDistance: &bestDistance) != nil {
                best = LivelineHoverPoint(
                    time: mark.time, value: mark.value, x: mark.anchor.x, y: mark.anchor.y)
            }
            return best
        }
    }

    /// Only for direct hits. An x-only target can win without containing the pointer.
    /// With no pointer, tvOS navigation needs every target in its original order.
    private struct DirectTargets {
        let location: CGPoint?
        private var bestDistance = CGFloat.infinity
        private var best: (() -> LivelineInteractionTarget)?
        private var all: [LivelineInteractionTarget] = []
        private var marks: [DirectMark] = []

        init(location: CGPoint?, count: Int) {
            self.location = location
            if location == nil {
                all.reserveCapacity(count)
            } else {
                marks.reserveCapacity(count)
            }
        }

        mutating func region(for mark: DirectMark) -> LivelineInteractionRegion? {
            guard let location else { return mark.region(near: nil) }
            marks.append(mark)
            return mark.hit(at: location, bestDistance: &bestDistance)
        }

        // Defer the entire tooltip, including the heading and all row formatters,
        // until later overlapping marks have had a chance to win.
        mutating func append(_ target: @autoclosure @escaping () -> LivelineInteractionTarget) {
            if location == nil { all.append(target()) } else { best = target }
        }

        func targets(recordMarks: ([DirectMark]) -> Void) -> [LivelineInteractionTarget] {
            recordMarks(marks)
            if let best { return [best()] }
            return all
        }
    }

    /// A round stroke stays within half its width of some segment. Skip
    /// building the path only when every expanded segment box misses.
    private static func strokeRegion(
        _ points: [CGPoint], width: CGFloat, at location: CGPoint?
    ) -> LivelineInteractionRegion? {
        if let location, points.count > 1 {
            let slack = width / 2 + 1
            let nearby = points.indices.dropFirst().contains { index in
                let a = points[index - 1]
                let b = points[index]
                return location.x >= min(a.x, b.x) - slack && location.x <= max(a.x, b.x) + slack
                    && location.y >= min(a.y, b.y) - slack && location.y <= max(a.y, b.y) + slack
            }
            guard nearby else { return nil }
        }
        return polylineRegion(points, hitWidth: width)
    }

    private static func polylineRegion(
        _ points: [CGPoint],
        hitWidth: CGFloat
    ) -> LivelineInteractionRegion {
        guard let first = points.first else { return .rect(.null) }
        guard points.count > 1 else {
            return .circle(center: first, radius: hitWidth / 2)
        }
        var path = Path()
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        return .path(
            path.strokedPath(
                StrokeStyle(lineWidth: hitWidth, lineCap: .round, lineJoin: .round)))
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

    private static func row(_ label: String, _ value: String, _ color: Color) -> LivelineTooltipRow {
        LivelineTooltipRow(label: label, value: value, color: color)
    }

    private static func percent(_ fraction: Double) -> String {
        (fraction * 100).formatted(.number.precision(.fractionLength(1))) + "%"
    }
}
