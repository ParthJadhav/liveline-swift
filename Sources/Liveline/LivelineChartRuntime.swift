import Foundation
import SwiftUI

/// Pure rules for reconciling view-owned selections when public inputs change.
enum LivelineSelectionReconciler {
    static func window(
        current: TimeInterval,
        preferred: TimeInterval,
        options: [TimeInterval],
        preferExternalValue: Bool
    ) -> TimeInterval {
        let validOptions = options.filter { $0.isFinite && $0 > 0 }
        guard !validOptions.isEmpty else {
            return preferred.isFinite && preferred > 0 ? preferred : 30
        }

        if preferExternalValue, validOptions.contains(preferred) {
            return preferred
        }
        if validOptions.contains(current) {
            return current
        }
        if validOptions.contains(preferred) {
            return preferred
        }
        return validOptions[0]
    }

    static func hiddenSeries(current: Set<String>, availableIDs: [String]) -> Set<String> {
        reconciledSeries(current: current, availableIDs: availableIDs).hidden
    }

    private static func reconciledSeries(
        current: Set<String>,
        availableIDs: [String]
    ) -> (available: Set<String>, hidden: Set<String>) {
        let available = Set(availableIDs)
        var hidden = current.intersection(available)
        if !availableIDs.isEmpty, hidden.count == available.count {
            hidden.remove(availableIDs[0])
        }
        return (available, hidden)
    }

    static func toggledSeries(
        _ id: String,
        hidden current: Set<String>,
        availableIDs: [String]
    ) -> (hidden: Set<String>, isVisible: Bool)? {
        guard availableIDs.contains(id) else { return nil }
        var hidden = hiddenSeries(current: current, availableIDs: availableIDs)
        if hidden.remove(id) != nil {
            return (hidden, true)
        }

        let visibleCount = Set(availableIDs).reduce(into: 0) { count, availableID in
            if !hidden.contains(availableID) { count += 1 }
        }
        guard visibleCount > 1 else { return nil }
        hidden.insert(id)
        return (hidden, false)
    }

    static func toggleableSeriesIDs(
        hidden current: Set<String>,
        availableIDs: [String]
    ) -> Set<String> {
        let (available, hidden) = reconciledSeries(current: current, availableIDs: availableIDs)
        // With one distinct series visible, only hidden series can be toggled.
        return available.count - hidden.count > 1 ? available : hidden
    }
}

enum LivelineInteractionSource: Equatable {
    case pointer
    case scrub
}

/// Retains independent pointer and scrub locations so ending one input path
/// cannot clear a selection that is still owned by the other.
struct LivelineInteractionSessions: Equatable {
    private(set) var pointerLocation: CGPoint?
    private(set) var scrubLocation: CGPoint?
    private(set) var activeSource: LivelineInteractionSource?

    var activeLocation: CGPoint? {
        switch activeSource {
        case .pointer:
            return pointerLocation
        case .scrub:
            return scrubLocation
        case nil:
            return nil
        }
    }

    mutating func update(_ location: CGPoint, source: LivelineInteractionSource) {
        switch source {
        case .pointer:
            pointerLocation = location
        case .scrub:
            scrubLocation = location
        }
        activeSource = source
    }

    @discardableResult
    mutating func end(_ source: LivelineInteractionSource) -> CGPoint? {
        switch source {
        case .pointer:
            pointerLocation = nil
        case .scrub:
            scrubLocation = nil
        }

        guard activeSource == source else { return activeLocation }
        switch source {
        case .pointer where scrubLocation != nil:
            activeSource = .scrub
        case .scrub where pointerLocation != nil:
            activeSource = .pointer
        default:
            activeSource = nil
        }
        return activeLocation
    }

    mutating func clear() {
        pointerLocation = nil
        scrubLocation = nil
        activeSource = nil
    }
}

enum LivelineRemoteSelectionStep {
    case backward
    case forward
}

