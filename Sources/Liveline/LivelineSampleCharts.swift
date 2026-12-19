import SwiftUI

/// Appearance of an empirical cumulative distribution. Observations are never smoothed.
public struct LivelineECDFStyle: Sendable {
    public var lineWidth: CGFloat
    public var showsLabels: Bool
    public var colors: [Color]

    public init(lineWidth: CGFloat = 2, showsLabels: Bool = true, colors: [Color] = []) {
        self.lineWidth = lineWidth
        self.showsLabels = showsLabels
        self.colors = colors
    }

    var resolvedLineWidth: CGFloat { lineWidth.livelineClamped(0.5, 12, fallback: 2) }
}

/// Appearance of individual observations arranged in categorical rows.
public struct LivelineStripPlotStyle: Sendable {
    public var pointRadius: CGFloat
    /// Fraction of each row available for perpendicular, deterministic jitter.
    public var jitter: CGFloat
    public var opacity: Double
    public var showsLabels: Bool
    public var colors: [Color]

    public init(
        pointRadius: CGFloat = 3, jitter: CGFloat = 0.65, opacity: Double = 0.7,
        showsLabels: Bool = true, colors: [Color] = []
    ) {
        self.pointRadius = pointRadius
        self.jitter = jitter
        self.opacity = opacity
        self.showsLabels = showsLabels
        self.colors = colors
    }

    var resolvedPointRadius: CGFloat { pointRadius.livelineClamped(0.5, 12, fallback: 3) }
    var resolvedJitter: CGFloat { jitter.livelineClamped(0, 1, fallback: 0.65) }
    var resolvedOpacity: Double { opacity.livelineClamped(0, 1, fallback: 0.7) }
}

extension LivelineChart {
    /// Creates right-continuous empirical cumulative probabilities, aggregating tied observations.
    public init(
        ecdf series: [LivelineDistributionSeries], color: Color = Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255),
        style: LivelineECDFStyle = .init(), configuration: LivelineChartConfiguration = .init()
    ) {
        self.init(content: .advanced(.ecdf(series, style)), accent: color, configuration: configuration)
    }

    /// Creates categorical rows of actual samples with stable perpendicular jitter.
    public init(
        stripPlot series: [LivelineDistributionSeries], color: Color = Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255),
        style: LivelineStripPlotStyle = .init(), configuration: LivelineChartConfiguration = .init()
    ) {
        self.init(content: .advanced(.stripPlot(series, style)), accent: color, configuration: configuration)
    }
}

struct LivelineECDFStep: Equatable {
    var value: Double
    var count: Int
    var probability: Double
}

struct LivelineECDFSeries {
    var series: LivelineDistributionSeries
    var steps: [LivelineECDFStep]
}

/// Pure geometry shared by rendering and interaction; numeric data never passes through a time axis.
enum LivelineSampleChartGeometry {
    static func cumulative(_ values: [Double]) -> [LivelineECDFStep] {
        let values = values.filter(\.isFinite).sorted()
        var steps: [LivelineECDFStep] = []
        for (index, value) in values.enumerated() {
            if steps.last?.value == value {
                steps[steps.count - 1].count += 1
                steps[steps.count - 1].probability = Double(index + 1) / Double(values.count)
            } else {
                steps.append(.init(value: value, count: 1, probability: Double(index + 1) / Double(values.count)))
            }
        }
        return steps
    }

    static func domain(_ series: [LivelineDistributionSeries]) -> ClosedRange<Double> {
        var lower = Double.infinity
        var upper = -Double.infinity
        for entry in series {
            for value in entry.values where value.isFinite {
                lower = min(value, lower)
                upper = max(value, upper)
            }
        }
        guard lower <= upper else { return 0...1 }
        // A constant distribution lives at the midpoint without inventing a padded numeric span.
        return lower...upper
    }

    static func audioDomain(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
        guard range.lowerBound == range.upperBound else { return range }
        let value = range.lowerBound
        let lower = value.nextDown.isFinite ? value.nextDown : value
        let upper = value.nextUp.isFinite ? value.nextUp : value
        return lower < upper ? lower...upper : 0...1
    }

    static func x(_ value: Double, domain: ClosedRange<Double>, body: CGRect, rtl: Bool) -> CGFloat {
        let fraction = CGFloat(LivelineScalar.unitPosition(value, in: domain))
        return rtl ? body.maxX - fraction * body.width : body.minX + fraction * body.width
    }

    static func showsAxisLabels(layout: LivelineLayout, textScale: LivelineTextScale) -> Bool {
        LivelineRenderer.advancedPlotRect(layout).height >= textScale.scaled(45)
    }

    static func body(layout: LivelineLayout, textScale: LivelineTextScale, leftGutter: CGFloat, inset: CGFloat) -> CGRect {
        let plot = LivelineRenderer.advancedPlotRect(layout)
        let gutter = min(leftGutter, plot.width * 0.3)
        let bottom = showsAxisLabels(layout: layout, textScale: textScale) ? textScale.scaled(25) : 0
        let padding = min(inset, max(0, (plot.width - gutter) * 0.45), max(0, (plot.height - bottom) * 0.45))
        return CGRect(
            x: plot.minX + (layout.isRTL ? 0 : gutter) + padding,
            y: plot.minY + padding,
            width: max(plot.width - gutter - padding * 2, 0.1),
            height: max(plot.height - bottom - padding * 2, 0.1))
    }

