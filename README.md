<img src="Media/readme/liveline.png" width="80" height="80" alt="" />

# Liveline Swift

A dependency-free SwiftUI chart library for live prices, telemetry and dashboards. Draw
<!-- catalog:families -->49<!-- /catalog --> chart kinds with native SwiftUI Canvas on iOS, macOS, watchOS, tvOS and visionOS.
Scrub a series, zoom into a time window, or explore the same data with VoiceOver and Audio Graph.

[Choose a chart](Docs/AdvancedCharts.md) · [API](Docs/API.md) · [Examples](Docs/Examples.md) · [Agent guide](llms.txt) · [What’s new](Docs/ReleaseNotes-0.9.0.md)

## Install with Swift Package Manager

In Xcode, use **File → Add Package Dependencies** with
`https://github.com/ParthJadhav/liveline-swift.git` and add the **Liveline** product.
For a package manifest, add the dependency and reference the product in your target.

```swift
.package(url: "https://github.com/ParthJadhav/liveline-swift.git", from: "0.9.0")
// In your target's dependencies
.product(name: "Liveline", package: "liveline-swift")
```

## Plot your first line

```swift
import SwiftUI
import Liveline

struct LatencyChart: View {
    let points: [LivelinePoint]

    var body: some View {
        LivelineChart(data: points, color: .blue)
            .frame(height: 220)
    }
}
```

Use Unix seconds for `LivelinePoint.time`. The newest valid sample sets the current
value. For records with a `Date` and a `Double`, use
`LivelineChart(readings, date: \.date, value: \.latency)`.
[Connect a stream](Docs/Examples.md#streaming-feed) or [customize the chart](Docs/ChartModes.md).

## Choose by question

| What do you want to show? | Start with |
| --- | --- |
| How did the price change? | [Candlesticks](Docs/Examples.md#candlestick-with-built-in-mode-toggle), [OHLC with volume or Renko](Docs/AdvancedCharts.md) |
| What fraction of requests finished under 200 ms? | [ECDF](Docs/AdvancedCharts.md#empirical-distributions-and-samples) |
| Are the outliers clustered in one group? | [Strip plot, violin or ridgeline](Docs/AdvancedCharts.md) |
| Which tasks overlap? | [Gantt](Docs/AdvancedCharts.md) or [timeline](Docs/Examples.md#timeline-and-heatmap) |
| Where does traffic flow? | [Sankey](Docs/API.md) or [chord and network diagrams](Docs/AdvancedCharts.md) |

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

[See the advanced chart gallery](Docs/AdvancedCharts.md) · [Watch Dither in motion](Media/liveline-launch.mp4)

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
To align ticks with a local clock, set `configuration.formatting.timeAxisTimeZone = .current`
and use a matching time formatter. Leave the time zone unset to keep UTC boundaries.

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
