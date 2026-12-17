# Liveline Swift 0.8.0

Liveline now has 49 chart kinds and 94 searchable iOS demo scenarios. The 23 new kinds include Gantt, network, calendar heatmap, violin, market depth and OHLC with volume. Each supports native inspection, VoiceOver and Audio Graph.

## Start with your data

```swift
import SwiftUI
import Liveline

struct Reading {
    let date: Date
    let latency: Double
}

struct LatencyChart: View {
    let readings: [Reading]

    var body: some View {
        LivelineChart(readings, date: \.date, value: \.latency)
            .frame(height: 220)
    }
}
```

Already have points? Use `LivelineChart(data: points)`. Pass an explicit `value:` when the live quote differs from the newest sample.

## Inspect the distribution

Use an ECDF to read the fraction of requests that finished within a latency budget. A strip plot shows individual observations, including ties, with deterministic jitter.

```swift
let requests = [LivelineDistributionSeries(id: "api", label: "API", values: [18, 21, 21, 34])]
LivelineChart(ecdf: requests)
LivelineChart(stripPlot: requests)
```

## Changes in behavior

- Batch updates to LivelineDataStream publish once after sorting, deduplication and trimming. Consumers observing intermediate batch states now receive the final buffer.
- An OHLC revision replaces the previous candle at that timestamp. Renko and point-and-figure charts keep exact decimal tick moves.
- Gantt marks and hit regions stay within the viewport. With progress enabled, Audio Graph expresses duration relative to the longest visible task.
- Rank inspection follows the plotted line through sparse windows. Right-to-left labels, network placement and depth hit regions follow the chart direction.
- Still exports respect the requested Dither animation time.

[Install 0.8.0](https://github.com/ParthJadhav/liveline-swift/tree/0.8.0#install-with-swift-package-manager) · [Chart guide](https://github.com/ParthJadhav/liveline-swift/blob/0.8.0/Docs/AdvancedCharts.md) · [API](https://github.com/ParthJadhav/liveline-swift/blob/0.8.0/Docs/API.md)