    static func ecdfLegendCount(layout: LivelineLayout, textScale: LivelineTextScale, style: LivelineECDFStyle, count: Int) -> Int {
        guard style.showsLabels else { return 0 }
        let base = body(layout: layout, textScale: textScale, leftGutter: textScale.scaled(40), inset: style.resolvedLineWidth * 0.5)
        return min(count, 3, max(0, Int(base.height * 0.3 / textScale.scaled(14))))
    }

    static func ecdfBody(layout: LivelineLayout, textScale: LivelineTextScale, style: LivelineECDFStyle, count: Int) -> CGRect {
        let base = body(layout: layout, textScale: textScale, leftGutter: textScale.scaled(40), inset: style.resolvedLineWidth * 0.5)
        let keyHeight = textScale.scaled(14) * CGFloat(ecdfLegendCount(layout: layout, textScale: textScale, style: style, count: count))
        return CGRect(x: base.minX, y: base.minY + keyHeight, width: base.width, height: max(base.height - keyHeight, 0.1))
    }

    static func stepVertices(_ steps: [LivelineECDFStep], domain: ClosedRange<Double>, body: CGRect, rtl: Bool) -> [CGPoint] {
        guard !steps.isEmpty else { return [] }
        var vertices = [CGPoint(x: rtl ? body.maxX : body.minX, y: body.maxY)]
        var probability = 0.0
        for step in steps {
            let x = x(step.value, domain: domain, body: body, rtl: rtl)
            vertices.append(CGPoint(x: x, y: body.maxY - CGFloat(probability) * body.height))
            probability = step.probability
            vertices.append(CGPoint(x: x, y: body.maxY - CGFloat(probability) * body.height))
        }
        vertices.append(CGPoint(x: rtl ? body.minX : body.maxX, y: body.minY))
        return vertices
    }

    static func stripMarks(series: [LivelineDistributionSeries], style: LivelineStripPlotStyle, body: CGRect, rtl: Bool) -> [LivelineStripMark] {
        let series = series.filter { !$0.values.isEmpty }
        let domain = domain(series)
        let stride = body.height / CGFloat(max(series.count, 1))
        let radius = min(style.resolvedPointRadius, stride * 0.4, body.width * 0.1)
        var marks: [LivelineStripMark] = []
        for (group, entry) in series.enumerated() {
            for (index, value) in entry.values.enumerated() where value.isFinite {
                // Irrational rotation yields stable spread without process-randomized hash seeds.
                let fraction = (Double(index) * 0.6180339887498949).truncatingRemainder(dividingBy: 1)
                let offset = CGFloat(fraction - 0.5) * max(0, stride - radius * 2) * style.resolvedJitter
                marks.append(.init(
                    group: group, index: index, value: value, radius: radius,
                    center: CGPoint(x: x(value, domain: domain, body: body, rtl: rtl),
                                    y: body.minY + stride * (CGFloat(group) + 0.5) + offset)))
            }
        }
        return marks
    }
}

struct LivelineStripMark: Equatable {
    var group: Int
    var index: Int
    var value: Double
    var radius: CGFloat
    var center: CGPoint
}

extension LivelineRenderer {
    /// Fit a single label in its own gutter, using a bounded number of measurements.
    static func sampleLabel(_ label: String, context: GraphicsContext, font: Font, width: CGFloat) -> String {
        guard width > 0 else { return "" }
        let characters = Array(label.prefix(256))
        let original = String(characters)
        if label.count <= 256, measureText(original, context: context, font: font).width <= width { return original }
        guard measureText("…", context: context, font: font).width <= width else { return "" }
        var lower = 0
        var upper = characters.count
        while lower < upper {
            let middle = (lower + upper + 1) / 2
            let candidate = String(characters.prefix(middle)) + "…"
            if measureText(candidate, context: context, font: font).width <= width {
                lower = middle
            } else {
                upper = middle - 1
            }
        }
        return String(characters.prefix(lower)) + "…"
    }

