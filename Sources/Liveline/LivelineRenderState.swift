import CoreGraphics
import Foundation
import SwiftUI

final class LivelineRenderState: ObservableObject {
    var lastTimestamp: TimeInterval?
    var animationElapsed: TimeInterval = 0
    var pausedPresentationTimestamp: TimeInterval?
    var chartIdentity: LivelineChartIdentity?
    var smoothValue: Double?
    var displayMin: Double?
    var displayMax: Double?
    var displayWindow: TimeInterval?
    var chartReveal: Double = 0
    var isPaused = false
    /// Animation seconds since a frame last had a reason to differ from the
    /// one before it. New input resets it, and so does every frame that eases,
    /// follows the clock or draws a repeating effect; see ``keepMoving()``.
    private(set) var stillTime: TimeInterval = 0
    /// Set by the view once it stops asking for frames.
    private(set) var isResting = false
    private var wakeCount = 0
    private var timelineInput: Int?
    private var timelineSize: CGSize = .zero
    private(set) var pendingWake: Int?
    private var wokeAt: TimeInterval?
    var previousMomentum: LivelineMomentum = .flat
    var arrowUp: Double = 0
    var arrowDown: Double = 0
    var shakeAmplitude: CGFloat = 0
    var particles: [Particle] = []
    var orderbookSummary: LivelineOrderbookSummary?
    var orderbookLabels: [OrderbookLabel] = []
    var orderbookSpawnTimer: TimeInterval = 0
    var orderbookSpeed: CGFloat = 60
    var randomSeed: UInt32?
    var randomState: UInt32?
    var snapshotStartTimestamp: TimeInterval?
    var snapshotElapsedCursor: TimeInterval = 0
    var previousBidTotal: Double = 0
    var previousAskTotal: Double = 0
    var churnRate: Double = 0
    var gridInterval: Double = 0
    var gridLabelAlphas: [Double: Double] = [:]
    var timeAxisLabels: [TimeInterval: TimeAxisLabelState] = [:]
    var seriesAlpha: [String: Double] = [:]
    var interactionSnapshot: LivelineInteractionSnapshot?
    /// Where the right edge would sit if the chart were following live, recorded
    /// on every frame whether or not a viewport has frozen it.
    ///
    /// Zoom and pan are resolved against this rather than against the newest
    /// sample time, so freezing the viewport does not shift the plot by the
    /// live-edge buffer, and a frozen viewport can still tell how far behind it
    /// has fallen.
    var liveRightEdge: TimeInterval?
    /// The right edge actually drawn last frame, eased toward the viewport's
    /// target so returning to live glides instead of cutting.
    var displayRightEdge: TimeInterval?
    /// Whether the last frame's value range included the live value. Lines read
    /// it to mark the live price, and a hover between frames reuses that
    /// frame's prepared chart.
    var includesLiveValue = true
    /// Set by a pan or a return to live until the drawn value range fits the
    /// samples it brought into view.
    var refitsValueRange = false
    /// A paused chart cuts to the window it is panned to and never eases, so
    /// the scale and its grid cut along with it.
    var cutsValueRange: Bool { isPaused && refitsValueRange }
    var candleDisplayLive: LivelineCandle?
    var candleLiveBirthAlpha: Double = 1
    var candleLiveBullBlend: Double = 0.5
    var candleCloseLineSmooth: Double?
    var candleLineSmoothClose: Double?
    var candleLineTickSmooth: Double?
    var candleLineModeProgress: Double = 0
    var candleLineModeTransition: TimedTransition?
    var candleLineDensityProgress: Double = 0
    var candleLineDensityTransition: TimedTransition?
    var settlesTransitionsImmediately = false
    var ditherGeometryCache: LivelineDitherGeometry?
    var ditherGeometryBuildCount = 0
    var paletteBuildCount = 0
    var legendGutterMeasureCount = 0
    var accessibilityModelBuildCount = 0
    var contourGeometryBuildCount = 0
    var ganttIndexBuildCount = 0
    var distributionProfileBuildCount = 0
    var calendarPlanBuildCount = 0
    /// Every cached text measurement was taken at this scale; a Dynamic Type
    /// change invalidates them all.
    private(set) var textScale: LivelineTextScale = .standard
    private var preparedChartKey: LivelinePreparedChartKey?
    private var preparedChartCache: LivelinePreparedChart?
    private var lineDecimation: (limit: Int, points: [LivelinePoint])?
    /// Retaining the source keeps its array buffers shared while the pointer-
    /// based key is live. A caller's next mutation must then use Swift copy-on-
    /// write and receive a new storage identity instead of silently reusing a
    /// stale prepared chart after an in-place interior edit.
    private var preparedChartSource: LivelineChartContent?
    private var lastLineFallback: ClosedRange<TimeInterval>?
    private var replacedBucketTimes: ClosedRange<TimeInterval>?
    private var waterfallKey: LivelineWaterfallKey?
    private var waterfallCache: [LivelineWaterfallSegment] = []
    private var waterfallSource: [LivelinePoint]?
    private var heatmapRows: (cells: [LivelineHeatmapCell], count: Int)?
    private var histogramKey: LivelineHistogramKey?
    private var histogramCache: [LivelineHistogramBin] = []
    private var histogramSource: [Double]?
    private var treemapKey: LivelineTreemapKey?
    private var treemapCache: LivelineTreemapLayout = .empty
    private var treemapSource: [LivelineTreemapNode]?
    private var sankeyKey: LivelineSankeyKey?
    private var sankeyCache: LivelineSankeyGraph?
    private var sankeySource: [LivelineSankeyLink]?
    private var ganttIndex: (tasks: [LivelineGanttTask], indices: [String: Int])?
    private var rankSource: [LivelineRankSeries]?
    private var rankDomain: ClosedRange<Double>?
    private var contourKey: LivelineContourKey?
    private var contourCache: LivelineContourGeometry?
    private var ecdfSource: [LivelineDistributionSeries]?
    private var ecdfCache: [LivelineECDFSeries] = []
    private var distributionProfileKey: LivelineDistributionProfileKey?
    private var distributionProfileCache: [LivelineDistributionProfile] = []
    private var calendarPlanKey: LivelineCalendarPlanKey?
    private var calendarPlanCache: LivelineCalendarPlan?
    private var paletteCache: [LivelinePaletteKey: LivelinePalette] = [:]
    private var legendGutterCache: [LivelineLegendGutterKey: CGFloat] = [:]
    private var badgeTemplateSizeCache: [String: CGSize] = [:]
    private var accessibilityModelKey: LivelineAccessibilityModelKey?
    private var accessibilityModelCache: LivelineChartAccessibilityModel?
    private var accessibilityModelSource: LivelineChartContent?
    private var semanticsCache: (source: LivelineAdvancedChartContent, result: LivelineChartSemantics)?