/// Keeps tvOS inspection traversal deterministic and independently testable
/// from SwiftUI's focus engine.
enum LivelineRemoteSelectionPolicy {
    static func nextIndex(
        current: Int?,
        targetCount: Int,
        step: LivelineRemoteSelectionStep
    ) -> Int? {
        guard targetCount > 0 else { return nil }
        let lastIndex = targetCount - 1
        let currentIndex = min(max(current ?? lastIndex, 0), lastIndex)
        switch step {
        case .backward:
            return max(currentIndex - 1, 0)
        case .forward:
            return min(currentIndex + 1, lastIndex)
        }
    }
}

enum LivelineControlMetrics {
    static let minimumHitDimension: CGFloat = 44
    /// Drawn chips are this much shorter than their tap area, above and below.
    static let chipVerticalInset: CGFloat = 8
}

/// Recognition policy for the iOS scrub pan. UIKit applies its own movement
/// threshold before asking this policy, so the chart only needs to choose an
/// axis. Vertical movement and exact ties deliberately belong to scrolling.
enum LivelineScrubPanPolicy {
    static func shouldBegin(velocity: CGPoint) -> Bool {
        guard velocity.x.isFinite, velocity.y.isFinite else { return false }
        return abs(velocity.x) > abs(velocity.y)
    }
}

/// How a macOS scroll event becomes a horizontal pan.
///
/// A trackpad reports both axes, so the dominant one decides: a mostly
/// horizontal swipe pans, a mostly vertical one belongs to whatever the chart
/// is embedded in. A wheel mouse reports only the vertical axis, so Shift —
/// the system-wide horizontal-scroll modifier — redirects it.
enum LivelineScrollPanPolicy {
    static func horizontalDelta(deltaX: CGFloat, deltaY: CGFloat, isShiftPressed: Bool) -> CGFloat {
        guard deltaX.isFinite, deltaY.isFinite else { return 0 }
        if abs(deltaX) > abs(deltaY) { return deltaX }
        if isShiftPressed { return deltaY }
        return 0
    }
}

/// Keeps recognition ownership stable for the lifetime of one pan and makes
/// end/cancel cleanup idempotent.
struct LivelineScrubSession {
    private(set) var isActive = false

    var shouldUpdate: Bool {
        isActive
    }

    mutating func begin() -> Bool {
        guard !isActive else { return false }
        isActive = true
        return true
    }

    mutating func finish() -> Bool {
        guard isActive else { return false }
        isActive = false
        return true
    }
}

/// Decides whether SwiftUI should keep requesting frames and how state should
/// settle when it does not. This is the single motion policy used by the chart.
struct LivelineMotionPolicy: Equatable {
    var isPaused: Bool
    var requiresTimeline: Bool
    var settlesImmediately: Bool
    var minimumInterval: TimeInterval = 1.0 / 60.0
    /// A candidate still needs three quiet seconds of rendered frames.
    var canRest = false

    /// Allow short transitions (including axis and series fades) to finish
    /// after the last input or moving frame. Count rendered animation time.
    static let settleTime: TimeInterval = 3

    static func resolve(
        configuration: LivelineChartConfiguration,
        capabilities: LivelineChartCapabilities,
        reduceMotion: Bool,
        snapshotElapsedTime: TimeInterval? = nil,
        rendersSettledFrame: Bool = false
    ) -> LivelineMotionPolicy {
        let repeatsForever = configuration.style.requiresContinuousFrames
            || configuration.loading
            || configuration.degen != nil
            || configuration.orderbook != nil
            || configuration.activePoint?.pulse == true
            || snapshotElapsedTime != nil
        let wantsContinuousFrames = capabilities.isRealtime || configuration.fadeEffects || repeatsForever
        let requiresTimeline = !configuration.paused && !reduceMotion && wantsContinuousFrames
        return LivelineMotionPolicy(
            isPaused: configuration.paused,
            requiresTimeline: requiresTimeline,
            // A still export draws one frame and stops, so every ramp has to be
            // shown at its destination rather than at its first millisecond.
            settlesImmediately: reduceMotion || rendersSettledFrame || (!requiresTimeline && !configuration.paused),
            minimumInterval: configuration.style.preferredFrameInterval ?? 1.0 / 60.0,
            canRest: configuration.motion.pausesWhenSettled && requiresTimeline
                && !repeatsForever && !rendersSettledFrame
        )
    }
}

