import SwiftUI

/// Requests frames until the chart has settled, then rests until it is given a
/// new `wake` token, which every update of the chart carries.
///
/// The rest is state of its own so that taking it does not re-evaluate the
/// chart, which would count as an update and end it.
private struct LivelineRestingTimeline<Content: View>: View {
    let renderState: LivelineRenderState
    let wake: Int?
    let motion: LivelineMotionPolicy
    @State var restedWake: Int?
    @ViewBuilder let content: (TimeInterval) -> Content

    var body: some View {
        let paused = wake != nil && restedWake == wake
        TimelineView(.animation(minimumInterval: motion.minimumInterval, paused: paused)) { timeline in
            content(renderState.frameTimestamp(
                timeline.date.timeIntervalSince1970, now: Date().timeIntervalSince1970
            ))
        }
        .task(id: wake) { @MainActor in
            guard let wake, !Task.isCancelled,
                  renderState.beginTimeline(ifCurrent: wake, at: Date().timeIntervalSince1970)
            else { return }
            if restedWake == wake { restedWake = nil }
            if await renderState.waitForRest(ifCurrent: wake), !Task.isCancelled, renderState.pendingWake == wake {
                restedWake = wake
            }
        }
    }
}

extension LivelineChart {
    var isInspectingChart: Bool {
        #if os(tvOS)
        if remoteInspectionActive || remoteChartHasFocus { return true }
        #endif
        return interactionSessions.activeLocation != nil || accessibilityIndex != nil
            || zoomBaseline != nil || panBaseline != nil
    }

    @ViewBuilder
    func chartSurface(
        timelineInput: Int?,
        size: CGSize,
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics,
        motion: LivelineMotionPolicy,
        snapshotElapsedTime: TimeInterval?,
        accessibilityModel: LivelineAccessibilityPresentation
    ) -> some View {
        let wake = renderState.updateTimeline(
            input: timelineInput, size: size, at: Date().timeIntervalSince1970
        )
        let canvas = { (timestamp: TimeInterval) in
            self.chartCanvas(
                wallTimestamp: timestamp,
                configuration: configuration,
                semantics: semantics,
                motion: motion,
                snapshotElapsedTime: snapshotElapsedTime,
                accessibilityModel: accessibilityModel
            )
        }
        if motion.requiresTimeline {
            if configuration.motion.pausesWhenSettled {
                LivelineRestingTimeline(renderState: renderState, wake: wake, motion: motion, content: canvas)
            } else {
                TimelineView(.animation(minimumInterval: motion.minimumInterval)) { timeline in
                    canvas(timeline.date.timeIntervalSince1970)
                }
            }
        } else {
            canvas(Date().timeIntervalSince1970)
        }
    }

    func chartCanvas(
        wallTimestamp: TimeInterval,
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics,
        motion: LivelineMotionPolicy,
        snapshotElapsedTime: TimeInterval?,
        accessibilityModel presentation: LivelineAccessibilityPresentation
    ) -> some View {
        let accessibilityModel = presentation.model
        return scrubbableChartCanvas(
            wallTimestamp: wallTimestamp,
            configuration: configuration,
            semantics: semantics,
            motion: motion,
            snapshotElapsedTime: snapshotElapsedTime
        )
        // Hover sits outside the press-driven surfaces above so a cursor can
        // inspect the chart without a button held down, and so the iOS scrub
        // overlay does not swallow pointer movement on iPad.
        .livelinePointerHover(
            isEnabled: configuration.showsTooltipOnHover,
            onMove: { location in
                updateHover(at: location, source: .pointer, configuration: configuration)
            },
            onExit: {
                endHover(source: .pointer, configuration: configuration)
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityModel.label))
        .accessibilityValue(Text(presentation.spokenValue))
        .accessibilityHint(Text(accessibilityModel.hint))
        .accessibilityAdjustableAction { direction in
            if accessibilityModel.entries.isEmpty,
               accessibilityModel.entryCount > 0 {
                accessibilityInspectionRequested = true
                switch direction {
                case .increment:
                    accessibilityIndex = 0
                case .decrement:
                    accessibilityIndex = accessibilityModel.entryCount - 1
                @unknown default:
                    break
                }
                return
            }
            switch direction {
            case .increment:
                accessibilityIndex = accessibilityModel.adjustedIndex(
                    from: accessibilityIndex,
                    direction: .increment
                )
            case .decrement:
                accessibilityIndex = accessibilityModel.adjustedIndex(
                    from: accessibilityIndex,
                    direction: .decrement
                )
            @unknown default:
                break
            }
        }
        .accessibilityAction(named: Text(LivelineStrings.controlShowSummary)) {
            accessibilityIndex = nil
        }
        // Audio Graph. The representable is cheap to build; the descriptor
        // behind it is only assembled when VoiceOver asks for it.
        .livelineAudioGraph(
            content: content,
            semantics: semantics,
            configuration: configuration,
            hiddenSeries: hiddenSeries,
            activeWindow: visibleSpan,
            frozenRightEdge: viewport?.frozenEnd,
            title: accessibilityModel.label,
            summary: accessibilityModel.summary
        )
    }