    /// Resolving a palette bridges the accent through `UIColor`/`NSColor` and
    /// rebuilds every derived shade. That happens for the chart and for each
    /// series on every frame, so memoize on the inputs `resolve` reads.
    func palette(accent: Color, mode: LivelineThemeMode, lineWidth: CGFloat) -> LivelinePalette {
        let key = LivelinePaletteKey(accent: accent, mode: mode, lineWidth: lineWidth)
        if let cached = paletteCache[key] { return cached }
        // A chart draws a handful of accents at most; a theme or accent flip
        // should not let the table grow without bound.
        if paletteCache.count >= 32 { paletteCache.removeAll(keepingCapacity: true) }
        let palette = LivelinePalette.resolve(accent: accent, mode: mode, lineWidth: lineWidth)
        paletteBuildCount += 1
        paletteCache[key] = palette
        return palette
    }

    /// Text measured at one Dynamic Type size says nothing about its width at
    /// another, so a scale change drops every measurement the caches hold.
    func adoptTextScale(_ scale: LivelineTextScale) {
        guard scale != textScale else { return }
        textScale = scale
        legendGutterCache.removeAll(keepingCapacity: true)
        badgeTemplateSizeCache.removeAll(keepingCapacity: true)
        for key in timeAxisLabels.keys {
            timeAxisLabels[key]?.measuredWidth = nil
        }
    }

    /// The badge measures a digit-stable template through the graphics
    /// context — Core Text layout — which is invariant until the template or
    /// the type scale changes, so it must not be repeated per frame.
    func badgeTemplateSize(_ template: String, measure: () -> CGSize) -> CGSize {
        if let cached = badgeTemplateSizeCache[template] { return cached }
        if badgeTemplateSizeCache.count >= 8 {
            badgeTemplateSizeCache.removeAll(keepingCapacity: true)
        }
        let size = measure()
        badgeTemplateSizeCache[template] = size
        return size
    }

    /// Legend labels are measured through the graphics context, which is far
    /// too expensive to repeat per frame for a gutter that only changes when
    /// the label set does.
    func legendGutterWidth(
        labels: [String],
        side: LivelineLegendSide,
        measure: () -> CGFloat
    ) -> CGFloat {
        let key = LivelineLegendGutterKey(labels: labels, side: side)
        if let cached = legendGutterCache[key] { return cached }
        if legendGutterCache.count >= 8 { legendGutterCache.removeAll(keepingCapacity: true) }
        let width = measure()
        legendGutterMeasureCount += 1
        legendGutterCache[key] = width
        return width
    }