struct LivelineInteractionSnapshot {
    var layout: LivelineLayout
    var points: [LivelinePoint]
    var behavior: LivelineHoverBehavior
    var isEnabled: Bool
    var targets: [LivelineInteractionTarget] = []
    var targetScope: TargetScope = .all
    // The formatted tooltip is location-specific. The frame's unformatted
    // marks can answer any number of pointer callbacks, including misses.
    var hoverMarks: [LivelineAdvancedInteractionBuilder.DirectMark] = []
    /// Layer bounds of a centered stack, whose total is not a height on the
    /// chart. Empty for every other chart.
    var centeredStackBounds: [LivelinePoint] = []

    // Only reuse a narrowed snapshot for the coordinates it was built for.
    // Input can move between frames, including within a single hit region.
    enum TargetScope {
        case all
        case x(CGFloat)
        case location(CGPoint)
    }

    func needsTargets(at location: CGPoint) -> Bool {
        hoverMarks.isEmpty && needsTooltipTargets(at: location)
    }

    fileprivate func needsTooltipTargets(at location: CGPoint) -> Bool {
        guard isEnabled, behavior == .none else { return false }
        guard !targets.isEmpty else { return true }
        switch targetScope {
        case .all: return false
        case .x(let x): return x != location.x
        case .location(let point): return point != location
        }
    }
}

struct LivelineTooltipRow {
    var label: String
    var value: String
    var color: Color
}

struct LivelineTooltipSelection {
    var hover: LivelineHoverPoint
    var heading: String?
    var rows: [LivelineTooltipRow]
    var anchor: CGPoint
}

struct LivelineInteractionTarget {
    var selection: LivelineTooltipSelection
    var region: LivelineInteractionRegion
}

enum LivelineInteractionRegion {
    /// Hit slack applied to rect regions, so a pointer just outside a mark
    /// still selects it. Shared with the interaction builder, which narrows
    /// rect-region charts to the marks this slack can reach.
    static let rectHitSlack: CGFloat = 8

    case x
    case rect(CGRect)
    case circle(center: CGPoint, radius: CGFloat)
    case path(Path)
    case sector(center: CGPoint, innerRadius: CGFloat, outerRadius: CGFloat, startAngle: Double, endAngle: Double)
}

/// Converts pointer input into chart values without performing callbacks or
/// mutating rendering state.
enum LivelineHoverResolver {
    static func resolve(
        location: CGPoint?,
        snapshot: LivelineInteractionSnapshot?
    ) -> LivelineHoverPoint? {
        guard let location, let snapshot, snapshot.isEnabled else { return nil }
        // Advanced charts carry their own folded or pane-specific anchors.
        // Cartesian callbacks must still interpolate at the current pointer.
        if snapshot.behavior == .none {
            if !snapshot.hoverMarks.isEmpty, snapshot.needsTooltipTargets(at: location) {
                return LivelineAdvancedInteractionBuilder.DirectMark.hover(at: location, in: snapshot.hoverMarks)
            }
            return resolveSelection(location: location, snapshot: snapshot)?.hover
        }
        if let direct = directHit(location, in: snapshot) { return direct.hover }
        return resolveHover(location: location, snapshot: snapshot)
    }

    static func resolveSelection(
        location: CGPoint?,
        snapshot: LivelineInteractionSnapshot?
    ) -> LivelineTooltipSelection? {
        guard let location,
              let snapshot,
              snapshot.isEnabled, !snapshot.needsTooltipTargets(at: location)
        else {
            return nil
        }

        if !snapshot.targets.isEmpty {
            if let direct = directHit(location, in: snapshot) { return direct }

            let plot = CGRect(
                x: snapshot.layout.plotLeftX,
                y: snapshot.layout.padding.top,
                width: snapshot.layout.chartWidth,
                height: snapshot.layout.chartHeight
            )
            guard plot.contains(location) else { return nil }
            return snapshot.targets.lazy
                .filter { if case .x = $0.region { return true }; return false }
                .min { abs($0.selection.anchor.x - location.x) < abs($1.selection.anchor.x - location.x) }?
                .selection
        }

        guard let hover = resolveHover(location: location, snapshot: snapshot) else { return nil }
        return LivelineTooltipSelection(
            hover: hover,
            heading: nil,
            rows: [],
            anchor: CGPoint(x: hover.x, y: hover.y)
        )
    }

