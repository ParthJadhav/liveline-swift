# Liveline Swift 0.9.0

Charts now follow light and dark mode on their own, and several cases where a chart drew something misleading are fixed. There are no breaking API changes.

## Automatic light and dark

Every configuration now defaults to `theme: .automatic`. If your app relied on the old fixed theme, pin it:

```swift
import SwiftUI
import Liveline

struct LatencyChart: View {
    let points: [LivelinePoint]

    var body: some View {
        LivelineChart(data: points, configuration: LivelineChartConfiguration(theme: .dark))
            .frame(height: 220)
    }
}
```

Image export still renders `.automatic` dark unless you give it a `colorScheme`.

## Charts that tell the truth

- Panning back in time no longer draws today's live price onto older data. The live dot, pulse and badge return with the live edge.
- Very small values, such as low-priced tokens, use the full height of the chart instead of a flat line.
- Grid lines and labels reach the top of tall charts and fast-climbing values.
- Histogram counts read as plain numbers, on screen and in VoiceOver, instead of taking the unit of the samples.
- Calendar heatmaps no longer lose days in time zones whose clocks change at midnight, such as Cairo, Beirut and Santiago.

## Also better

- A full-year calendar heatmap keeps readable day cells on phones.
- Set `configuration.formatting.timeAxisTimeZone = .current` to line time ticks up with the local clock.
- Small decimal grid steps are kept.
- Gauge readings ease between values like the other charts.
- Chart styles are `Sendable`, so Swift 6 apps can keep them in `static let` constants.

[Install 0.9.0](https://github.com/ParthJadhav/liveline-swift/tree/0.9.0#install-with-swift-package-manager) · [Changelog](https://github.com/ParthJadhav/liveline-swift/blob/0.9.0/CHANGELOG.md) · [API](https://github.com/ParthJadhav/liveline-swift/blob/0.9.0/Docs/API.md)