    /// Hover state lives in `@State`, so every pointer move re-evaluates the
    /// body: without this the selected entry would be formatted again, and some
    /// families would derive their shapes again, on each move.
    func accessibilityModel(
        for key: LivelineAccessibilityModelKey,
        retaining source: LivelineChartContent,
        formatting: LivelineChartFormatting,
        make: () -> LivelineChartAccessibilityModel
    ) -> LivelineChartAccessibilityModel {
        if key == accessibilityModelKey, var cached = accessibilityModelCache {
            if !cached.entries.isEmpty { cached.entries.formatting = formatting }
            return cached
        }
        let model = make()
        accessibilityModelBuildCount += 1
        accessibilityModelKey = key
        // Cache only the data and text. A replacement formatter can have the
        // same probe results as the old one and capture a different owner.
        accessibilityModelCache = model
        accessibilityModelCache?.entries.formatting = LivelineChartFormatting()
        accessibilityModelSource = source
        return model
    }

    /// Hover re-evaluates the body. These families sort all samples or collect
    /// distinct timestamps, independent of style, hidden series and window.
    func semantics(for content: LivelineAdvancedChartContent) -> LivelineChartSemantics {
        switch content {
        case .stripPlot, .violin, .ridgeline, .bump:
            if let cached = cachedSemantics(for: content) { return cached }
            let result = content.semantics()
            semanticsCache = (content, result)
            return result
        default:
            return content.semantics()
        }
    }

    /// Retaining the outer series array forces copy-on-write for nested edits
    /// and ID changes alike. A newly normalized array is a conservative miss.
    func cachedSemantics(for content: LivelineAdvancedChartContent) -> LivelineChartSemantics? {
        guard let cache = semanticsCache else { return nil }
        switch (content, cache.source) {
        case let (.stripPlot(series, _), .stripPlot(source, _)),
             let (.violin(series, _), .violin(source, _)),
             let (.ridgeline(series, _), .ridgeline(source, _)):
            return series.livelineSharesStorage(with: source) ? cache.result : nil
        case let (.bump(series, _), .bump(source, _)):
            return series.livelineSharesStorage(with: source) ? cache.result : nil
        default: return nil
        }
    }

    /// Frames repeat far more often than data changes. Reuse the derived
    /// arrays whenever the identity behind them is untouched.
    func preparedChart(for key: LivelinePreparedChartKey) -> LivelinePreparedChart? {
        replacedBucketTimes == nil && preparedChartKey == key ? preparedChartCache : nil
    }

    /// A bucket that spills past both edges cannot serve another window
    /// of the same width. Its sample times suffice to reject it on a pan.
    func replacedLineBucket(for key: LivelinePreparedChartKey) -> ClosedRange<TimeInterval>? {
        guard let replacedBucketTimes, preparedChartKey == key else { return nil }
        return replacedBucketTimes
    }

    func exactLine(
        in window: ClosedRange<TimeInterval>,
        replacing bucketTimes: ClosedRange<TimeInterval>,
        for key: LivelinePreparedChartKey,
        retaining source: LivelineChartContent,
        build: () -> LivelinePreparedChart
    ) -> LivelinePreparedChart {
        guard lastLineFallback == window else {
            // Drop the unusable bucket or previous exact line. Remember only
            // the time bounds until the same exact window repeats.
            preparedChartCache = nil
            replacedBucketTimes = bucketTimes
            lastLineFallback = window
            return build()
        }
        if let preparedChartCache { return preparedChartCache }
        let chart = build()
        storePreparedChart(chart, for: key, retaining: source)
        replacedBucketTimes = bucketTimes
        lastLineFallback = window
        return chart
    }

    func storePreparedChart(
        _ chart: LivelinePreparedChart,
        for key: LivelinePreparedChartKey,
        retaining source: LivelineChartContent
    ) {
        // A new time bucket can still contain the very same visible buffer.
        if lineDecimation != nil,
           preparedChartCache?.primaryVisible.livelineSharesStorage(with: chart.primaryVisible) != true {
            lineDecimation = nil
        }
        preparedChartKey = key
        preparedChartCache = chart
        preparedChartSource = source
        lastLineFallback = nil
        replacedBucketTimes = nil
    }

    /// Keep one stroke sample set. The prepared chart already retains its
    /// source, so edits copy on write. An exact-window fallback can differ
    /// from the retained bucket and must not read or replace its samples.
    func decimatedLinePoints(_ points: [LivelinePoint], plotWidth: CGFloat) -> [LivelinePoint] {
        let limit = LivelineDecimator.sampleLimit(plotWidth: plotWidth)
        guard points.count > limit else { return points }
        guard let preparedChartCache, preparedChartCache.primaryVisible.livelineSharesStorage(with: points) else {
            return LivelineDecimator.decimated(points: points, plotWidth: plotWidth)
        }
        if let lineDecimation, lineDecimation.limit == limit { return lineDecimation.points }
        let result = LivelineDecimator.decimated(points: points, plotWidth: plotWidth)
        lineDecimation = (limit, result)
        return result
    }

