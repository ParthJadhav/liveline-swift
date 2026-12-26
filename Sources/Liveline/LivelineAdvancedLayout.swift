import SwiftUI

extension CGRect {
    /// Leave a finite body when scaled padding exceeds the available space.
    func livelineInset(dx: CGFloat, dy: CGFloat) -> CGRect {
        insetBy(dx: min(dx, width * 0.45), dy: min(dy, height * 0.45))
    }
}

/// The single source of truth for where every advanced chart places its marks.
///
/// Drawing and hit testing are two readers of the same geometry. When each one
/// derives its own plot rect, gutters, and slot widths the two drift silently:
/// the tooltip lands beside the mark it names, or a series that fails to produce
/// a density profile shifts every remaining hit region by one slot. Both passes
/// go through this file so a layout change is impossible to apply to only one of
/// them.
///
/// Layouts are pure functions of the content, the style, and the resolved
/// `LivelineLayout`. They never touch `GraphicsContext`, so the interaction
/// builder can call them outside a draw pass.
enum LivelineAdvancedLayout {}

// MARK: - Distributions

/// A distribution paired with the profile that was actually derived for it.
///
/// `densityProfile` returns nil for a series with no finite observations, so the
/// drawn slots are indexed by *this* array rather than by the caller's input.
struct LivelineDistributionProfile {
    var series: LivelineDistributionSeries
    var profile: LivelineDensityProfile

    var valueDomain: ClosedRange<Double> {
        let lower = profile.samples.first?.value ?? profile.minimum
        let upper = profile.samples.last?.value ?? profile.maximum
        return lower <= upper ? lower...upper : upper...lower
    }
}
struct LivelineViolinLayout {
    var profiles: [LivelineDistributionProfile]
    var plot: CGRect
    var bodyBottom: CGFloat
    var slot: CGFloat
    var valueDomain: ClosedRange<Double>
    var isRTL: Bool

    func centerX(at index: Int) -> CGFloat {
        let offset = slot * (CGFloat(index) + 0.5)
        return isRTL ? plot.maxX - offset : plot.minX + offset
    }

    func halfWidth(ratio: CGFloat) -> CGFloat { slot * ratio * 0.5 }

    /// The full-height column a violin occupies, used as its hit region.
    func slotRect(at index: Int) -> CGRect {
        CGRect(
            x: isRTL
                ? plot.maxX - CGFloat(index + 1) * slot
                : plot.minX + CGFloat(index) * slot,
            y: plot.minY,
            width: slot,
            height: max(bodyBottom - plot.minY, 1)
        )
    }
}

struct LivelineRidgelineLayout {
    var profiles: [LivelineDistributionProfile]
    var body: CGRect
    var rowStride: CGFloat
    var ridgeHeight: CGFloat
    var valueDomain: ClosedRange<Double>

    func baseline(at index: Int) -> CGFloat { body.minY + ridgeHeight + rowStride * CGFloat(index) }

    func x(value: Double, isRTL: Bool) -> CGFloat {
        LivelineRenderer.mapped(
            value,
            from: valueDomain,
            to: isRTL ? (body.maxX, body.minX) : (body.minX, body.maxX))
    }

    func rowRect(at index: Int) -> CGRect {
        let top = max(baseline(at: index) - ridgeHeight, body.minY)
        return CGRect(
            x: body.minX,
            y: top,
            width: body.width,
            height: min(ridgeHeight, body.maxY - top)
        )
    }
}

extension LivelineAdvancedLayout {
    static func horizonFoldedHeight(
        value: Double,
        band: Int,
        bandHeight: Double,
        plotHeight: CGFloat
    ) -> CGFloat {
        guard bandHeight.isFinite, bandHeight > 0, plotHeight.isFinite, plotHeight > 0 else {
            return 0
        }
        let magnitude = min(
            max(abs(value) - Double(max(band, 0)) * bandHeight, 0),
            bandHeight)
        return CGFloat(magnitude / bandHeight) * plotHeight
    }

