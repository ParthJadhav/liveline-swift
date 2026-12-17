# ``Liveline``

Animated real-time SwiftUI charts for Apple apps.

## Overview

Liveline draws interactive time series, financial charts, distributions, schedules and networks with SwiftUI `Canvas`.
It is designed for live data streams such as prices, telemetry, scores, or metrics.

Use ``LivelineChart`` as the main view:

```swift
LivelineChart(data: points)
    .frame(height: 280)
```

For records with a date and a numeric measurement, pass their key paths to
`LivelineChart(readings, date: \.date, value: \.latency)`. Use ``LivelineDataStream``
to bound memory as live samples arrive.

Use `LivelineChart(ecdf:)` for exact cumulative sample fractions and
`LivelineChart(stripPlot:)` for individual observations grouped by category.
ECDF preserves tied jumps; strip plots use deterministic perpendicular jitter.
Both use numeric values rather than timestamps.

## Topics

### Chart View

- ``LivelineChart``
- ``SwiftUICore/View/livelineChartStyle(_:)``

### Data

- ``LivelinePoint``
- ``LivelineRangePoint``
- ``LivelineBubblePoint``
- ``LivelineBoxPlotPoint``
- ``LivelineErrorBarPoint``
- ``LivelineDumbbellPoint``
- ``LivelineStackedPoint``
- ``LivelineTimelineItem``
- ``LivelineHeatmapCell``
- ``LivelineRadarPoint``
- ``LivelineCategoryValue``
- ``LivelineCandle``
- ``LivelineSeries``
- ``LivelineHistogramBin``
- ``LivelineBulletRange``
- ``LivelineTreemapNode``
- ``LivelineSunburstNode``
- ``LivelineSankeyLink``

### Empirical Distributions

- ``LivelineDistributionSeries``
- ``LivelineECDFStyle``
- ``LivelineStripPlotStyle``

### Distributions and schedules

- ``LivelineViolinStyle``
- ``LivelineRidgelineStyle``
- ``LivelineCalendarValue``
- ``LivelineCalendarHeatmapStyle``
- ``LivelineGanttTask``
- ``LivelineGanttStyle``
- ``LivelineRankPoint``
- ``LivelineRankSeries``
- ``LivelineBumpStyle``
- ``LivelineHorizonStyle``

### Relationships and composition

- ``LivelineChordLink``
- ``LivelineChordStyle``
- ``LivelineParallelRecord``
- ``LivelineParallelCoordinatesStyle``
- ``LivelineXYPoint``
- ``LivelineHexbinStyle``
- ``LivelineMarimekkoColumn``
- ``LivelineMarimekkoStyle``
- ``LivelinePolarAreaStyle``
- ``LivelineNetworkNode``
- ``LivelineNetworkEdge``
- ``LivelineNetworkLayout``
- ``LivelineNetworkStyle``
- ``LivelineContourSample``
- ``LivelineContourStyle``
- ``LivelineTernaryPoint``
- ``LivelineTernaryStyle``
- ``LivelineWaffleStyle``

### Market data

- ``LivelinePriceVolume``
- ``LivelineVolumeProfileStyle``
- ``LivelineRenkoStyle``
- ``LivelineHeikinAshiStyle``
- ``LivelineOrderBookLevel``
- ``LivelineMarketDepthStyle``
- ``LivelineCandleVolume``
- ``LivelineOHLCVolumeStyle``
- ``LivelinePointAndFigureStyle``

### Configuration

- ``LivelineChartConfiguration``
- ``LivelineChartStyle``
- ``LivelineDitherStyle``
- ``LivelineDitherVariant``
- ``LivelineDitherBloom``
- ``LivelineWindowOption``
- ``LivelineReferenceLine``
- ``LivelineReferenceBand``
- ``LivelineAnnotationAxis``
- ``LivelineAnnotationDash``
- ``LivelineOrderbookData``
- ``LivelineDegenOptions``
- ``LivelineBarStyle``
- ``LivelineRangeStyle``
- ``LivelineScatterStyle``
- ``LivelineStepStyle``
- ``LivelineLollipopStyle``
- ``LivelineBubbleStyle``
- ``LivelineBoxPlotStyle``
- ``LivelineWaterfallStyle``
- ``LivelineErrorBarStyle``
- ``LivelineDumbbellStyle``
- ``LivelineStackedBarStyle``
- ``LivelineStackedAreaStyle``
- ``LivelineTimelineStyle``
- ``LivelineHeatmapStyle``
- ``LivelineRadarStyle``
- ``LivelineDonutStyle``
- ``LivelineGaugeStyle``
- ``LivelineFunnelStyle``
- ``LivelineHistogramBinning``
- ``LivelineHistogramStyle``
- ``LivelineBulletStyle``
- ``LivelineTreemapStyle``
- ``LivelineSunburstStyle``
- ``LivelineSankeyStyle``

### Legends

- ``LivelineLegend``
- ``LivelineLegendItem``
- ``LivelineLegendAxis``
- ``LivelineLegendSwatch``

### Streaming

- ``LivelineDataStream``

### Image Export

- ``LivelineChartImageExporter``
- ``LivelineImage``
