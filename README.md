# Liveline Swift

Native SwiftUI charts for Apple platforms. Liveline includes 48 typed chart families spanning real-time series, distributions, planning, relationships, multivariate analysis, hierarchy, flow, and financial market structure.

This repository is a Swift Package. Any iOS app can add it with Swift Package Manager and import `Liveline`.

## Chart gallery

Each cell is a light-mode Dither capture from the included deterministic iOS
Storybook. Filled regions use ordered texture while defining strokes remain
solid and readable.

<table>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Line</strong><br><br><img src="Media/readme/charts/line-basic-dark.png" alt="Line chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Candlestick</strong><br><br><img src="Media/readme/charts/candle-basic.png" alt="Candlestick chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Multi-series</strong><br><br><img src="Media/readme/charts/multi-basic.png" alt="Multi-series chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Bar</strong><br><br><img src="Media/readme/charts/bar-basic.png" alt="Bar chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Range band</strong><br><br><img src="Media/readme/charts/range-basic.png" alt="Range-band chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Scatter</strong><br><br><img src="Media/readme/charts/scatter-basic.png" alt="Scatter chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Step</strong><br><br><img src="Media/readme/charts/step-basic.png" alt="Step chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Lollipop</strong><br><br><img src="Media/readme/charts/lollipop-basic.png" alt="Lollipop chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Bubble</strong><br><br><img src="Media/readme/charts/bubble-basic.png" alt="Bubble chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Box plot</strong><br><br><img src="Media/readme/charts/boxplot-basic.png" alt="Box-plot chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Waterfall</strong><br><br><img src="Media/readme/charts/waterfall-basic.png" alt="Waterfall chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Error bar</strong><br><br><img src="Media/readme/charts/errorbar-basic.png" alt="Error-bar chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Dumbbell</strong><br><br><img src="Media/readme/charts/dumbbell-basic.png" alt="Dumbbell chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Stacked bar</strong><br><br><img src="Media/readme/charts/stackedbar-basic.png" alt="Stacked-bar chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Stacked area</strong><br><br><img src="Media/readme/charts/stackedarea-basic.png" alt="Stacked-area chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Timeline</strong><br><br><img src="Media/readme/charts/timeline-basic.png" alt="Timeline chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Heatmap</strong><br><br><img src="Media/readme/charts/heatmap-basic.png" alt="Heatmap chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Radar</strong><br><br><img src="Media/readme/charts/radar-basic.png" alt="Radar chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Donut</strong><br><br><img src="Media/readme/charts/donut-basic.png" alt="Donut chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Gauge</strong><br><br><img src="Media/readme/charts/gauge-basic.png" alt="Gauge chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Funnel</strong><br><br><img src="Media/readme/charts/funnel-basic.png" alt="Funnel chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Streamgraph</strong><br><br><img src="Media/readme/charts/stacked-area-stream.png" alt="Streamgraph" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Histogram</strong><br><br><img src="Media/readme/charts/histogram-basic.png" alt="Histogram" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Bullet</strong><br><br><img src="Media/readme/charts/bullet-basic.png" alt="Bullet chart" /></td>
  </tr>
  <tr>
    <td width="33.333%" align="center" valign="top"><strong>Treemap</strong><br><br><img src="Media/readme/charts/treemap-basic.png" alt="Treemap" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Sunburst</strong><br><br><img src="Media/readme/charts/sunburst-basic.png" alt="Sunburst chart" /></td>
    <td width="33.333%" align="center" valign="top"><strong>Sankey</strong><br><br><img src="Media/readme/charts/sankey-basic.png" alt="Sankey diagram" /></td>
  </tr>
</table>

## Requirements

- iOS 15+
- Swift 5.9+
- Xcode 15+

The package also declares macOS 12, tvOS 16, watchOS 8, and visionOS 1 support. The included demo app targets iOS.

A few features need a newer OS than the package floor and are gated, so the rest of the library keeps working without them:

| Feature | Needs |
| --- | --- |
| Image export (`LivelineChartImageExporter`, `exportedImage`, `exportedPNGData`) | iOS 16, macOS 13, watchOS 9 |
| Wrapping horizontal `LivelineLegend` (falls back to a single non-wrapping row) | iOS 16, macOS 13, watchOS 9 |
| Pointer hover inspection (scrubbing is unaffected) | iOS 16, macOS 13 |
| Pinch to zoom (drag to pan is unaffected) | iOS 17, macOS 14, visionOS 1 |

tvOS stays at 16 because `onTapGesture` — how the Siri Remote enters and leaves chart inspection — is unavailable before it.

## Installation

In Xcode:

1. Open your app project.
2. Select **File > Add Package Dependencies...**
3. Add the repository URL.
4. Choose the `Liveline` product.

In `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ParthJadhav/liveline-swift.git", from: "0.7.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["Liveline"]
    )
]
```

If the repository remains private, use a GitHub account or deploy key that can read it.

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

[![Dynamically rendered Dither charts](Media/liveline-launch-poster.png)](Media/liveline-launch.mp4)