    static func distributionProfiles(
        _ series: [LivelineDistributionSeries],
        bandwidth: Double?
    ) -> [LivelineDistributionProfile] {
        series.compactMap { entry in
            LivelineAdvancedMath.densityProfile(values: entry.values, bandwidth: bandwidth)
                .map { LivelineDistributionProfile(series: entry, profile: $0) }
        }
    }

    static func violin(
        series: [LivelineDistributionSeries],
        style: LivelineViolinStyle,
        layout: LivelineLayout,
        textScale: LivelineTextScale,
        profiles suppliedProfiles: [LivelineDistributionProfile]? = nil
    ) -> LivelineViolinLayout {
        let profiles = suppliedProfiles ?? distributionProfiles(series, bandwidth: style.bandwidth)
        let plot = LivelineRenderer.advancedPlotRect(layout)
            .livelineInset(dx: textScale.scaled(4), dy: textScale.scaled(4))
        let labelHeight = style.showsLabels ? min(plot.height * 0.45, textScale.scaled(22)) : 0
        let lower = profiles.compactMap { $0.profile.samples.first?.value }.min() ?? 0
        let upper = profiles.compactMap { $0.profile.samples.last?.value }.max() ?? 1
        return LivelineViolinLayout(
            profiles: profiles,
            plot: plot,
            bodyBottom: plot.maxY - labelHeight,
            slot: plot.width / CGFloat(max(profiles.count, 1)),
            valueDomain: lower <= upper ? lower...upper : upper...lower,
            isRTL: layout.isRTL
        )
    }

    static func ridgeline(
        series: [LivelineDistributionSeries],
        style: LivelineRidgelineStyle,
        layout: LivelineLayout,
        textScale: LivelineTextScale,
        profiles suppliedProfiles: [LivelineDistributionProfile]? = nil
    ) -> LivelineRidgelineLayout {
        let profiles = suppliedProfiles ?? distributionProfiles(series, bandwidth: style.bandwidth)
        let plot = LivelineRenderer.advancedPlotRect(layout)
            .livelineInset(dx: textScale.scaled(4), dy: textScale.scaled(8))
        let labelWidth = style.showsLabels ? min(textScale.scaled(82), layout.chartWidth * 0.24) : 0
        let body = CGRect(
            x: plot.minX + (layout.isRTL ? 0 : labelWidth),
            y: plot.minY,
            width: max(plot.width - labelWidth, 1),
            height: plot.height
        )
        let rowStride =
            body.height / CGFloat(max(Double(profiles.count) + Double(style.resolvedOverlap), 1))
        let lower = profiles.compactMap { $0.profile.samples.first?.value }.min() ?? 0
        let upper = profiles.compactMap { $0.profile.samples.last?.value }.max() ?? 1
        return LivelineRidgelineLayout(
            profiles: profiles,
            body: body,
            rowStride: rowStride,
            ridgeHeight: rowStride * (1 + style.resolvedOverlap),
            valueDomain: lower <= upper ? lower...upper : upper...lower
        )
    }
}

// MARK: - Calendar

/// The date arithmetic behind a calendar heatmap: which civil days it spans and
/// what each one shows. It depends only on the values and the calendar, never on
/// the plot, so `LivelineRenderState` keeps it from frame to frame.
struct LivelineCalendarPlan {
    struct Day {
        /// Civil days from the first day. Days the time zone skipped are absent.
        var offset: Int
        var entry: LivelineCalendarValue?
        /// Set on the first day drawn in each month.
        var monthLabel: String?
    }

    var calendar: Calendar
    var firstDay: Date
    var totalDays: Int
    /// Weekday slots before the first day, so day 0 lands on its real weekday row.
    var leadingOffset: Int
    var maximumValue: Double
    var days: [Day]
    /// Starts at Sunday, whatever the calendar's first weekday.
    var weekdaySymbols: [String]
}

struct LivelineCalendarLayout {
    var plan: LivelineCalendarPlan
    var body: CGRect
    var cell: CGFloat
    var spacing: CGFloat
    var originX: CGFloat
    var weekCount: Int
    var isRTL: Bool

    var totalDays: Int { plan.totalDays }