    /// Waterfall segments are a running total over the *entire* dataset, so
    /// recomputing them per frame dominates the chart. Memoize on data identity.
    func waterfallSegments(points: [LivelinePoint], initialValue: Double) -> [LivelineWaterfallSegment] {
        let key = LivelineWaterfallKey(shape: points.livelineShape(lastValue: points.last?.value ?? 0), initialValue: initialValue)
        if waterfallKey == key { return waterfallCache }
        let segments = LivelineMath.waterfallSegments(points: points, initialValue: initialValue)
        waterfallKey = key
        waterfallCache = segments
        waterfallSource = points
        return segments
    }

    /// Rows span the full history even when only a few cells are visible.
    /// Retain the buffer so edits force copy-on-write. Labels apply separately.
    func heatmapCellRowCount(_ cells: [LivelineHeatmapCell]) -> Int {
        if let heatmapRows, heatmapRows.cells.livelineSharesStorage(with: cells) {
            return heatmapRows.count
        }
        let count = cells.livelineCellRowCount
        heatmapRows = (cells, count)
        return count
    }

    /// Binning sorts and walks the whole sample set, which is far too much to
    /// repeat per frame for an input that only changes when the caller's data
    /// does. Memoize on the samples' identity and the rule applied to them.
    func histogramBins(
        values: [Double],
        binning: LivelineHistogramBinning
    ) -> [LivelineHistogramBin] {
        let key = LivelineHistogramKey(
            storage: values.livelineStorageIdentity,
            count: values.count,
            first: values.first ?? 0,
            last: values.last ?? 0,
            binning: binning
        )
        if histogramKey == key { return histogramCache }
        let bins = LivelineMath.histogramBins(values: values, binning: binning)
        histogramKey = key
        histogramCache = bins
        histogramSource = values
        return bins
    }

    /// Squarifying walks and sorts the whole node set, so it is memoized on the
    /// nodes' identity *and* the rectangle they are packed into: unlike the
    /// radial kinds, a treemap's layout changes with the plot size, and that is
    /// exactly what makes it worth caching rather than recomputing per frame.
    func treemapLayout(
        nodes: [LivelineTreemapNode],
        style: LivelineTreemapStyle,
        in rect: CGRect
    ) -> LivelineTreemapLayout {
        let key = LivelineTreemapKey(
            storage: nodes.livelineStorageIdentity,
            count: nodes.count,
            firstValue: nodes.first?.resolvedValue ?? 0,
            lastValue: nodes.last?.resolvedValue ?? 0,
            rect: rect,
            padding: style.resolvedPadding,
            groupPadding: style.resolvedGroupPadding,
            groupHeaderHeight: style.resolvedGroupHeaderHeight
        )
        if treemapKey == key { return treemapCache }
        let tiling = LivelineMath.treemapLayout(
            nodes: nodes,
            in: rect,
            padding: style.resolvedPadding,
            groupPadding: style.resolvedGroupPadding,
            groupHeaderHeight: style.resolvedGroupHeaderHeight
        )
        treemapKey = key
        treemapCache = tiling
        treemapSource = nodes
        return tiling
    }

    /// Cycle breaking and layering walk every edge; the result depends only on
    /// the links, never on the plot size, so it survives a resize.
    func sankeyGraph(links: [LivelineSankeyLink]) -> LivelineSankeyGraph {
        let key = LivelineSankeyKey(
            storage: links.livelineStorageIdentity,
            count: links.count,
            firstValue: links.first?.value ?? 0,
            lastValue: links.last?.value ?? 0
        )
        if sankeyKey == key, let cached = sankeyCache { return cached }
        let graph = LivelineMath.sankeyGraph(links: links)
        sankeyKey = key
        sankeyCache = graph
        sankeySource = links
        return graph
    }

    /// A visible task can depend on an offscreen task. Index the whole buffer
    /// once, retaining it so even an interior edit triggers copy-on-write.
    func ganttTaskIndicesByID(_ tasks: [LivelineGanttTask]) -> [String: Int] {
        if let ganttIndex, ganttIndex.tasks.livelineSharesStorage(with: tasks) {
            return ganttIndex.indices
        }
        let indices = Dictionary(
            tasks.indices.lazy.map { (tasks[$0].id, $0) },
            uniquingKeysWith: { first, _ in first })
        ganttIndex = (tasks, indices)
        ganttIndexBuildCount += 1
        return indices
    }

