import Foundation

struct LivelineAdvancedAudioGraphDescriptor {
    var series: [LivelineAudioGraphSeries]
    var isCategorical: Bool
    var categoryOrder: [String]
    var valueRange: ClosedRange<Double>?
    var numericDomain: ClosedRange<Double>? = nil
    var usesProbabilityAxis: Bool = false
}

enum LivelineAdvancedAudioGraph {
    static func make(
        content: LivelineAdvancedChartContent,
        visibleRange: ClosedRange<TimeInterval>?,
        formatValue: (Double) -> String = { String($0) }
    ) -> LivelineAdvancedAudioGraphDescriptor {
        func timed(_ name: String, continuous: Bool, _ samples: [(TimeInterval, Double)])
            -> LivelineAudioGraphSeries
        {
            LivelineAudioGraphSeries(
                name: name,
                isContinuous: continuous,
                points: samples.compactMap { time, value in
                    guard value.isFinite, visibleRange?.contains(time) ?? true else { return nil }
                    return LivelineAudioGraphPoint(time: time, category: nil, value: value)
                }
            )
        }
        func categorical(_ name: String, _ samples: [(String, Double)]) -> LivelineAudioGraphSeries {
            LivelineAudioGraphSeries(
                name: name,
                isContinuous: false,
                points: samples.compactMap { category, value in
                    guard value.isFinite else { return nil }
                    return LivelineAudioGraphPoint(time: nil, category: category, value: value)
                }
            )
        }
        // Audio Graph uses each category label as its identity. Preserve the
        // host's units and append a round-trippable price if rounding collides.
        func priceLabels(_ prices: [Double]) -> [String] {
            let labels = prices.map(formatValue)
            guard Set(labels).count != prices.count else { return labels }
            return zip(labels, prices).map { "\($0) (\($1))" }
        }
        func categories(
            _ series: [LivelineAudioGraphSeries], order: [String], range: ClosedRange<Double>? = nil
        ) -> LivelineAdvancedAudioGraphDescriptor {
            LivelineAdvancedAudioGraphDescriptor(
                series: series, isCategorical: true, categoryOrder: order, valueRange: range)
        }
        func time(_ series: [LivelineAudioGraphSeries], range: ClosedRange<Double>? = nil)
            -> LivelineAdvancedAudioGraphDescriptor
        {
            LivelineAdvancedAudioGraphDescriptor(
                series: series, isCategorical: false, categoryOrder: [], valueRange: range)
        }

        guard !content.isEmpty else { return time([]) }
        switch content {
        case .ecdf(let series, _):
            return LivelineAdvancedAudioGraphDescriptor(
                series: series.map { entry in
                    LivelineAudioGraphSeries(name: entry.label, isContinuous: false,
                        points: LivelineSampleChartGeometry.cumulative(entry.values).map {
                            LivelineAudioGraphPoint(time: $0.value, category: nil, value: $0.probability)
                        })
                }, isCategorical: false, categoryOrder: [], valueRange: 0...1,
                numericDomain: LivelineSampleChartGeometry.domain(series), usesProbabilityAxis: true)
        case .stripPlot(let series, _):
            return categories(series.map { entry in
                categorical(entry.label, entry.values.map { (entry.label, $0) })
            }, order: series.filter { !$0.values.isEmpty }.map(\.label))
        case .violin(let series, _), .ridgeline(let series, _):
            let series = series.filter { !$0.values.isEmpty }
            let order = series.map(\.label)
            return categories(
                [
                    categorical(
                        LivelineStrings.labelMedian,
                        series.map { ($0.label, LivelineAdvancedMath.median($0.values)) }),
                    categorical(
                        LivelineStrings.labelFirstQuartile,
                        series.map { ($0.label, LivelineAdvancedMath.quantile($0.values, probability: 0.25)) }),
                    categorical(
                        LivelineStrings.labelThirdQuartile,
                        series.map { ($0.label, LivelineAdvancedMath.quantile($0.values, probability: 0.75)) }),
                ], order: order)
        case .calendarHeatmap(let values, let style):
            let supported = LivelineAdvancedLayout.calendarValuesInSupportedSpan(
                values, calendar: style.calendar)
            let values = LivelineAdvancedLayout.calendarValuesByDay(
                supported, calendar: style.calendar).values.sorted { $0.date < $1.date }
            return time([
                timed(
                    LivelineStrings.labelValue, continuous: false,
                    values.map { ($0.date.timeIntervalSince1970, $0.value) })
            ])
        case .gantt(let tasks, let style):
            let visible = tasks.filter { task in
                guard let visibleRange else { return true }
                return task.end >= visibleRange.lowerBound && task.start <= visibleRange.upperBound
            }
            // Duration and completion share an axis. Scale duration to the
            // longest visible task only when completion is also present.
            let longest = visible.reduce(0.0) { max($0, $1.end - $1.start) }
            let scale = style.showsProgress && longest > 0 ? longest : 1
            var series = [
                LivelineAudioGraphSeries(
                    name: style.showsProgress ? LivelineStrings.labelRelativeDuration : LivelineStrings.labelDuration,
                    isContinuous: false,
                    points: visible.map { task in
                        LivelineAudioGraphPoint(
                            time: max(task.start, visibleRange?.lowerBound ?? task.start),
                            category: nil, value: (task.end - task.start) / scale)
                    })
            ]
            if style.showsProgress {
                series.append(
                    LivelineAudioGraphSeries(
                        name: LivelineStrings.labelProgress,
                        isContinuous: false,
                        points: visible.map { task in
                            LivelineAudioGraphPoint(
                                time: max(task.start, visibleRange?.lowerBound ?? task.start),
                                category: nil, value: task.progress)
                        }))
            }
            return time(series, range: style.showsProgress ? 0...1 : nil)
        case .chord(let links, _):
            let nodeSamples = LivelineAdvancedLayout.chordNodeTotals(links).map {
                ($0.label, $0.value)
            }
            let linkSamples = links.filter { $0.value > 0 }.map {
                (String(format: LivelineStrings.labelFlowRouteFormat, $0.source, $0.target), $0.value)
            }
            return categories(
                [
                    categorical(LivelineStrings.labelTotal, nodeSamples),
                    categorical(LivelineStrings.labelFlow, linkSamples),
                ],
                order: nodeSamples.map(\.0) + linkSamples.map(\.0))
        case .parallelCoordinates(let records, let style):
            let axisCount = records.map(\.values.count).max() ?? 0
            let ranges = LivelineAdvancedLayout.parallelCoordinateRanges(
                records: records, axisCount: axisCount)
            let order = records.map(\.label)
            let series = (0..<axisCount).map { axis in
                categorical(
                    LivelineAdvancedLayout.axisLabel(style.axisLabels, at: axis),
                    records.compactMap {
                        guard $0.values.indices.contains(axis), ranges.indices.contains(axis) else {
                            return nil
                        }
                        return (
                            $0.label,
                            LivelineScalar.unitPosition($0.values[axis], in: ranges[axis]))
                    })
            }
            return categories(series, order: order, range: 0...1)
        case .hexbin(let points, let style):
            let cells = LivelineAdvancedLayout.hexbinCellsForInspection(
                points: points, style: style)
            let order = cells.enumerated().map { index, cell in
                cell.count == 1 ? (cell.label ?? "\(LivelineStrings.labelPoint) \(index + 1)")
                    : "\(LivelineStrings.labelPoint) \(index + 1)"
            }
            return categories(
                [
                    categorical(
                        LivelineStrings.labelCount,
                        zip(order, cells).map { ($0, Double($1.count)) }),
                    categorical(
                        LivelineStrings.labelWeight,
                        zip(order, cells).map { ($0, $1.weight) }),
                ], order: order)
        case .bump(let series, _):
            return time(
                series.map { entry in
                    timed(entry.label, continuous: true, entry.points.map { ($0.time, $0.rank) })
                })
        case .horizon(let points, _):
            let points = visibleRange.map { points.livelineVisible(in: $0) } ?? points
            return time([
                timed(LivelineStrings.labelValue, continuous: true, points.map { ($0.time, $0.value) })
            ])
        case .marimekko(let columns, _):
            let columns = columns.filter { column in
                column.width > 0 && column.segments.contains { $0.value > 0 }
            }
            let labels = columns.map(\.label)
            var segmentOrder: [(id: String, label: String)] = []
            for segment in columns.flatMap(\.segments)
            where segment.value > 0 && !segmentOrder.contains(where: { $0.id == segment.id }) {
                segmentOrder.append((segment.id, segment.label))
            }
            let segmentSeries = segmentOrder.map { segmentIdentity in
                categorical(
                    segmentIdentity.label,
                    columns.compactMap { column in
                        let value = column.segments
                            .filter { $0.id == segmentIdentity.id && $0.value > 0 }
                            .reduce(0) { $0 + $1.value }
                        return value > 0 ? (column.label, value) : nil
                    })
            }
            return categories(
                [categorical(LivelineStrings.labelColumnWidth, columns.map { ($0.label, $0.width) })]
                    + segmentSeries,
                order: labels)
        case .polarArea(let values, _):
            let positive = values.filter { $0.value > 0 }
            return categories(
                [categorical(LivelineStrings.labelValue, positive.map { ($0.label, $0.value) })],
                order: positive.map(\.label))
        case .waffle(let values, let style):
            let allocated = LivelineAdvancedLayout.allocatedWaffleValues(values, style: style)
            return categories(
                [categorical(LivelineStrings.labelValue, allocated.map { ($0.label, $0.value) })],
                order: allocated.map(\.label))
        case .network(let nodes, let edges, _):
            let nodeOrder = nodes.map(\.label)
            var firstIndexByID: [String: Int] = [:]
            for (index, node) in nodes.enumerated() where firstIndexByID[node.id] == nil {
                firstIndexByID[node.id] = index
            }
            var counts = Array(repeating: 0, count: nodes.count)
            var edgeSamples: [(String, Double)] = []
            edgeSamples.reserveCapacity(edges.count)
            for edge in edges {
                let source = firstIndexByID[edge.source]
                let target = firstIndexByID[edge.target]
                // Each edge counts once per distinct endpoint, even before normalization.
                if let source { counts[source] += 1 }
                if let target, target != source { counts[target] += 1 }

                guard edge.value > 0 else { continue }
                let route = String(
                    format: LivelineStrings.labelFlowRouteFormat,
                    source.map { nodeOrder[$0] } ?? edge.source,
                    target.map { nodeOrder[$0] } ?? edge.target)
                edgeSamples.append((route, edge.value))
            }
            let connectionSamples = nodes.indices.map {
                (nodeOrder[$0], Double(counts[$0]))
            }
            return categories(
                [
                    categorical(LivelineStrings.labelWeight, nodes.map { ($0.label, $0.weight) }),
                    categorical(LivelineStrings.labelConnections, connectionSamples),
                    categorical(LivelineStrings.labelFlow, edgeSamples),
                ], order: nodeOrder + edgeSamples.map(\.0))
        case .contour(let samples, _):
            let samples = LivelineAdvancedLayout.contourSamplesByCoordinate(samples)
            let order = samples.map(\.id)
            return categories(
                [categorical(LivelineStrings.labelValue, zip(order, samples).map { ($0, $1.value) })],
                order: order)
        case .ternary(let points, let style):
            let valid = points.filter { $0.total > 0 }
            let order = valid.map(\.label)
            let axes = LivelineAdvancedLayout.ternaryAxisLabels(style.axisLabels)
            let magnitudes = LivelineTernaryMagnitudeScale(valid)
            return categories(
                [
                    categorical(axes[0], valid.map { ($0.label, $0.proportions.a) }),
                    categorical(axes[1], valid.map { ($0.label, $0.proportions.b) }),
                    categorical(axes[2], valid.map { ($0.label, $0.proportions.c) }),
                    categorical(
                        LivelineStrings.labelRelativeMagnitude,
                        valid.map { ($0.label, magnitudes.fraction($0)) }),
                ], order: order, range: 0...1)
        case .volumeProfile(let levels, _):
            let levels = LivelineAdvancedLayout.volumeProfileLevels(levels)
            let order = priceLabels(levels.map(\.price))
            return categories(
                [categorical(LivelineStrings.labelVolume, zip(order, levels).map { ($0, $1.volume) })],
                order: order)
        case .renko(let series, let style):
            let bricks = series.bricks
            let order = bricks.indices.map {
                String(format: LivelineStrings.labelColumnFormat, $0 + 1)
            }
            var audioSeries = [
                categorical(LivelineStrings.labelClose, zip(order, bricks).map { ($0, $1.close) })
            ]
            if style.showsWicks {
                audioSeries.append(
                    categorical(
                        LivelineStrings.labelHigh,
                        zip(order, bricks).map { ($0, $1.sourceHigh) }))
                audioSeries.append(
                    categorical(
                        LivelineStrings.labelLow,
                        zip(order, bricks).map { ($0, $1.sourceLow) }))
            }
            return categories(
                audioSeries,
                order: order)
        case .heikinAshi(let series, _):
            let candles = visibleRange.map { series.candles.livelineVisible(in: $0) } ?? series.candles
            return time(candleSeries(candles, timed: timed))
        case .marketDepth(let levels, _):
            let curve = LivelineAdvancedMath.marketDepthCurve(levels)
            let prices = Array(Set((curve.bids + curve.asks).map(\.time))).sorted()
            let order = priceLabels(prices)
            let labels = Dictionary(uniqueKeysWithValues: zip(prices, order))
            return categories([
                categorical(
                    LivelineStrings.labelBid,
                    curve.bids.map { (labels[$0.time] ?? String($0.time), $0.value) }),
                categorical(
                    LivelineStrings.labelAsk,
                    curve.asks.map { (labels[$0.time] ?? String($0.time), $0.value) }),
            ], order: order)
        case .ohlcVolume(let values, _):
            let visible = values.filter { visibleRange?.contains($0.time) ?? true }
            let priceMinimum = visible.map(\.low).min() ?? 0
            let priceMaximum = visible.map(\.high).max() ?? 1
            let priceDomain = priceMinimum...priceMaximum
            let volumeDomain = 0...max(visible.map(\.volume).max() ?? 0, 1)
            let candles = visible.map {
                LivelineCandle(
                    time: $0.time,
                    open: LivelineScalar.unitPosition($0.open, in: priceDomain),
                    high: LivelineScalar.unitPosition($0.high, in: priceDomain),
                    low: LivelineScalar.unitPosition($0.low, in: priceDomain),
                    close: LivelineScalar.unitPosition($0.close, in: priceDomain))
            }
            return time(
                candleSeries(candles, timed: timed)
                    + [
                        timed(
                            LivelineStrings.labelVolume,
                            continuous: false,
                            visible.map {
                                ($0.time, LivelineScalar.unitPosition($0.volume, in: volumeDomain))
                            })
                    ],
                range: 0...1
            )
        case .pointAndFigure(let series, _):
            let columns = series.columns
            let order = columns.map { String(format: LivelineStrings.labelColumnFormat, $0.index + 1) }
            return categories(
                [
                    categorical(LivelineStrings.labelLow, zip(order, columns).map { ($0, $1.low) }),
                    categorical(LivelineStrings.labelHigh, zip(order, columns).map { ($0, $1.high) }),
                ], order: order)
        }
    }

    private static func candleSeries(
        _ candles: [LivelineCandle],
        timed: (String, Bool, [(TimeInterval, Double)]) -> LivelineAudioGraphSeries
    ) -> [LivelineAudioGraphSeries] {
        [
            timed(LivelineStrings.labelClose, true, candles.map { ($0.time, $0.close) }),
            timed(LivelineStrings.labelOpen, false, candles.map { ($0.time, $0.open) }),
            timed(LivelineStrings.labelHigh, false, candles.map { ($0.time, $0.high) }),
            timed(LivelineStrings.labelLow, false, candles.map { ($0.time, $0.low) }),
        ]
    }
}