    /// `dayOffset` counts civil days from the plan's `firstDay`.
    func rect(dayOffset: Int) -> CGRect {
        let index = dayOffset + plan.leadingOffset
        let logicalColumn = index / 7
        let column = isRTL ? weekCount - 1 - logicalColumn : logicalColumn
        return CGRect(
            x: originX + CGFloat(column) * (cell + spacing),
            y: body.minY + CGFloat(index % 7) * (cell + spacing),
            width: cell,
            height: cell
        )
    }
}

extension LivelineAdvancedLayout {
    static let maximumCalendarDays = 366
    /// The largest share of a day's pitch the gap may take: at most a third
    /// of the cell beside it.
    static let calendarMaximumGapShare: CGFloat = 0.25

    /// Reads a date in one time zone and returns the same civil day in another.
    ///
    /// Days are counted in GMT, where each lasts 24 hours. Locally, no hour is
    /// safe to count from: Cairo and Santiago skip a midnight every year, and
    /// Khartoum once skipped a noon. Returns nil for a day the destination never
    /// had, like 30 December 2011 in Samoa.
    private static func civilDay(of date: Date, from source: Calendar, to destination: Calendar) -> Date? {
        let units: Set<Calendar.Component> = [.era, .year, .month, .day]
        let day = source.dateComponents(units, from: date)
        var noon = day
        noon.hour = 12
        guard let result = destination.date(from: noon) else { return nil }
        let found = destination.dateComponents(units, from: result)
        guard found.day == day.day, found.month == day.month else { return nil }
        return result
    }

    private static func gmt(_ calendar: Calendar) -> Calendar {
        var calendar = calendar
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }

    /// The start of the civil day `offset` days after the one containing `date`,
    /// or nil if the calendar's time zone skipped that day.
    static func calendarDay(_ offset: Int, from date: Date, calendar: Calendar) -> Date? {
        calendarDays(CollectionOfOne(offset), from: date, calendar: calendar)[0]
    }

    /// ``calendarDay(_:from:calendar:)`` for several offsets from one date.
    static func calendarDays(
        _ offsets: some Collection<Int>, from date: Date, calendar: Calendar
    ) -> [Date?] {
        let gmt = gmt(calendar)
        let origin = civilDay(of: date, from: calendar, to: gmt)
        return offsets.map { offset in
            origin
                .flatMap { gmt.date(byAdding: .day, value: offset, to: $0) }
                .flatMap { civilDay(of: $0, from: gmt, to: calendar) }
                .map(calendar.startOfDay(for:))
        }
    }

    /// Civil days between the days containing two dates.
    static func calendarDayOffset(from start: Date, to end: Date, calendar: Calendar) -> Int {
        let gmt = gmt(calendar)
        guard let start = civilDay(of: start, from: calendar, to: gmt),
              let end = civilDay(of: end, from: calendar, to: gmt)
        else { return 0 }
        return gmt.dateComponents([.day], from: start, to: end).day ?? 0
    }

    static func calendarValuesInSupportedSpan(
        _ values: [LivelineCalendarValue],
        calendar: Calendar
    ) -> [LivelineCalendarValue] {
        let sorted = values.sorted { $0.date < $1.date }
        guard let last = sorted.last else { return [] }
        guard
            let firstSupportedDay = calendarDay(
                -(maximumCalendarDays - 1), from: last.date, calendar: calendar)
                ?? calendarDay(-(maximumCalendarDays - 2), from: last.date, calendar: calendar)
        else { return Array(sorted.suffix(maximumCalendarDays)) }
        // No civil day lasts two days, so only values that close to the first
        // supported day need the calendar to tell which side of it they are on.
        return sorted.filter {
            let distance = $0.date.timeIntervalSince(firstSupportedDay)
            return abs(distance) > 2 * 86_400
                ? distance > 0 : calendar.startOfDay(for: $0.date) >= firstSupportedDay
        }
    }