    func bumpDomain(_ series: [LivelineRankSeries]) -> ClosedRange<Double>? {
        if let rankSource, rankSource.count == series.count,
           zip(rankSource, series).allSatisfy({ $0.points.livelineSharesStorage(with: $1.points) }) {
            return rankDomain
        }
        rankSource = series
        rankDomain = LivelineAdvancedLayout.bumpDomain(series)
        return rankDomain
    }

    /// Bicubic sampling and isoline stitching are substantially more expensive
    /// than painting the resulting paths. Cache the settled geometry across
    /// reveal frames and Dither's separate mark/text passes.
    func contourGeometry(
        samples: [LivelineContourSample],
        levelCount: Int,
        plot: CGRect,
        subdivisions: Int,
        isRTL: Bool = false
    ) -> LivelineContourGeometry {
        var fingerprint: UInt64 = 0xcbf2_9ce4_8422_2325
        for sample in samples {
            fingerprint ^= sample.x.bitPattern
            fingerprint &*= 0x0000_0100_0000_01b3
            fingerprint ^= sample.y.bitPattern
            fingerprint &*= 0x0000_0100_0000_01b3
            fingerprint ^= sample.value.bitPattern
            fingerprint &*= 0x0000_0100_0000_01b3
        }
        let key = LivelineContourKey(
            fingerprint: fingerprint,
            count: samples.count,
            levelCount: levelCount,
            plot: plot,
            subdivisions: subdivisions,
            isRTL: isRTL
        )
        if contourKey == key, let cached = contourCache { return cached }
        let geometry = LivelineVisualGeometry.contour(
            samples: samples,
            levelCount: levelCount,
            plot: plot,
            subdivisions: subdivisions,
            isRTL: isRTL
        )
        contourGeometryBuildCount += 1
        contourKey = key
        contourCache = geometry
        return geometry
    }

    func ecdfSeries(_ series: [LivelineDistributionSeries]) -> [LivelineECDFSeries] {
        if ecdfSource == series { return ecdfCache }
        ecdfSource = series
        ecdfCache = series.filter { !$0.values.isEmpty }.map {
            LivelineECDFSeries(series: $0, steps: LivelineSampleChartGeometry.cumulative($0.values))
        }
        return ecdfCache
    }

    /// KDE sorts observations and scans them for every sample in the profile.
    /// The mark, text, and active-interaction passes all read the same result,
    /// so retain it until either the observations or bandwidth changes.
    func distributionProfiles(
        series: [LivelineDistributionSeries],
        bandwidth: Double?
    ) -> [LivelineDistributionProfile] {
        let cacheBandwidth = bandwidth.flatMap { value in
            value.isFinite && value > 0 ? value : nil
        }
        let key = LivelineDistributionProfileKey(series: series, bandwidth: cacheBandwidth)
        if key == distributionProfileKey { return distributionProfileCache }
        let profiles = LivelineAdvancedLayout.distributionProfiles(series, bandwidth: cacheBandwidth)
        distributionProfileBuildCount += 1
        distributionProfileKey = key
        distributionProfileCache = profiles
        return profiles
    }

    /// Placing a year of values on civil days takes thousands of calendar
    /// operations. Drawing, Dither's separate passes and hover all read the same
    /// plan, so retain it until the values or the calendar change.
    func calendarPlan(
        values: [LivelineCalendarValue],
        style: LivelineCalendarHeatmapStyle
    ) -> LivelineCalendarPlan? {
        let key = LivelineCalendarPlanKey(values: values, style: style)
        if key == calendarPlanKey { return calendarPlanCache }
        let plan = LivelineAdvancedLayout.calendarPlan(
            values: values, calendar: style.calendar, showsMonthLabels: style.showsMonthLabels)
        calendarPlanBuildCount += 1
        calendarPlanKey = key
        calendarPlanCache = plan
        return plan
    }

    func frame(for timestamp: TimeInterval, isPaused: Bool) -> LivelineAnimationFrame {
        defer { lastTimestamp = timestamp }
        let deltaMilliseconds: TimeInterval
        if let lastTimestamp {
            deltaMilliseconds = min(max((timestamp - lastTimestamp) * 1000, 0), 50)
        } else {
            deltaMilliseconds = 16.667
        }
        let effectiveDelta = isPaused ? 0 : deltaMilliseconds
        animationElapsed += effectiveDelta / 1000
        if pendingWake != nil { stillTime += effectiveDelta / 1000 }
        return LivelineAnimationFrame(deltaMilliseconds: effectiveDelta, elapsed: animationElapsed)
    }

    /// Reports that the next frame can differ from this one with no new input.
    /// Anything that draws from the animation clock must call this on every
    /// frame it is visible, or the chart comes to rest in the middle of it.
    func keepMoving() {
        if stillTime != 0 { stillTime = 0 }
    }

    /// How long until the chart may rest, or 0 once it can.
    var restDelay: TimeInterval {
        max(LivelineMotionPolicy.settleTime - stillTime, 0)
    }