    static func drawSampleChart(
        context: inout GraphicsContext, state: LivelineRenderState, content: LivelineAdvancedChartContent,
        layout: LivelineLayout, palette: LivelinePalette, configuration: LivelineChartConfiguration,
        reveal: Double, textScale: LivelineTextScale, drawMarks: Bool, drawLabels: Bool
    ) {
        let series: [LivelineDistributionSeries]
        let body: CGRect
        switch content {
        case .ecdf(let data, let style):
            series = data.filter { !$0.values.isEmpty }
            body = LivelineSampleChartGeometry.ecdfBody(layout: layout, textScale: textScale, style: style, count: series.count)
            let domain = LivelineSampleChartGeometry.domain(series)
            if drawMarks {
                var layer = context
                layer.opacity *= reveal
                for (index, entry) in state.ecdfSeries(series).enumerated() {
                    let vertices = LivelineSampleChartGeometry.stepVertices(entry.steps, domain: domain, body: body, rtl: layout.isRTL)
                    var path = Path()
                    if let first = vertices.first { path.move(to: first) }
                    for point in vertices.dropFirst() { path.addLine(to: point) }
                    layer.stroke(path, with: .color(advancedColor(index: index, colors: style.colors, palette: palette)),
                                 style: StrokeStyle(lineWidth: min(style.resolvedLineWidth, body.width * 0.2, body.height * 0.2), lineCap: .round, lineJoin: .round))
                }
            }
            if drawLabels {
                let plot = advancedPlotRect(layout)
                let axisWidth = max(0, (layout.isRTL ? plot.maxX - body.maxX : body.minX - plot.minX) - textScale.scaled(5))
                let probabilities = LivelineSampleChartGeometry.showsAxisLabels(layout: layout, textScale: textScale)
                    ? (body.height >= textScale.scaled(28) ? [0.0, 0.5, 1.0] : [0.0, 1.0]) : []
                for probability in probabilities {
                    let label = probability.formatted(.percent.precision(.fractionLength(0)))
                    guard measureText(label, context: context, font: textScale.font(10)).width <= axisWidth else { continue }
                    let y = body.maxY - CGFloat(probability) * body.height
                    drawText(label, context: &context,
                             at: CGPoint(x: layout.isRTL ? body.maxX + textScale.scaled(5) : body.minX - textScale.scaled(5), y: y),
                             anchor: layout.isRTL ? .leading : .trailing, color: palette.gridLabel, font: textScale.font(10))
                }
                if style.showsLabels {
                    // The key has its own gutter; tooltip headings retain full labels.
                    let keyCount = LivelineSampleChartGeometry.ecdfLegendCount(layout: layout, textScale: textScale, style: style, count: series.count)
                    for (index, entry) in series.prefix(keyCount).enumerated() {
                        drawText(sampleLabel(entry.label, context: context, font: textScale.font(10), width: body.width), context: &context,
                                 at: CGPoint(x: body.midX, y: body.minY - textScale.scaled(14) * (CGFloat(keyCount - index) - 0.5)),
                                 anchor: .center, color: advancedColor(index: index, colors: style.colors, palette: palette), font: textScale.font(10))
                    }
                }
            }
        case .stripPlot(let data, let style):
            series = data.filter { !$0.values.isEmpty }
            body = LivelineSampleChartGeometry.body(layout: layout, textScale: textScale, leftGutter: style.showsLabels ? textScale.scaled(82) : 0, inset: style.resolvedPointRadius)
            if drawMarks {
                var layer = context
                layer.opacity *= reveal
                for mark in LivelineSampleChartGeometry.stripMarks(series: series, style: style, body: body, rtl: layout.isRTL) {
                    layer.fill(Path(ellipseIn: CGRect(x: mark.center.x - mark.radius, y: mark.center.y - mark.radius, width: mark.radius * 2, height: mark.radius * 2)),
                               with: .color(advancedColor(index: mark.group, colors: style.colors, palette: palette).opacity(style.resolvedOpacity)))
                }
            }
            if drawLabels, style.showsLabels {
                let stride = body.height / CGFloat(max(series.count, 1))
                let every = max(1, Int(ceil(textScale.scaled(14) / stride)))
                for (index, entry) in series.enumerated() where index % every == 0 {
                    let plot = advancedPlotRect(layout)
                    let labelWidth = max(0, (layout.isRTL ? plot.maxX - body.maxX : body.minX - plot.minX) - textScale.scaled(5))
                    drawText(sampleLabel(entry.label, context: context, font: textScale.font(10), width: labelWidth), context: &context,
                             at: CGPoint(x: layout.isRTL ? body.maxX + textScale.scaled(5) : body.minX - textScale.scaled(5), y: body.minY + stride * (CGFloat(index) + 0.5)),
                             anchor: layout.isRTL ? .leading : .trailing, color: palette.gridLabel, font: textScale.font(10))
                }
            }
        default: return
        }
        if drawLabels, LivelineSampleChartGeometry.showsAxisLabels(layout: layout, textScale: textScale) {
            let domain = LivelineSampleChartGeometry.domain(series)
            let ticks = domain.lowerBound == domain.upperBound ? [domain.lowerBound] : [domain.lowerBound, domain.upperBound]
            for value in ticks {
                drawText(sampleLabel(configuration.formatValue(value), context: context, font: textScale.font(10), width: ticks.count == 1 ? body.width : body.width * 0.45), context: &context,
                         at: CGPoint(x: LivelineSampleChartGeometry.x(value, domain: domain, body: body, rtl: layout.isRTL), y: body.maxY + textScale.scaled(8)),
                         anchor: ticks.count == 1 ? .top : ((value == domain.lowerBound) != layout.isRTL ? .topLeading : .topTrailing), color: palette.gridLabel, font: textScale.font(10))
            }
        }
    }
}