    static func calendarPlan(
        values: [LivelineCalendarValue],
        calendar: Calendar,
        showsMonthLabels: Bool
    ) -> LivelineCalendarPlan? {
        var calendar = calendar
        calendar.locale = calendar.locale ?? .current
        let values = calendarValuesInSupportedSpan(values, calendar: calendar)
        guard let firstDate = values.first?.date, let lastDate = values.last?.date else { return nil }
        let firstDay = calendar.startOfDay(for: firstDate)
        let weekday = calendar.component(.weekday, from: firstDay)
        let leadingOffset = (weekday - calendar.firstWeekday + 7) % 7
        let totalDays = calendarDayOffset(from: firstDate, to: lastDate, calendar: calendar) + 1
        let valuesByDay = calendarValuesByDay(values, calendar: calendar)

        let monthFormatter = showsMonthLabels ? DateFormatter() : nil
        monthFormatter?.locale = calendar.locale
        monthFormatter?.calendar = calendar
        monthFormatter?.timeZone = calendar.timeZone
        monthFormatter?.dateFormat = "MMM"
        var labelledMonths: Set<[Int?]> = []
        let days = calendarDays(0..<totalDays, from: firstDay, calendar: calendar)
            .enumerated().compactMap { offset, date -> LivelineCalendarPlan.Day? in
                guard let date else { return nil }
                var day = LivelineCalendarPlan.Day(offset: offset, entry: valuesByDay[date])
                if let monthFormatter {
                    let month = calendar.dateComponents([.era, .year, .month], from: date)
                    if labelledMonths.insert([month.era, month.year, month.month]).inserted {
                        day.monthLabel = monthFormatter.string(from: date)
                    }
                }
                return day
            }
        return LivelineCalendarPlan(
            calendar: calendar,
            firstDay: firstDay,
            totalDays: totalDays,
            leadingOffset: leadingOffset,
            maximumValue: max(valuesByDay.values.map(\.value).max() ?? 0, 0.000_001),
            days: days,
            weekdaySymbols: calendar.veryShortWeekdaySymbols
        )
    }

    static func calendar(
        values: [LivelineCalendarValue],
        style: LivelineCalendarHeatmapStyle,
        layout: LivelineLayout,
        textScale: LivelineTextScale,
        state: LivelineRenderState? = nil
    ) -> LivelineCalendarLayout? {
        guard let plan = state?.calendarPlan(values: values, style: style)
            ?? calendarPlan(
                values: values, calendar: style.calendar, showsMonthLabels: style.showsMonthLabels)
        else { return nil }
        let weeks = max(Int(ceil(Double(plan.totalDays + plan.leadingOffset) / 7)), 1)
        let weekdayGutter = style.showsWeekdayLabels ? textScale.scaled(22) : 0
        let monthGutter = style.showsMonthLabels ? textScale.scaled(18) : 0
        let plot = LivelineRenderer.advancedPlotRect(layout)
            .livelineInset(dx: textScale.scaled(4), dy: textScale.scaled(4))
        let body = CGRect(
            x: layout.isRTL ? plot.minX : plot.minX + weekdayGutter,
            y: plot.minY + monthGutter,
            width: max(plot.width - weekdayGutter, 1),
            height: max(plot.height - monthGutter, 1)
        )
        // A full year is 53 or 54 columns. At phone widths a fixed gap would eat
        // more of each column than the day cell itself, so the gap is capped
        // at a share of the per-day pitch. Roomy layouts keep the requested gap.
        let pitch = min(body.width / CGFloat(weeks), body.height / 7)
        let spacing = min(style.resolvedCellSpacing, pitch * calendarMaximumGapShare)
        let cell = min(
            (body.width - spacing * CGFloat(max(weeks - 1, 0))) / CGFloat(weeks),
            (body.height - spacing * 6) / 7
        )
        let usedWidth = cell * CGFloat(weeks) + spacing * CGFloat(max(weeks - 1, 0))
        return LivelineCalendarLayout(
            plan: plan,
            body: body,
            cell: max(cell, 0.1),
            spacing: spacing,
            originX: body.minX + max((body.width - usedWidth) / 2, 0),
            weekCount: weeks,
            isRTL: layout.isRTL
        )
    }