    /// Capture a fresh value in the geometry closure, even when an input
    /// such as the frozen end time is otherwise read only inside Canvas.
    func nextTimelineInput() -> Int {
        wakeCount &+= 1
        return wakeCount
    }

    /// Invalidate the previous deadline even when switching to a static canvas
    /// or a continuously animating chart. Both must leave the resting state.
    func updateTimeline(
        input: Int?,
        size: CGSize,
        at now: @autoclosure () -> TimeInterval
    ) -> Int? {
        guard timelineInput != input || (input != nil && timelineSize != size) else { return pendingWake }
        timelineInput = input
        timelineSize = size
        // A resize back to an earlier size must not reuse its paused token.
        pendingWake = input == nil ? nil : nextTimelineInput()
        resetRest(at: now())
        return pendingWake
    }

    /// SwiftUI can start the task again with the same token when a retained
    /// view reappears. Never reuse the pause or deadline from its last visit.
    func beginTimeline(ifCurrent wake: Int, at now: @autoclosure () -> TimeInterval) -> Bool {
        guard pendingWake == wake else { return false }
        resetRest(at: now())
        return true
    }

    private func resetRest(at now: @autoclosure () -> TimeInterval) {
        keepMoving()
        if isResting {
            isResting = false
            // The time spent resting is not animation time. Without this the
            // first eased step would be as long as a dropped frame's.
            lastTimestamp = nil
            wokeAt = now()
        }
    }