![Animated dynamically rendered Dither charts](Media/liveline-launch.gif)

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

## Features

- SwiftUI `Canvas` rendering, no WebView and no JavaScript bridge
- Smooth live value interpolation and range easing
- Monotone cubic line paths to avoid overshoot
- Time-window controls
- Drag scrubbing with tooltips, opt-in cursor hover, and focus-based tvOS inspection
- Live value badge and pulse dot
- Momentum coloring and arrows
- Optional particle burst and shake effects
- Loading/empty morph states
- Candlestick drawing with live candle glow
- Multi-series toggles
- Signed bar charts with configurable baseline, width, rounding, and colors
- Range bands with configurable fill, boundaries, and center line
- Scatter plots with circle, square, or diamond symbols and optional connections
- Step charts with leading, centered, or trailing transitions and optional fill
- Lollipop charts with configurable baselines, stems, head symbols, and signed colors
- Bubble charts with area or diameter magnitude scaling
- Time-based box plots with normalized five-number summaries
- Cumulative waterfall charts with signed colors, connectors, and configurable initial value
- Error bars with capped bounds and configurable estimate symbols
- Dumbbell comparisons with endpoint colors and optional direction chevrons
- Signed or normalized stacked bars and stacked areas with custom segment palettes
- Multi-lane timelines with interval labels and lane guides
- Time-row heatmaps with labels, intensity ranges, and optional cell values
- Radar charts with configurable domains, grid levels, labels, fill, and markers
- Donut charts with configurable ring thickness, gaps, palettes, and labels
- Radial gauges with custom sweeps, tracks, ticks, targets, and value labels
- Funnel charts with configurable widths, spacing, palettes, labels, and values
- Distribution charts: violin, ridgeline, empirical cumulative distributions (`ecdf:`), and individual samples (`stripPlot:`)
- Planning and rank charts: calendar heatmap, Gantt, bump, and horizon
- Relationship and multivariate charts: chord, parallel coordinates, hexbin, network, contour, and ternary
- Proportional charts: Marimekko, polar area, and waffle
- Financial charts: volume profile, Renko, Heikin-Ashi, market depth, synchronized OHLC with volume, and point-and-figure

On tvOS, focus a chart and press Select to enter inspection, then move left or
right through its values. Press Select, Up, Down, or Menu to leave inspection
and resume normal focus navigation.
- Reference line and orderbook stream labels
- Multiple horizontal and vertical reference lines and shaded reference bands
- Standalone `LivelineLegend` view with Dynamic Type and accessibility support
- `LivelineDataStream` bounded, time-ordered buffer for live feeds
- Still-image and PNG export through `LivelineChartImageExporter`

## Example App

The iOS demo lives in `Examples/LivelineDemo`.

```bash
scripts/install-xcodegen.sh .build/tools/xcodegen
.build/tools/xcodegen/bin/xcodegen generate --spec Examples/LivelineDemo/project.yml
open Examples/LivelineDemo/LivelineDemo.xcodeproj
```

The generated project uses the local package path (`../..`). Its Live dashboard
adapts from iPhone to a two-column iPad layout and follows the system color
scheme. Storybook includes <!-- catalog:scenarios -->94<!-- /catalog --> deterministic scenarios with search, chart-family
filters, static gallery previews, interaction guidance, and copyable SwiftUI
recipes. CI builds the demo target as an iOS simulator app.

Liveline's own chart, control, VoiceOver, and Audio Graph terminology ships in
English and Spanish. Other app-localized value and time formatters remain under
the host app's control through `formatValue` and `formatTime`.

[Watch the 0.7.0 improvement demo](Media/liveline-0-7-0-demo.mp4), or open the
reproducible Remotion source in `remotion/`.

## Documentation

- [Contributor quick start](CONTRIBUTING.md)
- [Agent task map](AGENTS.md)
- [Architecture](Docs/Architecture.md)
- [API overview](Docs/API.md)
- [Advanced chart catalog](Docs/AdvancedCharts.md)
- [Chart quality standard](Docs/ChartQuality.md)
- [Chart visual audit](Docs/ChartVisualAudit.md)
- [Animation model](Docs/Animations.md)
- [Example recipes](Docs/Examples.md)
- [Scenario matrix](Docs/ScenarioMatrix.md)
- [Development and verification](Docs/Development.md)
- [CI execution model](Docs/CI.md)
- [Performance](Docs/Performance.md)
- [Demo video provenance](remotion/README.md)
- [Visual parity status](Docs/ParityStatus.md)
- [Publishing checklist](Docs/Publishing.md)
- [Changelog](CHANGELOG.md)

## Attribution

Swift implementation by [Parth Jadhav](https://www.parthjadhav.com/).

Liveline Swift is a native Swift implementation inspired by [benjitaylor/liveline](https://github.com/benjitaylor/liveline). It does not embed the original React/canvas implementation.

The ordered-dither chart style is inspired by [Dither Kit](https://www.tripwire.sh/dither-kit) from Boring Software Inc. Liveline reimplements the effect natively in SwiftUI and does not embed Dither Kit's React/TypeScript source.