    /// Collapses same-day entries onto the single cell that represents them.
    ///
    /// Two observations can legitimately share a civil day (a duplicate import,
    /// or two timestamps either side of midnight in the style's calendar), and
    /// `normalized()` only sorts. The last entry for a day wins, matching the
    /// sorted order the caller already relies on.
    static func calendarValuesByDay(
        _ values: [LivelineCalendarValue],
        calendar: Calendar
    ) -> [Date: LivelineCalendarValue] {
        var result: [Date: LivelineCalendarValue] = [:]
        result.reserveCapacity(values.count)
        for value in values {
            result[calendar.startOfDay(for: value.date)] = value
        }
        return result
    }
}

// MARK: - Gantt

struct LivelineGanttLayout {
    var plot: CGRect
    var slot: CGFloat
    var rowSpacing: CGFloat

    func laneCenterY(_ lane: Int) -> CGFloat { plot.minY + slot * (CGFloat(lane) + 0.5) }

    /// `reveal` grows the bar horizontally while the chart animates in; hit
    /// testing asks for the settled bar by leaving it at 1.
    func rect(for task: LivelineGanttTask, layout: LivelineLayout, reveal: Double = 1) -> CGRect {
        let x1 = layout.x(for: task.start)
        let x2 = layout.x(for: task.end)
        let width = max(abs(x2 - x1) * CGFloat(reveal), 2)
        return CGRect(
            x: layout.isRTL ? max(x1, x2) - width : min(x1, x2),
            y: plot.minY + slot * CGFloat(task.lane) + rowSpacing / 2,
            width: width,
            height: max(slot - rowSpacing, 2)
        )
    }
}

extension LivelineAdvancedLayout {
    static func gantt(
        tasks: [LivelineGanttTask],
        style: LivelineGanttStyle,
        layout: LivelineLayout,
        textScale: LivelineTextScale
    ) -> LivelineGanttLayout {
        let maximumLane = min(max(tasks.map(\.lane).max() ?? 0, 0), 10_000)
        let laneCount = maximumLane + 1
        let plot = LivelineRenderer.advancedPlotRect(layout)
            .livelineInset(dx: textScale.scaled(2), dy: textScale.scaled(4))
        return LivelineGanttLayout(
            plot: plot,
            slot: plot.height / CGFloat(laneCount),
            rowSpacing: min(style.resolvedRowSpacing, plot.height / CGFloat(laneCount) * 0.9)
        )
    }

    /// Duplicate task identifiers are legal input, so this keeps the first task
    /// for an identifier instead of trapping the way `uniqueKeysWithValues` does.
    static func ganttTasksByID(_ tasks: [LivelineGanttTask]) -> [String: LivelineGanttTask] {
        var result: [String: LivelineGanttTask] = [:]
        result.reserveCapacity(tasks.count)
        for task in tasks where result[task.id] == nil {
            result[task.id] = task
        }
        return result
    }

    static func ganttTaskIndicesIntersectingViewport(
        _ tasks: [LivelineGanttTask],
        layout: LivelineLayout
    ) -> [Int] {
        tasks.indices.filter {
            tasks[$0].end >= layout.leftEdge && tasks[$0].start <= layout.rightEdge
        }
    }
}

// MARK: - Bump

struct LivelineBumpLayout {
    var body: CGRect
    var rankDomain: ClosedRange<Double>
    var lowerRankIsBetter: Bool
    var timeDomain: ClosedRange<TimeInterval>
    var isRTL: Bool

    func x(time: TimeInterval) -> CGFloat {
        let x = LivelineRenderer.mapped(time, from: timeDomain, to: body.minX...body.maxX)
        return isRTL ? body.minX + body.maxX - x : x
    }

    func time(at x: CGFloat) -> TimeInterval {
        let fraction = min(1, max(0, (x - body.minX) / body.width))
        return timeDomain.lowerBound + Double(isRTL ? 1 - fraction : fraction)
            * (timeDomain.upperBound - timeDomain.lowerBound)
    }

