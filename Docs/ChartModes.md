# SwiftUI chart recipes

## Quick Start

```swift
import Liveline
import SwiftUI

struct PriceChart: View {
    let points: [LivelinePoint]
    let latest: Double

    var body: some View {
        LivelineChart(
            data: points,
            value: latest,
            color: .blue,
            configuration: LivelineChartConfiguration(
                theme: .dark,
                window: 60,
                showValue: true,
                valueMomentumColor: true,
                formatValue: { "$" + $0.formatted(.number.precision(.fractionLength(2))) }
            )
        )
        .frame(height: 280)
        .background(Color(red: 10 / 255, green: 10 / 255, blue: 10 / 255))
    }
}
```

Each point uses Unix seconds:

```swift
LivelinePoint(time: Date().timeIntervalSince1970, value: 42125.44)
```

## Dither Style

Every chart can opt into the same native ordered-dither effect through its
configuration. The chart-specific `style` argument still controls geometry;
`LivelineChartConfiguration.style` controls the universal rendering treatment.

```swift
let configuration = LivelineChartConfiguration(
    theme: .dark,
    style: .dither(
        LivelineDitherStyle(
            variant: .gradient,   // .gradient, .dotted, .hatched, .solid
            bloom: .aura,         // .off, .low, .high, .aura
            cellSize: 2,
            intensity: 1,
            sparkleDensity: 0.018,
            animationSpeed: 1,
            maximumFramesPerSecond: 30
        )
    )
)

LivelineChart(data: points, value: latest, configuration: configuration)
LivelineChart(donut: categories, configuration: configuration)
```

To switch a whole hierarchy at once, apply the container override. Passing
`nil` restores each chart's own configured style:

```swift
Dashboard()
    .livelineChartStyle(isDithered ? .dither(LivelineDitherStyle()) : nil)
```

The effect uses a 4×4 Bayer texture, coloured bloom, and deterministic winking
sparkles. It is clipped to chart marks so axes, labels, and tooltips stay crisp.
Set `animated: false` for a static treatment. Reduce Motion freezes dither
animation automatically.

Animated dither defaults to 30 FPS to keep dashboards with several simultaneous
charts responsive. Set `maximumFramesPerSecond` up to 120 when a higher refresh
rate is worth the additional rendering cost. Standard-style realtime charts
continue using their 60 FPS rendering policy.

Scrubbing and tooltips work across every chart family. Cartesian charts select
the nearest time bucket; timelines and heatmaps hit-test their cells; donut,
radar, gauge, and funnel charts resolve the touched segment or axis. Compound
marks show structured rows such as OHLC values, quartiles, ranges, and stacked
series contributions.

## Chart Modes

Line:

```swift
LivelineChart(data: ticks, value: latest)
    .frame(height: 260)
```

Candlestick:

```swift
LivelineChart(
    data: ticks,
    value: latest,
    candles: candles,
    candleWidth: 60,
    liveCandle: liveCandle,
    lineData: ticks,
    lineValue: latest,
    configuration: LivelineChartConfiguration(lineMode: false)
)
.frame(height: 280)
```

Multi-series:

```swift
LivelineChart(series: [
    LivelineSeries(id: "alpha", data: alpha, value: alphaLatest, color: .blue, label: "Alpha"),
    LivelineSeries(id: "beta", data: beta, value: betaLatest, color: .red, label: "Beta")
])
.frame(height: 260)
```

Bars:

```swift
LivelineChart(
    bars: buckets,
    style: LivelineBarStyle(widthRatio: 0.7, cornerRadius: 3, baseline: 0)
)
.frame(height: 260)
```

Range band:

```swift
LivelineChart(
    range: intervals,
    style: LivelineRangeStyle(fillOpacity: 0.2, showsCenterLine: true)
)
.frame(height: 260)
```

Scatter:

```swift
LivelineChart(
    scatter: observations,
    style: LivelineScatterStyle(symbol: .diamond, connection: .curved)
)
.frame(height: 260)
```

Step and lollipop:

```swift
LivelineChart(steps: levels, style: LivelineStepStyle(position: .center))
LivelineChart(lollipops: changes, style: LivelineLollipopStyle(baseline: 0))
```

Bubble, box plot, and waterfall:

```swift
LivelineChart(bubbles: observations, style: LivelineBubbleStyle(scale: .area))
LivelineChart(boxPlots: summaries, style: LivelineBoxPlotStyle(fillOpacity: 0.2))
LivelineChart(waterfall: deltas, style: LivelineWaterfallStyle(initialValue: 100))
```

Uncertainty, comparison, and stacks:

```swift
LivelineChart(errorBars: estimates, style: LivelineErrorBarStyle(pointSymbol: .diamond))
LivelineChart(dumbbells: comparisons, style: LivelineDumbbellStyle(showsDirection: true))
LivelineChart(stackedBars: stacks, style: LivelineStackedBarStyle(mode: .normalized))
LivelineChart(stackedAreas: stacks, style: LivelineStackedAreaStyle(colors: palette))
```

Intervals and matrices:

```swift
LivelineChart(timeline: work, style: LivelineTimelineStyle(showsLabels: true))
LivelineChart(heatmap: cells, style: LivelineHeatmapStyle(rowLabels: regions))
```

Radial and categorical charts:

```swift
LivelineChart(radar: profile, style: LivelineRadarStyle(range: 0...100))
LivelineChart(donut: mix, style: LivelineDonutStyle(innerRadiusRatio: 0.65))
LivelineChart(gauge: 72, range: 0...100, style: LivelineGaugeStyle(target: 80))
LivelineChart(funnel: stages, style: LivelineFunnelStyle(showsValues: true))
```