    /// Sleep only estimates when to check again. Only rendered frames count
    /// toward the deadline, and a new input invalidates a suspended check.
    @MainActor
    func waitForRest(
        ifCurrent wake: Int,
        sleep: @MainActor (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    ) async -> Bool {
        while !Task.isCancelled, pendingWake == wake {
            if rest(ifCurrent: wake) { return true }
            let delay = max(restDelay, 0.5)
            do {
                try await sleep(UInt64(delay * 1_000_000_000))
            } catch {
                return false
            }
        }
        return false
    }

    func rest(ifCurrent wake: Int) -> Bool {
        guard pendingWake == wake, restDelay == 0 else { return false }
        isResting = true
        return true
    }

    /// SwiftUI can reuse the paused date for several draws before the first
    /// fresh tick. A wall clock correction can also put that date in the future.
    func frameTimestamp(_ timestamp: TimeInterval, now: @autoclosure () -> TimeInterval) -> TimeInterval {
        guard let wokeAt else { return timestamp }
        let current = now()
        guard timestamp >= wokeAt, timestamp <= current else {
            self.wokeAt = current
            return current
        }
        self.wokeAt = nil
        return timestamp
    }

    /// A pan can start long after the last frame. Keep the drawn buffer but
    /// advance its anchor just as the renderer would, even across a feed stall.
    func gestureLiveEdge(
        latest: TimeInterval?, window: TimeInterval, now: @autoclosure () -> TimeInterval
    ) -> TimeInterval? {
        guard isResting, let liveRightEdge, let lastTimestamp else { return liveRightEdge ?? latest }
        let previous = LivelineRenderer.anchorTime(latestTime: latest, timelineTimestamp: lastTimestamp, window: window)
        let current = LivelineRenderer.anchorTime(latestTime: latest, timelineTimestamp: now(), window: window)
        return liveRightEdge + (current - previous)
    }

    /// The delta ``frame(for:isPaused:)`` will report for this timestamp, read
    /// without consuming it.
    ///
    /// `frame(for:isPaused:)` advances `lastTimestamp` and `animationElapsed`,
    /// so it must be called exactly once per draw — and it is called after the
    /// identity reconcile, which may reset both. Smoothing that has to run
    /// *before* the geometry is laid out peeks at the delta through here
    /// instead of taking a second frame.
    func peekDeltaMilliseconds(for timestamp: TimeInterval, isPaused: Bool) -> TimeInterval {
        guard !isPaused else { return 0 }
        guard let lastTimestamp else { return 16.667 }
        return min(max((timestamp - lastTimestamp) * 1000, 0), 50)
    }

    func presentationTimestamp(for timestamp: TimeInterval, isPaused: Bool) -> TimeInterval {
        if isPaused {
            if pausedPresentationTimestamp == nil {
                pausedPresentationTimestamp = timestamp
            }
            return pausedPresentationTimestamp ?? timestamp
        }
        pausedPresentationTimestamp = nil
        return timestamp
    }

    func timestamp(for timestamp: TimeInterval, snapshotElapsedTime: TimeInterval?) -> TimeInterval {
        guard let snapshotElapsedTime else {
            snapshotStartTimestamp = nil
            snapshotElapsedCursor = 0
            return timestamp
        }

        if snapshotStartTimestamp == nil {
            snapshotStartTimestamp = timestamp
            snapshotElapsedCursor = 0
            return 0
        }

        let frameRate = 60.0
        let elapsed = max(timestamp - (snapshotStartTimestamp ?? timestamp), 0)
        let quantizedFrames = (elapsed * frameRate).rounded()
        let targetCursor = min(snapshotElapsedTime, quantizedFrames / frameRate)
        snapshotElapsedCursor = max(snapshotElapsedCursor, targetCursor)
        // Snapshot animation time must not inherit the run's wall-clock phase:
        // effects based on a modulo or sine would otherwise differ between two
        // captures at the same requested elapsed time. Quantizing elapsed time
        // to a 60 Hz testing timeline also lets rate-limited or dropped render
        // calls catch up instead of making a 30 FPS Dither capture run at half
        // speed.
        return snapshotElapsedCursor
    }

    func resetIfNeeded(anchorValue: Double, window: TimeInterval) {
        if smoothValue == nil { smoothValue = anchorValue }
        if displayWindow == nil { displayWindow = window }
    }

    func reconcile(identity: LivelineChartIdentity, anchorValue: Double, window: TimeInterval) {
        guard chartIdentity != identity else {
            resetIfNeeded(anchorValue: anchorValue, window: window)
            return
        }

        chartIdentity = identity
        lastTimestamp = nil
        animationElapsed = 0
        pausedPresentationTimestamp = nil
        smoothValue = anchorValue
        displayMin = nil
        displayMax = nil
        displayWindow = window
        liveRightEdge = nil
        displayRightEdge = nil
        chartReveal = 0
        isPaused = false
        previousMomentum = .flat
        arrowUp = 0
        arrowDown = 0
        shakeAmplitude = 0
        particles.removeAll(keepingCapacity: true)
        orderbookSummary = nil
        orderbookLabels.removeAll(keepingCapacity: true)
        orderbookSpawnTimer = 0
        orderbookSpeed = 60
        randomSeed = nil
        randomState = nil
        snapshotStartTimestamp = nil
        snapshotElapsedCursor = 0
        previousBidTotal = 0
        previousAskTotal = 0
        churnRate = 0
        gridInterval = 0
        gridLabelAlphas.removeAll(keepingCapacity: true)
        timeAxisLabels.removeAll(keepingCapacity: true)
        seriesAlpha.removeAll(keepingCapacity: true)
        interactionSnapshot = nil
        candleDisplayLive = nil
        candleLiveBirthAlpha = 1
        candleLiveBullBlend = 0.5
        candleCloseLineSmooth = nil
        candleLineSmoothClose = nil
        candleLineTickSmooth = nil
        candleLineModeProgress = 0
        candleLineModeTransition = nil
        candleLineDensityProgress = 0
        candleLineDensityTransition = nil
        ditherGeometryCache = nil
        lineDecimation = nil
        preparedChartKey = nil
        preparedChartCache = nil
        lastLineFallback = nil
        replacedBucketTimes = nil
        preparedChartSource = nil
        // The body may already have computed the incoming chart's semantics.
        if semanticsCache?.result.identity != identity { semanticsCache = nil }
        waterfallKey = nil
        waterfallCache.removeAll(keepingCapacity: true)
        waterfallSource = nil
        // Preparation already populated this on the first heatmap frame.
        if identity.kind != .heatmap { heatmapRows = nil }
        histogramKey = nil
        histogramCache.removeAll(keepingCapacity: true)
        histogramSource = nil
        treemapKey = nil
        treemapCache = .empty
        treemapSource = nil
        sankeyKey = nil
        sankeyCache = nil
        sankeySource = nil
        ganttIndex = nil
        rankSource = nil
        rankDomain = nil
        contourKey = nil
        contourCache = nil
        calendarPlanKey = nil
        calendarPlanCache = nil
        paletteCache.removeAll(keepingCapacity: true)
        legendGutterCache.removeAll(keepingCapacity: true)
        accessibilityModelKey = nil
        accessibilityModelCache = nil
        accessibilityModelSource = nil
    }

    func nextRandom(seed: UInt32) -> Double {
        if randomSeed != seed || randomState == nil {
            randomSeed = seed
            randomState = seed
        }

        var state = (randomState ?? seed) &+ 0x6D2B79F5
        randomState = state
        state = (state ^ (state >> 15)) &* (state | 1)
        state ^= state &+ ((state ^ (state >> 7)) &* (state | 61))
        return Double(state ^ (state >> 14)) / 4_294_967_296.0
    }

    func timedProgress(
        current: Double,
        target: Double,
        duration: TimeInterval,
        timestamp: TimeInterval,
        transition keyPath: ReferenceWritableKeyPath<LivelineRenderState, TimedTransition?>
    ) -> Double {
        if self[keyPath: keyPath]?.target != target {
            self[keyPath: keyPath] = TimedTransition(from: current, target: target, startTimestamp: timestamp)
        }

        guard var transition = self[keyPath: keyPath] else {
            return target
        }

        let elapsed = max(0, timestamp - transition.startTimestamp)
        guard duration > 0, elapsed < duration else {
            self[keyPath: keyPath] = nil
            return target
        }

        let t = elapsed / duration
        let eased = (1 - cos(t * .pi)) / 2
        transition.lastValue = transition.from + (transition.target - transition.from) * eased
        self[keyPath: keyPath] = transition
        return transition.lastValue
    }

    func transitionProgress(
        current: Double,
        target: Double,
        duration: TimeInterval,
        timestamp: TimeInterval,
        transition keyPath: ReferenceWritableKeyPath<LivelineRenderState, TimedTransition?>
    ) -> Double {
        guard !settlesTransitionsImmediately else {
            self[keyPath: keyPath] = nil
            return target
        }
        return timedProgress(
            current: current,
            target: target,
            duration: duration,
            timestamp: timestamp,
            transition: keyPath
        )
    }
}

struct LivelineAnimationFrame: Equatable {
    var deltaMilliseconds: TimeInterval
    var elapsed: TimeInterval
}

struct LivelinePaletteKey: Hashable {
    var accent: Color
    var mode: LivelineThemeMode
    var lineWidth: CGFloat
}

struct LivelineHistogramKey: Equatable {
    var storage: UInt
    var count: Int
    var first: Double
    var last: Double
    var binning: LivelineHistogramBinning
}

struct LivelineTreemapKey: Equatable {
    var storage: UInt
    var count: Int
    var firstValue: Double
    var lastValue: Double
    var rect: CGRect
    var padding: CGFloat
    var groupPadding: CGFloat
    var groupHeaderHeight: CGFloat
}

struct LivelineSankeyKey: Equatable {
    var storage: UInt
    var count: Int
    var firstValue: Double
    var lastValue: Double
}

struct LivelineContourKey: Equatable {
    var fingerprint: UInt64
    var count: Int
    var levelCount: Int
    var plot: CGRect
    var subdivisions: Int
    var isRTL: Bool
}

struct LivelineDistributionProfileKey: Hashable {
    var series: [LivelineDistributionSeries]
    var bandwidth: Double?
}

/// Holds the values themselves: comparing an unchanged array is one buffer check,
/// and a buffer the key keeps alive can neither be edited in place nor reused.
struct LivelineCalendarPlanKey: Equatable {
    var values: [LivelineCalendarValue]
    var showsMonthLabels: Bool
    // Two autoupdating calendars, zones or locales compare equal even after the
    // user changes the setting behind them, so compare what each resolves to.
    var calendar: Calendar.Identifier
    var locale: String
    var timeZone: String
    var offsetAtFirstValue: Int?
    var firstWeekday: Int