    /// Intersect a straight rank segment with the time window before drawing.
    /// Clamping only X would move offscreen ranks onto the visible endpoints.
    func clippedPoints(in points: [LivelineRankPoint]) -> [LivelineRankPoint] {
        guard let range = visibleIndexRange(in: points, includingBoundaryPoints: true) else { return [] }
        var result = Array(points[range])
        guard result.count >= 2 else { return result }
        func sample(_ a: LivelineRankPoint, _ b: LivelineRankPoint, at time: Double) -> LivelineRankPoint {
            let t = LivelineScalar.unitPosition(time, in: a.time...b.time)
            return .init(time: time, rank: (1 - t) * a.rank + t * b.rank)
        }
        let last = result.count - 1
        if result[0].time < timeDomain.lowerBound {
            result[0] = sample(result[0], result[1], at: timeDomain.lowerBound)
        }
        if result[last].time > timeDomain.upperBound {
            result[last] = sample(result[last - 1], result[last], at: timeDomain.upperBound)
        }
        return result
    }

    func y(rank: Double) -> CGFloat {
        let t = LivelineScalar.unitPosition(rank, in: rankDomain)
        return body.minY + CGFloat(lowerRankIsBetter ? t : 1 - t) * body.height
    }

    /// Finds the visible slice without walking an arbitrarily long live history.
    /// The input model is time-sorted, so two binary searches reduce each render
    /// pass to O(log n + visible points).
    func visibleIndexRange(
        in points: [LivelineRankPoint],
        includingBoundaryPoints: Bool
    ) -> ClosedRange<Int>? {
        guard !points.isEmpty else { return nil }

        var low = 0
        var high = points.count
        while low < high {
            let middle = low + (high - low) / 2
            if points[middle].time < timeDomain.lowerBound {
                low = middle + 1
            } else {
                high = middle
            }
        }
        let firstVisible = low

        low = firstVisible
        high = points.count
        while low < high {
            let middle = low + (high - low) / 2
            if points[middle].time <= timeDomain.upperBound {
                low = middle + 1
            } else {
                high = middle
            }
        }
        let visibleEnd = low
        guard firstVisible < visibleEnd else {
            guard includingBoundaryPoints, firstVisible > 0, firstVisible < points.count else {
                return nil
            }
            return (firstVisible - 1)...firstVisible
        }
        let first = includingBoundaryPoints ? max(firstVisible - 1, 0) : firstVisible
        let last = includingBoundaryPoints ? min(visibleEnd, points.count - 1) : visibleEnd - 1
        return first...last
    }
}

extension LivelineAdvancedLayout {
    static func bumpDomain(_ series: [LivelineRankSeries]) -> ClosedRange<Double>? {
        var minimum = Double.infinity
        var maximum = -Double.infinity
        for entry in series {
            for point in entry.points {
                minimum = min(minimum, point.rank)
                maximum = max(maximum, point.rank)
            }
        }
        return minimum <= maximum ? minimum...maximum : nil
    }

    static func bump(
        series: [LivelineRankSeries],
        style: LivelineBumpStyle,
        layout: LivelineLayout,
        textScale: LivelineTextScale,
        state: LivelineRenderState? = nil
    ) -> LivelineBumpLayout? {
        guard let domain = state?.bumpDomain(series) ?? bumpDomain(series) else { return nil }
        let labelReserve =
            style.showsEndLabels ? min(textScale.scaled(82), layout.chartWidth * 0.26) : 0
        let plot = LivelineRenderer.advancedPlotRect(layout)
            .livelineInset(dx: textScale.scaled(3), dy: textScale.scaled(8))
        return LivelineBumpLayout(
            body: CGRect(
                x: plot.minX + (layout.isRTL ? labelReserve : 0),
                y: plot.minY,
                width: max(plot.width - labelReserve, 1),
                height: plot.height
            ),
            rankDomain: domain,
            lowerRankIsBetter: style.lowerRankIsBetter,
            timeDomain: layout.leftEdge...(layout.leftEdge == layout.rightEdge
                ? layout.rightEdge + 1 : layout.rightEdge),
            isRTL: layout.isRTL
        )
    }
}