    @ViewBuilder
    func scrubbableChartCanvas(
        wallTimestamp: TimeInterval,
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics,
        motion: LivelineMotionPolicy,
        snapshotElapsedTime: TimeInterval?
    ) -> some View {
        #if os(iOS)
        if configuration.zoomAndPan {
            zoomAndPanCanvas(
                wallTimestamp: wallTimestamp,
                configuration: configuration,
                semantics: semantics,
                motion: motion,
                snapshotElapsedTime: snapshotElapsedTime
            )
        } else {
            chartDrawingCanvas(
                wallTimestamp: wallTimestamp,
                configuration: configuration,
                semantics: semantics,
                motion: motion,
                snapshotElapsedTime: snapshotElapsedTime
            )
            .overlay {
                LivelineScrubInteractionView(
                    isEnabled: configuration.scrub,
                    onScrub: { location in
                        updateHover(at: location, source: .scrub, configuration: configuration)
                    },
                    onEnd: {
                        endHover(source: .scrub, configuration: configuration)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        #elseif os(tvOS)
        chartDrawingCanvas(
            wallTimestamp: wallTimestamp,
            configuration: configuration,
            semantics: semantics,
            motion: motion,
            snapshotElapsedTime: snapshotElapsedTime
        )
        .focusable(configuration.scrub)
        .focused($remoteChartHasFocus)
        .onTapGesture {
            toggleRemoteInspection(configuration: configuration)
        }
        .onMoveCommand(perform: remoteMoveHandler(configuration: configuration))
        .onExitCommand(perform: remoteExitHandler(configuration: configuration))
        .onChange(of: remoteChartHasFocus) { hasFocus in
            if !hasFocus {
                endRemoteInspection(configuration: configuration)
            }
        }
        #else
        if configuration.zoomAndPan {
            zoomAndPanCanvas(
                wallTimestamp: wallTimestamp,
                configuration: configuration,
                semantics: semantics,
                motion: motion,
                snapshotElapsedTime: snapshotElapsedTime
            )
        } else {
            chartDrawingCanvas(
                wallTimestamp: wallTimestamp,
                configuration: configuration,
                semantics: semantics,
                motion: motion,
                snapshotElapsedTime: snapshotElapsedTime
            )
            .simultaneousGesture(scrubGesture(configuration))
        }
        #endif
    }

    /// The gesture arbitration for a zoom-and-pan chart.
    ///
    /// One finger pans, a pinch zooms, and scrubbing moves behind a long press
    /// — the same division of labour as Maps and the system photo viewer, and
    /// the only one that leaves a plain drag unambiguous. Cursor hover is
    /// untouched by all of it, so on macOS and iPadOS the tooltip still follows
    /// the pointer with nothing held down.
    ///
    /// The scrub and the pan are exclusive rather than simultaneous: the long
    /// press has to survive its delay without moving, and any earlier movement
    /// hands the drag to the pan.
    #if !os(tvOS)
    @ViewBuilder
    func zoomAndPanCanvas(
        wallTimestamp: TimeInterval,
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics,
        motion: LivelineMotionPolicy,
        snapshotElapsedTime: TimeInterval?
    ) -> some View {
        let canvas = chartDrawingCanvas(
            wallTimestamp: wallTimestamp,
            configuration: configuration,
            semantics: semantics,
            motion: motion,
            snapshotElapsedTime: snapshotElapsedTime
        )
        .scrollWheelPan(isEnabled: true) { delta in
            pan(translation: delta, baseline: currentViewport(), configuration: configuration, semantics: semantics)
        }
        .magnifiableViewport(
            onChanged: { magnification, startLocation in
                let baseline = zoomBaseline ?? currentViewport()
                if zoomBaseline == nil { zoomBaseline = baseline }
                zoom(
                    magnification: magnification,
                    at: startLocation,
                    baseline: baseline,
                    configuration: configuration,
                    semantics: semantics
                )
            },
            onEnded: { zoomBaseline = nil }
        )

        if configuration.scrub {
            canvas.gesture(
                longPressScrubGesture(configuration)
                    .exclusively(before: panGesture(configuration, semantics: semantics))
            )
        } else {
            canvas.gesture(panGesture(configuration, semantics: semantics))
        }
    }

    func longPressScrubGesture(_ configuration: LivelineChartConfiguration) -> some Gesture {
        LongPressGesture(minimumDuration: 0.3, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case let .second(true, drag?) = value else { return }
                updateHover(at: drag.location, source: .scrub, configuration: configuration)
            }
            .onEnded { _ in
                endHover(source: .scrub, configuration: configuration)
            }
    }

    func panGesture(
        _ configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics
    ) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                let baseline = panBaseline ?? currentViewport()
                if panBaseline == nil { panBaseline = baseline }
                pan(
                    translation: value.translation.width,
                    baseline: baseline,
                    configuration: configuration,
                    semantics: semantics
                )
            }
            .onEnded { _ in
                panBaseline = nil
            }
    }
    #endif

    func chartDrawingCanvas(
        wallTimestamp: TimeInterval,
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics,
        motion: LivelineMotionPolicy,
        snapshotElapsedTime: TimeInterval?
    ) -> some View {
        Canvas { context, size in
            let timestamp = renderState.timestamp(
                for: wallTimestamp,
                snapshotElapsedTime: snapshotElapsedTime
            )
            LivelineRenderer.draw(
                context: &context,
                state: renderState,
                input: LivelineRenderInput(
                    content: content,
                    semantics: semantics,
                    accent: accent,
                    configuration: configuration,
                    motion: motion,
                    activeWindow: visibleSpan,
                    frozenRightEdge: viewport?.frozenEnd,
                    hiddenSeries: hiddenSeries,
                    hoverLocation: interactionSessions.activeLocation,
                    timestamp: timestamp,
                    size: size,
                    textScale: textScale,
                    isRTL: isRTL,
                    exportElapsedTime: rendersSettledFrame ? snapshotElapsedTime : nil
                )
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    // MARK: - Viewport

    /// Seconds of data on screen: the zoomed span when the reader has pinched,
    /// otherwise the selected window untouched.
    var visibleSpan: TimeInterval {
        viewport?.span ?? activeWindow
    }

    /// The viewport to apply the next gesture to. A chart that has never been
    /// zoomed or panned reports one that follows live at the selected window.
    func currentViewport() -> LivelineViewport {
        viewport ?? LivelineViewport.following(window: activeWindow)
    }

    /// The bounds gestures are resolved against, or `nil` for content with no
    /// time axis or no data to pan over.
    func viewportLimits(
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics
    ) -> LivelineViewportLimits? {
        // The live edge is where the renderer would put the right edge if it
        // were following, which is slightly ahead of the newest sample. Reading
        // it back keeps freezing the viewport from nudging the plot.
        let edge = renderState.gestureLiveEdge(
            latest: semantics.latestTime, window: visibleSpan, now: Date().timeIntervalSince1970
        )
        guard let liveEdge = edge, liveEdge.isFinite else { return nil }
        let earliest = semantics.earliestTime ?? (liveEdge - activeWindow)
        guard earliest.isFinite, earliest <= liveEdge else { return nil }
        return LivelineViewportLimits.resolve(
            window: activeWindow,
            domain: earliest...liveEdge,
            sampleCount: semantics.sampleCount,
            minimumSpan: configuration.minimumSpan,
            maximumZoomOut: configuration.maximumZoomOut
        )
    }

    /// Width of the plot itself, so a drag of half the plot moves half the
    /// visible span. Falls back to the last drawn canvas before the first frame.
    var plotWidth: CGFloat {
        guard let layout = renderState.interactionSnapshot?.layout,
              layout.chartWidth > 1
        else {
            return 0
        }
        return layout.chartWidth
    }

    func pan(
        translation: CGFloat,
        baseline: LivelineViewport,
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics
    ) {
        guard let limits = viewportLimits(configuration: configuration, semantics: semantics),
              plotWidth > 1
        else {
            return
        }
        let delta = LivelineViewport.panTimeDelta(
            translation: translation,
            plotWidth: plotWidth,
            span: baseline.span,
            isRTL: isRTL
        )
        viewport = baseline.panned(by: delta, limits: limits)
    }

    func zoom(
        magnification: CGFloat,
        at startLocation: CGPoint,
        baseline: LivelineViewport,
        configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics
    ) {
        guard let limits = viewportLimits(configuration: configuration, semantics: semantics) else { return }
        viewport = baseline.zoomed(
            by: Double(magnification),
            anchorFraction: anchorFraction(at: startLocation),
            limits: limits
        )
    }

    /// Where a gesture centroid sits across the visible range in time order.
    /// The layout already mirrors right-to-left coordinates, so `0` is the
    /// oldest visible moment in either reading direction.
    func anchorFraction(at location: CGPoint) -> Double {
        guard let layout = renderState.interactionSnapshot?.layout else { return 0.5 }
        let span = layout.rightEdge - layout.leftEdge
        guard span > 0 else { return 0.5 }
        return (layout.time(for: location.x) - layout.leftEdge) / span
    }

    func jumpToLive(configuration: LivelineChartConfiguration, semantics: LivelineChartSemantics) {
        let limits = viewportLimits(configuration: configuration, semantics: semantics)
        let live = limits.map { currentViewport().followingLive(limits: $0) }
        resetViewport()
        viewport = live
    }

    /// Drops any zoom or pan and the gesture baselines they were measured
    /// from, returning the chart to its window at the live edge.
    func resetViewport() {
        viewport = nil
        zoomBaseline = nil
        panBaseline = nil
    }

    /// True once panning has left the live edge — the only time the "Live"
    /// control is offered.
    var isViewportFrozen: Bool {
        viewport.map { !$0.isFollowingLive } ?? false
    }

    func accessibilityValue(_ model: LivelineChartAccessibilityModel) -> String {
        let value = model.value(at: accessibilityIndex)
        guard isViewportFrozen else { return value }
        return "\(value). \(LivelineStrings.accessibilityViewportFrozen)"
    }

    /// Canvas text is drawn, not laid out by SwiftUI, so Dynamic Type has to be
    /// resolved here and handed to the renderer explicitly.
    var textScale: LivelineTextScale {
        LivelineTextScale.resolve(dynamicTypeSize)
    }

    /// SwiftUI mirrors the chrome around the chart in an RTL locale but leaves
    /// Canvas coordinates alone, so the reading direction has to be handed to
    /// the renderer explicitly and mirrored there.
    ///
    /// Pointer and scrub locations stay in physical Canvas coordinates and are
    /// converted through the same mirrored `LivelineLayout`, so hit testing
    /// keeps selecting the datum under the finger.
    var isRTL: Bool {
        layoutDirection == .rightToLeft
    }

    /// Every consumer of the theme — palette, renderer, interaction snapshot,
    /// accessibility, audio graph — reads it from here, so `.automatic` is
    /// resolved once against the environment and never travels further.
    var effectiveConfiguration: LivelineChartConfiguration {
        var configuration = baseConfiguration
        configuration.theme = baseConfiguration.theme.resolved(colorScheme: colorScheme)
        configuration.lineMode = lineMode
        if let chartStyleOverride {
            configuration.style = chartStyleOverride.normalizedForRendering()
        }
        return configuration.respectingReducedMotion(accessibilityReduceMotion)
    }

    func valueColor(configuration: LivelineChartConfiguration, momentum: LivelineMomentum) -> Color {
        guard configuration.valueMomentumColor else {
            return configuration.theme == .dark ? Color.white.opacity(0.85) : Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255)
        }

        switch momentum {
        case .up:
            return LivelineRGBA.rise.color
        case .down:
            return LivelineRGBA.fall.color
        case .flat:
            return configuration.theme == .dark ? Color.white.opacity(0.85) : Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255)
        }
    }

    func resolvedLeftPadding(_ configuration: LivelineChartConfiguration) -> CGFloat {
        configuration.padding.left ?? 12
    }

    func hasControls(_ configuration: LivelineChartConfiguration) -> Bool {
        !configuration.windows.isEmpty
            || shouldShowModeControls(configuration)
            || shouldShowSeriesControls(configuration)
            || shouldShowLiveControl(configuration)
    }

    /// The "Live" chip only exists while the chart is not following live, so a
    /// chart that has never been panned keeps exactly the chrome it had before.
    func shouldShowLiveControl(_ configuration: LivelineChartConfiguration) -> Bool {
        configuration.zoomAndPan && isViewportFrozen
    }

    /// Returns a panned chart to the newest data, reusing the window picker's
    /// chip chrome so it reads as one control row.
    @ViewBuilder
    func liveControl(
        _ configuration: LivelineChartConfiguration,
        semantics: LivelineChartSemantics
    ) -> some View {
        if shouldShowLiveControl(configuration) {
            Button {
                jumpToLive(configuration: configuration, semantics: semantics)
            } label: {
                Text(LivelineStrings.controlLive)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, configuration.windowStyle == .text ? 6 : 10)
                    .frame(
                        minWidth: resolvedControlHitDimension,
                        minHeight: resolvedControlHitDimension
                    )
                    .foregroundColor(activeControlColor(configuration))
                    .background(controlBackground(active: true, configuration: configuration))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("liveline-live")
            .accessibilityLabel(Text(LivelineStrings.controlLive))
            .accessibilityHint(Text(LivelineStrings.controlLiveHint))
            .modifier(controlGroup(configuration))
        }
    }

    func shouldShowModeControls(_ configuration: LivelineChartConfiguration) -> Bool {
        if case .candle = content {
            return configuration.showsModeControls
        }
        return false
    }

    func shouldShowSeriesControls(_ configuration: LivelineChartConfiguration) -> Bool {
        guard configuration.showsSeriesControls else { return false }
        if case let .series(series) = content {
            return series.count > 1
        }
        return false
    }

    @ViewBuilder
    func windowControls(_ configuration: LivelineChartConfiguration) -> some View {
        if !configuration.windows.isEmpty {
            HStack(spacing: configuration.windowStyle == .text ? 4 : 2) {
                ForEach(configuration.windows) { option in
                    let active = activeWindow == option.seconds
                    Button {
                        // Reselecting the same window won't trigger activeWindow's onChange.
                        if active && configuration.zoomAndPan {
                            resetViewport()
                        }
                        activeWindow = option.seconds
                        configuration.onWindowChange?(option.seconds)
                    } label: {
                        Text(option.label)
                            .font(.caption.weight(active ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, configuration.windowStyle == .text ? 6 : 10)
                            .frame(
                                minWidth: resolvedControlHitDimension,
                                minHeight: resolvedControlHitDimension
                            )
                            .foregroundColor(active ? activeControlColor(configuration) : inactiveControlColor(configuration))
                            .background(controlBackground(active: active, configuration: configuration))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("liveline-window-\(option.label)")
                    .accessibilityLabel(Text(option.label))
                    .accessibilityValue(Text(active ? LivelineStrings.controlSelected : LivelineStrings.controlNotSelected))
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .modifier(controlGroup(configuration))
        }
    }

    @ViewBuilder
    func modeControls(_ configuration: LivelineChartConfiguration) -> some View {
        if shouldShowModeControls(configuration) {
            HStack(spacing: configuration.windowStyle == .text ? 4 : 2) {
                modeButton(mode: .line, active: lineMode, configuration: configuration)
                modeButton(mode: .candle, active: !lineMode, configuration: configuration)
            }
            .modifier(controlGroup(configuration))
        }
    }

    func modeButton(mode: LivelineChartMode, active: Bool, configuration: LivelineChartConfiguration) -> some View {
        Button {
            lineMode = mode == .line
            configuration.onModeChange?(mode)
        } label: {
            LivelineModeIcon(mode: mode, active: active, color: active ? activeControlColor(configuration) : inactiveControlColor(configuration))
                .frame(width: 16, height: 16)
                .frame(
                    minWidth: resolvedControlHitDimension,
                    minHeight: resolvedControlHitDimension
                )
                .background(controlBackground(active: active, configuration: configuration))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(mode == .line ? "liveline-mode-line" : "liveline-mode-candle")
        .accessibilityLabel(mode == .line ? LivelineStrings.controlModeLine : LivelineStrings.controlModeCandle)
        .accessibilityValue(active ? LivelineStrings.controlSelected : LivelineStrings.controlNotSelected)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder
    func seriesControls(_ configuration: LivelineChartConfiguration) -> some View {
        if configuration.showsSeriesControls,
           case let .series(series) = content,
           series.count > 1 {
            let hidden = hiddenSeries
            let toggleableIDs = LivelineSelectionReconciler.toggleableSeriesIDs(
                hidden: hidden,
                availableIDs: series.map(\.id)
            )
            HStack(spacing: configuration.windowStyle == .text ? 4 : 2) {
                ForEach(series) { entry in
                    let visible = !hidden.contains(entry.id)
                    let canToggle = toggleableIDs.contains(entry.id)
                    Button {
                        toggleSeries(entry.id, series: series, configuration: configuration)
                    } label: {
                        HStack(spacing: configuration.seriesToggleCompact ? 0 : 4) {
                            Circle()
                                .fill(visible ? entry.color : Color.clear)
                                .overlay {
                                    Circle().stroke(entry.color, lineWidth: 2)
                                }
                                .frame(width: configuration.seriesToggleCompact ? 10 : 8, height: configuration.seriesToggleCompact ? 10 : 8)
                            if !configuration.seriesToggleCompact {
                                Text(entry.label ?? entry.id)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        }
                        .padding(.horizontal, seriesButtonHorizontalPadding(configuration))
                        .frame(
                            minWidth: resolvedControlHitDimension,
                            minHeight: resolvedControlHitDimension
                        )
                        .foregroundColor(visible ? activeControlColor(configuration) : inactiveControlColor(configuration))
                        .background(controlBackground(active: visible, configuration: configuration))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canToggle)
                    .accessibilityIdentifier("liveline-series-\(entry.id)")
                    .accessibilityLabel(Text(entry.label ?? entry.id))
                    .accessibilityValue(Text(
                        visible
                            ? (canToggle ? LivelineStrings.controlSeriesVisible : LivelineStrings.controlSeriesVisibleRequired)
                            : LivelineStrings.controlSeriesHidden
                    ))
                    .accessibilityHint(Text(
                        canToggle
                            ? (visible ? LivelineStrings.controlSeriesHintHide : LivelineStrings.controlSeriesHintShow)
                            : LivelineStrings.controlSeriesHintLocked
                    ))
                    .accessibilityAddTraits(visible ? .isSelected : [])
                }
            }
            .modifier(controlGroup(configuration))
        }
    }

    func toggleSeries(_ id: String, series: [LivelineSeries], configuration: LivelineChartConfiguration) {
        guard let selection = LivelineSelectionReconciler.toggledSeries(
            id,
            hidden: hiddenSeries,
            availableIDs: series.map(\.id)
        ) else { return }
        hiddenSeries = selection.hidden
        configuration.onSeriesToggle?(id, selection.isVisible)
    }

    func activeControlColor(_ configuration: LivelineChartConfiguration) -> Color {
        configuration.theme == .dark ? Color.white.opacity(0.94) : Color.black.opacity(0.86)
    }

    func inactiveControlColor(_ configuration: LivelineChartConfiguration) -> Color {
        configuration.theme == .dark ? Color.white.opacity(0.66) : Color.black.opacity(0.62)
    }

    func groupBackground(_ configuration: LivelineChartConfiguration) -> Color {
        switch configuration.windowStyle {
        case .text:
            return .clear
        case .default, .rounded:
            return configuration.theme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
        }
    }

    func controlBackground(active: Bool, configuration: LivelineChartConfiguration) -> some View {
        Group {
            if configuration.windowStyle == .text {
                Color.clear
            } else {
                if active {
                    configuration.theme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.11)
                } else {
                    configuration.theme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.025)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: configuration.windowStyle == .rounded ? 999 : 4, style: .continuous))
        .padding(.vertical, LivelineControlMetrics.chipVerticalInset)
    }

    func controlGroup(_ configuration: LivelineChartConfiguration) -> LivelineControlGroupModifier {
        LivelineControlGroupModifier(
            padding: controlGroupPadding(configuration),
            background: groupBackground(configuration),
            cornerRadius: controlGroupCornerRadius(configuration)
        )
    }

    func controlGroupPadding(_ configuration: LivelineChartConfiguration) -> CGFloat {
        switch configuration.windowStyle {
        case .text:
            return 0
        case .rounded:
            return 3
        case .default:
            return 2
        }
    }

    func controlGroupCornerRadius(_ configuration: LivelineChartConfiguration) -> CGFloat {
        configuration.windowStyle == .rounded ? 999 : 6
    }

    func controlRowHeight(_ configuration: LivelineChartConfiguration) -> CGFloat {
        let buttonHeight = hasControls(configuration) ? resolvedControlHitDimension : 0
        return buttonHeight + controlGroupPadding(configuration) * 2
    }

    var resolvedControlHitDimension: CGFloat {
        max(LivelineControlMetrics.minimumHitDimension, scaledControlHitDimension)
    }

    func seriesButtonHorizontalPadding(_ configuration: LivelineChartConfiguration) -> CGFloat {
        if configuration.windowStyle == .text {
            return configuration.seriesToggleCompact ? 4 : 6
        }
        return configuration.seriesToggleCompact ? 7 : 8
    }

    #if !os(tvOS)
    func scrubGesture(_ configuration: LivelineChartConfiguration) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard configuration.scrub else { return }
                updateHover(at: value.location, source: .scrub, configuration: configuration)
            }
            .onEnded { _ in
                endHover(source: .scrub, configuration: configuration)
            }
    }
    #endif

    func updateHover(
        at location: CGPoint,
        source: LivelineInteractionSource,
        configuration: LivelineChartConfiguration
    ) {
        interactionSessions.update(location, source: source)
        reportHover(
            resolvedHover(at: location, configuration: configuration),
            configuration: configuration
        )
    }

    func resolvedHover(
        at location: CGPoint,
        configuration: LivelineChartConfiguration
    ) -> LivelineHoverPoint? {
        if let hover = LivelineHoverResolver.resolve(
            location: location,
            snapshot: renderState.interactionSnapshot
        ) {
            return hover
        }

        // Idle snapshots omit formatted targets. A targeted snapshot can also
        // be stale when the pointer moved since the last rendered frame.
        guard let currentSnapshot = renderState.interactionSnapshot,
              currentSnapshot.needsTargets(at: location),
              let snapshot = targetedInteractionSnapshot(
                configuration: configuration,
                targetLocation: location
              )
        else {
            return nil
        }
        renderState.interactionSnapshot = snapshot
        return LivelineHoverResolver.resolve(location: location, snapshot: snapshot)
    }

    func targetedInteractionSnapshot(
        configuration: LivelineChartConfiguration,
        targetLocation: CGPoint?
    ) -> LivelineInteractionSnapshot? {
        guard let current = renderState.interactionSnapshot,
              current.isEnabled else {
            return nil
        }
        let prepared = LivelineChartPreparer.prepare(
            for: content,
            hiddenSeries: hiddenSeries,
            leftEdge: current.layout.leftEdge,
            rightEdge: current.layout.rightEdge,
            config: configuration,
            includesLiveValue: renderState.includesLiveValue,
            state: renderState
        )
        return LivelineInteractionBuilder.snapshot(
            content: content,
            prepared: prepared,
            layout: current.layout,
            palette: renderState.palette(
                accent: accent,
                mode: configuration.theme,
                lineWidth: configuration.lineWidth
            ),
            configuration: configuration,
            hiddenSeries: hiddenSeries,
            behavior: current.behavior,
            targetLocation: targetLocation,
            textScale: textScale,
            displayScale: displayScale,
            state: renderState
        )
    }

    func reportHover(_ hover: LivelineHoverPoint?, configuration: LivelineChartConfiguration) {
        guard hover != lastReportedHover else { return }
        lastReportedHover = hover
        configuration.onHover?(hover)
    }

    func endHover(
        source: LivelineInteractionSource,
        configuration: LivelineChartConfiguration
    ) {
        let previousLocation = interactionSessions.activeLocation
        if let fallback = interactionSessions.end(source) {
            reportHover(
                resolvedHover(at: fallback, configuration: configuration),
                configuration: configuration
            )
            return
        }
        guard previousLocation != nil || lastReportedHover != nil else { return }
        let hadHover = lastReportedHover != nil
        lastReportedHover = nil
        if hadHover {
            configuration.onHover?(nil)
        }
    }

    func endAllHover(
        configuration: LivelineChartConfiguration,
        forceNotification: Bool = false
    ) {
        interactionSessions.clear()
        let hadHover = lastReportedHover != nil
        lastReportedHover = nil
        if hadHover || forceNotification {
            configuration.onHover?(nil)
        }
    }

    #if os(tvOS)
    func remoteMoveHandler(
        configuration: LivelineChartConfiguration
    ) -> ((MoveCommandDirection) -> Void)? {
        guard remoteInspectionActive else { return nil }
        return { direction in
            moveRemoteSelection(direction, configuration: configuration)
        }
    }

    func remoteExitHandler(
        configuration: LivelineChartConfiguration
    ) -> (() -> Void)? {
        guard remoteInspectionActive else { return nil }
        return {
            endRemoteInspection(configuration: configuration)
        }
    }

    func toggleRemoteInspection(configuration: LivelineChartConfiguration) {
        guard configuration.scrub else { return }
        if remoteInspectionActive {
            endRemoteInspection(configuration: configuration)
            return
        }

        guard let snapshot = targetedInteractionSnapshot(
            configuration: configuration,
            targetLocation: nil
        ),
        !snapshot.targets.isEmpty else {
            return
        }

        remoteInspectionActive = true
        selectRemoteTarget(
            snapshot.targets.count - 1,
            snapshot: snapshot,
            configuration: configuration
        )
    }

    func moveRemoteSelection(
        _ direction: MoveCommandDirection,
        configuration: LivelineChartConfiguration
    ) {
        guard configuration.scrub, remoteInspectionActive else {
            return
        }

        // A remote swipe moves the selection the way the data runs: rightwards
        // steps forward in time in LTR, leftwards in RTL.
        let step: LivelineRemoteSelectionStep
        switch direction {
        case .left:
            step = isRTL ? .forward : .backward
        case .right:
            step = isRTL ? .backward : .forward
        case .up, .down:
            endRemoteInspection(configuration: configuration)
            return
        @unknown default:
            return
        }

        guard let snapshot = targetedInteractionSnapshot(
            configuration: configuration,
            targetLocation: nil
        ),
        !snapshot.targets.isEmpty else {
            endRemoteInspection(configuration: configuration)
            return
        }

        guard let nextIndex = LivelineRemoteSelectionPolicy.nextIndex(
            current: remoteScrubIndex,
            targetCount: snapshot.targets.count,
            step: step
        ) else {
            return
        }
        selectRemoteTarget(
            nextIndex,
            snapshot: snapshot,
            configuration: configuration
        )
    }

    func selectRemoteTarget(
        _ index: Int,
        snapshot: LivelineInteractionSnapshot,
        configuration: LivelineChartConfiguration
    ) {
        guard snapshot.targets.indices.contains(index) else { return }
        remoteScrubIndex = index
        renderState.interactionSnapshot = snapshot
        let selection = snapshot.targets[index].selection
        interactionSessions.update(selection.anchor, source: .scrub)
        reportHover(selection.hover, configuration: configuration)
    }

    func endRemoteInspection(configuration: LivelineChartConfiguration) {
        remoteInspectionActive = false
        remoteScrubIndex = nil
        endHover(source: .scrub, configuration: configuration)
    }
    #endif
}

/// Draws the box around a row of chips. Clipping the row to the box instead
/// would also cut the chips' tap area.
struct LivelineControlGroupModifier: ViewModifier {
    let padding: CGFloat
    let background: Color
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(background)
                    .padding(.vertical, LivelineControlMetrics.chipVerticalInset)
            )
    }
}