    init(values: [LivelineCalendarValue], style: LivelineCalendarHeatmapStyle) {
        self.values = values
        showsMonthLabels = style.showsMonthLabels
        calendar = style.calendar.identifier
        locale = (style.calendar.locale ?? .current).identifier
        let zone = style.calendar.timeZone
        timeZone = zone.identifier
        // Fixed offsets can share a minute-rounded identifier. Compare the
        // exact offset at a stable input date, independent of the wall clock.
        offsetAtFirstValue = values.first.map { zone.secondsFromGMT(for: $0.date) }
        firstWeekday = style.calendar.firstWeekday
    }
}

struct LivelineLegendGutterKey: Hashable {
    var labels: [String]
    var side: LivelineLegendSide
}

struct Particle {
    var position: CGPoint
    var velocity: CGVector
    var color: Color
    var radius: CGFloat
    var life: TimeInterval
    var maxLife: TimeInterval
}

struct OrderbookLabel: Identifiable {
    var id = UUID()
    var y: CGFloat
    var text: String
    var isBid: Bool
    var life: TimeInterval
    var maxLife: TimeInterval
    var intensity: Double
}

struct TimeAxisLabelState {
    var alpha: Double
    var text: String
    /// Measured through the graphics context, which is expensive enough that
    /// it must not repeat while the label text is unchanged.
    var measuredWidth: CGFloat?
}

struct TimedTransition {
    var from: Double
    var target: Double
    var startTimestamp: TimeInterval
    var lastValue: Double

    init(from: Double, target: Double, startTimestamp: TimeInterval) {
        self.from = from
        self.target = target
        self.startTimestamp = startTimestamp
        self.lastValue = from
    }
}

struct LivelineWaterfallKey: Equatable {
    var shape: LivelineDataShape
    var initialValue: Double
}
