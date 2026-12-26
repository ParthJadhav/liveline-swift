import Foundation

struct LivelineAdvancedAccessibilityCacheDescriptor {
    var shapes: [LivelineDataShape]
    var identifiers: [String]
    var variants: [Double]
}

extension LivelineAdvancedChartContent {
    var accessibilityEntryCount: Int {
        switch self {
        case .ecdf(let series, _):
            return series.reduce(0) { $0 + LivelineSampleChartGeometry.cumulative($1.values).count }
        case .stripPlot(let series, _):
            return series.reduce(0) { $0 + $1.values.count }
        case .violin(let series, _), .ridgeline(let series, _):
            return series.filter { !$0.values.isEmpty }.count
        case .calendarHeatmap(let values, let style):
            let values = LivelineAdvancedLayout.calendarValuesInSupportedSpan(
                values, calendar: style.calendar)
            return LivelineAdvancedLayout.calendarValuesByDay(values, calendar: style.calendar).count
        case .gantt(let tasks, _): return tasks.count
        case .chord(let links, _):
            return links.filter { $0.value > 0 }.count
                + LivelineAdvancedLayout.chordNodeTotals(links).count
        case .parallelCoordinates(let records, _):
            return records.filter { !$0.values.isEmpty }.count
        case .hexbin(let points, let style):
            return accessibilityHexbins(points: points, style: style).count
        case .bump(let series, _): return series.reduce(0) { $0 + $1.points.count }
        case .horizon(let points, _): return points.count
        case .marimekko(let columns, _):
            return columns.filter { $0.width > 0 && $0.segments.contains { $0.value > 0 } }
                .reduce(0) { $0 + $1.segments.filter { $0.value > 0 }.count }
        case .polarArea(let values, _):
            return values.filter { $0.value > 0 }.count
        case .waffle(let values, let style):
            return LivelineAdvancedLayout.allocatedWaffleValues(values, style: style).count
        case .network(let nodes, let edges, _):
            return nodes.count + edges.filter { $0.value > 0 }.count
        case .contour(let samples, _):
            return LivelineAdvancedLayout.contourSamplesByCoordinate(samples).count
        case .ternary(let points, _): return points.filter { $0.total > 0 }.count
        case .volumeProfile(let levels, _):
            return LivelineAdvancedLayout.volumeProfileLevels(levels).count
        case .renko(let series, _): return series.bricks.count
        case .heikinAshi(let series, _): return series.candles.count
        case .marketDepth(let levels, _):
            let curve = LivelineAdvancedMath.marketDepthCurve(levels)
            return curve.bids.count + curve.asks.count
        case .ohlcVolume(let values, _): return values.count
        case .pointAndFigure(let series, _): return series.columns.count
        }
    }

    func accessibilityEntries(
        formatValue: @escaping (Double) -> String,
        formatTime: @escaping (TimeInterval) -> String
    ) -> LivelineAccessibilityEntries {
        var entries = LivelineAccessibilityEntries()
        appendAccessibilityEntries(to: &entries)
        if !entries.isEmpty {
            entries.formatting = LivelineChartFormatting(value: formatValue, time: formatTime)
        }
        return entries
    }