    /// The target whose region holds the pointer, nearest anchor first.
    private static func directHit(
        _ location: CGPoint,
        in snapshot: LivelineInteractionSnapshot
    ) -> LivelineTooltipSelection? {
        snapshot.targets.lazy
            .filter { contains(location, region: $0.region) }
            .min { distanceSquared(location, $0.selection.anchor) < distanceSquared(location, $1.selection.anchor) }?
            .selection
    }

    private static func resolveHover(
        location: CGPoint,
        snapshot: LivelineInteractionSnapshot
    ) -> LivelineHoverPoint? {
        guard snapshot.behavior != .none,
              location.x >= snapshot.layout.plotLeftX,
              location.x <= snapshot.layout.rightX
        else { return nil }

        let time = snapshot.layout.time(for: location.x)
        switch snapshot.behavior {
        case .none:
            return nil
        case .discrete:
            guard let nearest = nearestPoint(to: time, in: snapshot.points) else { return nil }
            let stackTop = snapshot.centeredStackBounds.lazy
                .filter { $0.time == nearest.time }
                .map(\.value)
                .max()
            return LivelineHoverPoint(
                time: nearest.time,
                value: nearest.value,
                x: snapshot.layout.x(for: nearest.time),
                y: stackTop.map { snapshot.layout.clampedY(for: $0) } ?? snapshot.layout.y(for: nearest.value)
            )
        case .interpolated:
            guard let value = LivelineMath.interpolateOrdered(points: snapshot.points, at: time) else {
                return nil
            }
            return LivelineHoverPoint(
                time: time,
                value: value,
                x: location.x,
                y: snapshot.layout.y(for: value)
            )
        }
    }

    static func contains(_ location: CGPoint, region: LivelineInteractionRegion) -> Bool {
        switch region {
        case .x:
            return false
        case let .rect(rect):
            return rect
                .insetBy(dx: -LivelineInteractionRegion.rectHitSlack, dy: -LivelineInteractionRegion.rectHitSlack)
                .contains(location)
        case let .circle(center, radius):
            return distanceSquared(location, center) <= radius * radius
        case let .path(path):
            return path.contains(location, eoFill: false)
        case let .sector(center, innerRadius, outerRadius, startAngle, endAngle):
            let dx = location.x - center.x
            let dy = location.y - center.y
            let radius = hypot(dx, dy)
            guard radius >= innerRadius, radius <= outerRadius else { return false }
            let fullTurn = 2 * Double.pi
            // A complete ring has equivalent normalized start/end angles. Test
            // the original span first so a one-segment donut remains hittable
            // around its entire circumference instead of only on one ray.
            if abs(endAngle - startAngle) >= fullTurn - 0.000_001 {
                return true
            }
            var angle = atan2(Double(dy), Double(dx)).truncatingRemainder(dividingBy: fullTurn)
            if angle < 0 { angle += fullTurn }
            var start = startAngle.truncatingRemainder(dividingBy: fullTurn)
            if start < 0 { start += fullTurn }
            var end = endAngle
            while end < start { end += fullTurn }
            if angle < start { angle += fullTurn }
            return angle >= start && angle <= end
        }
    }

    static func distanceSquared(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        let dx = lhs.x - rhs.x
        let dy = lhs.y - rhs.y
        return dx * dx + dy * dy
    }

    private static func nearestPoint(to time: TimeInterval, in points: [LivelinePoint]) -> LivelinePoint? {
        guard !points.isEmpty else { return nil }
        var lower = 0
        var upper = points.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if points[middle].time < time {
                lower = middle + 1
            } else {
                upper = middle
            }
        }

        if lower == 0 { return points[0] }
        if lower == points.count { return points[points.count - 1] }
        let before = points[lower - 1]
        let after = points[lower]
        return abs(before.time - time) <= abs(after.time - time) ? before : after
    }
}