    func appendAccessibilityEntries(to entries: inout LivelineAccessibilityEntries) {
        switch self {
        case .ecdf(let series, _):
            for (group, entry) in series.enumerated() {
                entries.append(LivelineSampleChartGeometry.cumulative(entry.values)) { index, step, format in
                    LivelineAccessibilityEntry(id: "ecdf-\(group)-\(entry.id)-\(index)", label: entry.label,
                        value: String(format: LivelineStrings.accessibilityECDFFormat, Self.percent(step.probability), format.value(step.value), step.count))
                }
            }
        case .stripPlot(let series, _):
            for (group, entry) in series.enumerated() {
                entries.append(entry.values) { index, value, format in
                    LivelineAccessibilityEntry(id: "strip-\(group)-\(entry.id)-\(index)", label: entry.label, value: format.value(value))
                }
            }
        case .violin(let series, _), .ridgeline(let series, _):
            entries.append(series.filter { !$0.values.isEmpty }) { _, series, format in
                LivelineAccessibilityEntry(
                    id: series.id,
                    label: series.label,
                    value: String(
                        format: LivelineStrings.accessibilityDistributionFormat,
                        series.values.count,
                        format.value(LivelineAdvancedMath.median(series.values)),
                        format.value(LivelineAdvancedMath.quantile(series.values, probability: 0.25)),
                        format.value(LivelineAdvancedMath.quantile(series.values, probability: 0.75))
                    )
                )
            }

        case .calendarHeatmap(let values, let style):
            let supported = LivelineAdvancedLayout.calendarValuesInSupportedSpan(
                values, calendar: style.calendar)
            let values = LivelineAdvancedLayout.calendarValuesByDay(
                supported, calendar: style.calendar).values.sorted { $0.date < $1.date }
            entries.append(values) { _, day, format in
                LivelineAccessibilityEntry(
                    id: "calendar-\(day.date.timeIntervalSinceReferenceDate)",
                    label: day.label ?? format.time(day.date.timeIntervalSince1970),
                    value: format.value(day.value)
                )
            }

        case .gantt(let tasks, let style):
            let taskByID = LivelineAdvancedLayout.ganttTasksByID(tasks)
            entries.append(tasks) { _, task, format in
                let schedule = String(
                    format: LivelineStrings.accessibilityGanttFormat,
                    format.time(task.start),
                    format.time(task.end),
                    format.value(task.end - task.start),
                    Self.percent(task.progress)
                )
                let dependencies = style.showsDependencies
                    ? task.dependencyIDs.compactMap { taskByID[$0]?.label }
                    : []
                return LivelineAccessibilityEntry(
                    id: task.id,
                    label: task.label,
                    value: dependencies.isEmpty
                        ? schedule
                        : String(
                            format: LivelineStrings.accessibilityGanttDependenciesFormat,
                            schedule,
                            dependencies.joined(separator: ", ")
                        )
                )
            }

        case .chord(let links, _):
            entries.append(LivelineAdvancedLayout.chordNodeTotals(links)) { _, node, format in
                LivelineAccessibilityEntry(
                    id: "chord-node-\(node.label)",
                    label: node.label,
                    value: String(
                        format: LivelineStrings.accessibilityNamedValueFormat,
                        LivelineStrings.labelTotal, format.value(node.value))
                )
            }
            entries.append(links.filter { $0.value > 0 }) { _, link, format in
                LivelineAccessibilityEntry(
                    id: link.id,
                    label: String(format: LivelineStrings.labelFlowRouteFormat, link.source, link.target),
                    value: format.value(link.value)
                )
            }

        case .parallelCoordinates(let records, let style):
            entries.append(records.filter { !$0.values.isEmpty }) { _, record, format in
                let values = record.values.enumerated().map { index, value in
                    String(
                        format: LivelineStrings.accessibilityNamedValueFormat,
                        LivelineAdvancedLayout.axisLabel(style.axisLabels, at: index),
                        format.value(value))
                }.joined(separator: ", ")
                return LivelineAccessibilityEntry(id: record.id, label: record.label, value: values)
            }

        case .hexbin(let points, let style):
            entries.append(accessibilityHexbins(points: points, style: style)) { _, cell, format in
                LivelineAccessibilityEntry(
                    id: "hexbin-\(cell.column)-\(cell.row)",
                    label: cell.count == 1 ? (cell.label ?? LivelineStrings.labelPoint) : LivelineStrings.labelPoint,
                    value: String(
                        format: LivelineStrings.accessibilityNamedValueFormat,
                        LivelineStrings.labelCount, "\(cell.count)")
                        + ", " + String(
                            format: LivelineStrings.accessibilityNamedValueFormat,
                            LivelineStrings.labelWeight, format.value(cell.weight))
                )
            }

        case .bump(let series, _):
            for series in series {
                entries.append(series.points) { _, point, format in
                    LivelineAccessibilityEntry(
                        id: "\(series.id)-\(point.time)",
                        label: "\(series.label), \(format.time(point.time))",
                        value: String(
                            format: LivelineStrings.accessibilityNamedValueFormat, LivelineStrings.labelRank,
                            format.value(point.rank))
                    )
                }
            }

        case .horizon(let points, _):
            entries.append(points) { _, point, format in
                LivelineAccessibilityEntry(
                    id: "horizon-\(point.time)", label: format.time(point.time), value: format.value(point.value))
            }

        case .marimekko(let columns, _):
            for column in columns where column.width > 0 {
                entries.append(column.segments.filter { $0.value > 0 }) { _, segment, format in
                    LivelineAccessibilityEntry(
                        id: "\(column.id)-\(segment.id)",
                        label: "\(column.label), \(segment.label)",
                        value: [
                            String(
                                format: LivelineStrings.accessibilityNamedValueFormat,
                                LivelineStrings.labelColumnWidth, format.value(column.width)),
                            String(
                                format: LivelineStrings.accessibilityNamedValueFormat, LivelineStrings.labelSegment,
                                format.value(segment.value)),
                        ].joined(separator: ", ")
                    )
                }
            }

        case .polarArea(let values, _):
            let positive = values.filter { $0.value > 0 }
            let shares = LivelineAdvancedMath.proportions(positive.map(\.value))
            entries.append(positive) { index, value, format in
                LivelineAccessibilityEntry(
                    id: value.id,
                    label: value.label,
                    value: "\(format.value(value.value)), \(Self.percent(shares[index]))"
                )
            }

        case .waffle(let values, let style):
            let positive = values.filter { $0.value > 0 }
            let allocations = LivelineRenderer.waffleAllocations(
                values: positive,
                cellCount: style.resolvedColumns * style.resolvedRows
            )
            let shares = LivelineAdvancedMath.proportions(positive.map(\.value))
            entries.append(positive.indices.filter { allocations[$0] > 0 }) { _, index, format in
                let value = positive[index]
                return LivelineAccessibilityEntry(
                    id: value.id,
                    label: value.label,
                    value: "\(format.value(value.value)), \(Self.percent(shares[index]))"
                )
            }

        case .network(let nodes, let edges, _):
            var labelsByID: [String: String] = [:]
            for node in nodes where labelsByID[node.id] == nil { labelsByID[node.id] = node.label }
            entries.append(nodes) { index, node, format in
                let connections = nodes.firstIndex { $0.id == node.id } == index
                    ? edges.filter { $0.source == node.id || $0.target == node.id }.count
                    : 0
                return LivelineAccessibilityEntry(
                    id: node.id,
                    label: node.label,
                    value: String(
                        format: LivelineStrings.accessibilityNetworkFormat, format.value(node.weight),
                        connections)
                )
            }
            entries.append(edges.filter { $0.value > 0 }) { [labelsByID] index, edge, format in
                LivelineAccessibilityEntry(
                    id: "network-edge-\(index)-\(edge.source)-\(edge.target)",
                    label: String(
                        format: LivelineStrings.labelFlowRouteFormat,
                        labelsByID[edge.source] ?? edge.source,
                        labelsByID[edge.target] ?? edge.target),
                    value: String(
                        format: LivelineStrings.accessibilityNamedValueFormat,
                        LivelineStrings.labelWeight, format.value(edge.value))
                )
            }

        case .contour(let samples, _):
            entries.append(LivelineAdvancedLayout.contourSamplesByCoordinate(samples)) { _, sample, format in
                LivelineAccessibilityEntry(
                    id: sample.id,
                    label: [
                        String(
                            format: LivelineStrings.accessibilityNamedValueFormat, LivelineStrings.labelX,
                            format.value(sample.x)),
                        String(
                            format: LivelineStrings.accessibilityNamedValueFormat, LivelineStrings.labelY,
                            format.value(sample.y)),
                    ].joined(separator: ", "),
                    value: format.value(sample.value)
                )
            }

        case .ternary(let points, let style):
            let axes = LivelineAdvancedLayout.ternaryAxisLabels(style.axisLabels)
            entries.append(points.filter { $0.total > 0 }) { _, point, format in
                let proportions = point.proportions
                return LivelineAccessibilityEntry(
                    id: point.id,
                    label: point.label,
                    value: String(
                        format: LivelineStrings.accessibilityTernaryFormat,
                        axes[0], Self.percent(proportions.a),
                        axes[1], Self.percent(proportions.b),
                        axes[2], Self.percent(proportions.c)
                    ) + ", " + String(
                        format: LivelineStrings.accessibilityNamedValueFormat,
                        LivelineStrings.labelMagnitude, format.value(point.magnitude))
                )
            }

        case .volumeProfile(let levels, _):
            entries.append(LivelineAdvancedLayout.volumeProfileLevels(levels)) { _, level, format in
                LivelineAccessibilityEntry(
                    id: "volume-profile-\(level.price)",
                    label: String(
                        format: LivelineStrings.accessibilityNamedValueFormat, LivelineStrings.labelPrice,
                        format.value(level.price)),
                    value: String(
                        format: LivelineStrings.accessibilityNamedValueFormat, LivelineStrings.labelVolume,
                        format.value(level.volume))
                )
            }

        case .renko(let series, let style):
            entries.append(series.bricks) { index, brick, format in
                var value = String(
                    format: LivelineStrings.accessibilityBrickFormat,
                    brick.isRising ? LivelineStrings.labelRising : LivelineStrings.labelFalling,
                    format.value(brick.open),
                    format.value(brick.close)
                )
                if style.showsWicks {
                    value += ", " + [
                        String(
                            format: LivelineStrings.accessibilityNamedValueFormat,
                            LivelineStrings.labelHigh, format.value(brick.sourceHigh)),
                        String(
                            format: LivelineStrings.accessibilityNamedValueFormat,
                            LivelineStrings.labelLow, format.value(brick.sourceLow)),
                    ].joined(separator: ", ")
                }
                return LivelineAccessibilityEntry(
                    id: "renko-\(index)",
                    label: format.time(brick.time),
                    value: value
                )
            }

        case .heikinAshi(let series, _):
            entries.append(series.candles) { _, candle, format in
                LivelineAccessibilityEntry(
                    id: "heikin-\(candle.time)",
                    label: format.time(candle.time),
                    value: Self.ohlcDescription(candle, formatValue: format.value)
                )
            }

        case .marketDepth(let levels, _):
            let curve = LivelineAdvancedMath.marketDepthCurve(levels)
            for (side, points) in [
                (LivelineStrings.labelBid, curve.bids),
                (LivelineStrings.labelAsk, curve.asks),
            ] {
                entries.append(points) { _, point, format in
                    LivelineAccessibilityEntry(
                        id: "depth-\(side)-\(point.time)",
                        label: side + ", " + String(
                            format: LivelineStrings.accessibilityNamedValueFormat,
                            LivelineStrings.labelPrice, format.value(point.time)),
                        value: String(
                            format: LivelineStrings.accessibilityNamedValueFormat,
                            LivelineStrings.labelVolume, format.value(point.value))
                    )
                }
            }

        case .ohlcVolume(let values, _):
            entries.append(values) { _, value, format in
                let candle = LivelineCandle(
                    time: value.time, open: value.open, high: value.high, low: value.low, close: value.close)
                return LivelineAccessibilityEntry(
                    id: "ohlc-volume-\(value.time)",
                    label: format.time(value.time),
                    value: String(
                        format: LivelineStrings.accessibilityCandleVolumeFormat,
                        Self.ohlcDescription(candle, formatValue: format.value),
                        format.value(value.volume)
                    )
                )
            }

        case .pointAndFigure(let series, _):
            entries.append(series.columns) { _, column, format in
                LivelineAccessibilityEntry(
                    id: "point-figure-\(column.index)",
                    label: String(
                        format: LivelineStrings.accessibilityPointFigureLabelFormat,
                        column.isRising ? LivelineStrings.labelRising : LivelineStrings.labelFalling,
                        column.isRising ? "X" : "O",
                        column.index + 1
                    ),
                    value: String(
                        format: LivelineStrings.accessibilityRangeBoxesFormat,
                        format.value(column.low),
                        format.value(column.high),
                        column.boxCount
                    )
                )
            }
        }
    }

    var accessibilityCacheDescriptor: LivelineAdvancedAccessibilityCacheDescriptor {
        let identifiers: [String]
        let variants: [Double]
        let count: Int
        switch self {
        case .ecdf(let series, _), .stripPlot(let series, _), .violin(let series, _), .ridgeline(let series, _):
            return .init(shapes: series.map { LivelineDataShape($0.values) },
                         identifiers: series.flatMap { [$0.id, $0.label] }, variants: [])
        case .calendarHeatmap(let values, let style):
            identifiers = [
                String(describing: style.calendar.identifier),
                style.calendar.timeZone.identifier,
                style.calendar.locale?.identifier ?? "",
            ] + values.map { $0.label ?? "" }
            variants = [
                Double(style.calendar.firstWeekday),
                Double(style.calendar.minimumDaysInFirstWeek),
            ] + values.flatMap { [$0.date.timeIntervalSinceReferenceDate, $0.value] }
            count = values.count
        case .gantt(let tasks, let style):
            identifiers = tasks.flatMap { [$0.id, $0.label] + $0.dependencyIDs }
            variants = [style.showsDependencies ? 1 : 0]
                + tasks.flatMap { [$0.start, $0.end, Double($0.lane), $0.progress, Double($0.dependencyIDs.count)] }
            count = tasks.count
        case .chord(let links, _):
            identifiers = links.flatMap { [$0.source, $0.target] }
            variants = links.map(\.value)
            count = links.count
        case .parallelCoordinates(let records, let style):
            identifiers = style.axisLabels + records.flatMap { [$0.id, $0.label] }
            variants = records.flatMap { [Double($0.values.count)] + $0.values }
            count = records.count
        case .hexbin(let points, let style):
            identifiers = points.flatMap { [$0.id, $0.label ?? ""] }
            variants = [Double(style.resolvedBinsAcross)]
                + points.flatMap { [$0.x, $0.y, $0.weight] }
            count = points.count
        case .bump(let series, _):
            return .init(shapes: series.map { LivelineDataShape($0.points) },
                         identifiers: series.flatMap { [$0.id, $0.label] }, variants: [])
        case .horizon(let points, _):
            identifiers = []
            variants = points.flatMap { [$0.time, $0.value] }
            count = points.count
        case .marimekko(let columns, _):
            identifiers = columns.flatMap { [$0.id, $0.label] + $0.segments.map(\.label) }
            variants = columns.flatMap { [$0.width, Double($0.segments.count)] + $0.segments.map(\.value) }
            count = columns.count
        case .polarArea(let values, _):
            identifiers = values.map(\.label)
            variants = values.map(\.value)
            count = values.count
        case .waffle(let values, let style):
            identifiers = values.map(\.label)
            variants = [Double(style.resolvedColumns), Double(style.resolvedRows)]
                + values.map(\.value)
            count = values.count
        case .network(let nodes, let edges, let style):
            identifiers =
                [style.layout.rawValue] + nodes.flatMap { [$0.id, $0.label, $0.group ?? ""] }
                + edges.flatMap { [$0.source, $0.target] }
            variants = nodes.map(\.weight) + edges.map(\.value)
            count = nodes.count + edges.count
        case .contour(let samples, _):
            identifiers = samples.map(\.id)
            variants = samples.flatMap { [$0.x, $0.y, $0.value] }
            count = samples.count
        case .ternary(let points, let style):
            identifiers = LivelineAdvancedLayout.ternaryAxisLabels(style.axisLabels)
                + points.flatMap { [$0.id, $0.label] }
            variants = points.flatMap { [$0.a, $0.b, $0.c, $0.magnitude] }
            count = points.count
        case .volumeProfile(let levels, _):
            identifiers = []
            variants = levels.flatMap { [$0.price, $0.volume] }
            count = levels.count
        case .renko(let series, let style):
            identifiers = []
            variants = [style.resolvedBrickSize, style.showsWicks ? 1 : 0]
                + series.points.flatMap { [$0.time, $0.value] }
            count = series.points.count
        case .heikinAshi(let series, _):
            identifiers = []
            variants = series.source.flatMap { [$0.time, $0.open, $0.high, $0.low, $0.close] }
            count = series.source.count
        case .marketDepth(let levels, _):
            identifiers = []
            variants = levels.flatMap { [$0.price, $0.bidSize, $0.askSize] }
            count = levels.count
        case .ohlcVolume(let values, _):
            identifiers = []
            variants = values.flatMap { [$0.time, $0.open, $0.high, $0.low, $0.close, $0.volume] }
            count = values.count
        case .pointAndFigure(let series, let style):
            identifiers = []
            variants =
                [style.resolvedBoxSize, Double(style.resolvedReversalBoxes)]
                + series.points.flatMap { [$0.time, $0.value] }
            count = series.points.count
        }
        return LivelineAdvancedAccessibilityCacheDescriptor(
            shapes: [],
            identifiers: identifiers,
            variants: [Double(count)] + variants
        )
    }

    private static func percent(_ value: Double) -> String {
        String(
            format: LivelineStrings.accessibilityPercentFormat,
            (value * 100).formatted(.number.precision(.fractionLength(1)))
        )
    }

    private func accessibilityHexbins(
        points: [LivelineXYPoint],
        style: LivelineHexbinStyle
    ) -> [LivelineHexbinCell] {
        LivelineAdvancedLayout.hexbinCellsForInspection(points: points, style: style)
    }

    private static func ohlcDescription(_ candle: LivelineCandle, formatValue: (Double) -> String) -> String {
        String(
            format: LivelineStrings.accessibilityCandleValueFormat,
            formatValue(candle.open),
            formatValue(candle.high),
            formatValue(candle.low),
            formatValue(candle.close)
        )
    }
}
