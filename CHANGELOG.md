# Changelog

## Unreleased

- Set `configuration.motion.pausesWhenSettled = true` to let charts stop
  redrawing while the data, viewport and animations are still.
- Histograms of nearly constant samples with a spike no longer crash the app.
- Histograms count a decimal sample on a bin edge, such as 0.3, in the bin that
  starts there, instead of showing a false spike beside an empty bar.
- Scrubbing a candle chart formats at most two nearby tooltips. Histogram
  tooltips reuse the chart’s bins until the samples or binning rule change.
- Renko and point-and-figure charts use any positive finite `brickSize` or
  `boxSize` as given, instead of limiting it to 0.000001–10,000. Decimal box
  sizes no longer lose a column's top box, and tiny price moves fill the plot.
- Large ECDF, ternary, market depth, Renko, and parallel coordinates charts
  respond faster to hovering and scrubbing by formatting only the selected tooltip.
- Time reference bands draw at full width in right-to-left layouts, instead of
  shrinking to a hairline or disappearing at the edge of the window.
- VoiceOver's Audio Graph reads only the samples in the window, so charts with a
  long history, stacked bars and areas above all, take less work to describe.
- Stacked areas with `baseline: .centered` sit in the middle of the plot and fill
  its height, instead of leaving a gap on one side. Their `onHover` position is
  now the top of the stack; its value is still the stack total.
- `LivelineDataStream` publishes one trimmed snapshot per finite sample, including
  repeats, without first publishing an oversized buffer. `consume(_:)` still
  processes one sample at a time. With a Swift 6 compiler, `consumeBatched(_:)`
  lets `Sendable` feeds group waiting samples and skip unchanged snapshots.
- Panning back with `zoomAndPan` fits the value axis to the samples in view, plus
  any `referenceLine`. The off-screen live value no longer flattens older data or
  moves the scale; it counts again once the live edge is back in view.
- Calendar heatmaps draw and respond to hover much faster. The chart works out
  its days once, instead of again on every frame.
- Lines, multi-series lines, steps, range bands and stacked areas start at the
  edge of the plot however far apart their samples are, instead of at the first
  sample in view. The value axis fits what they show there, and tooltips select
  only samples inside the plot.
- `liveline-render --chart timeline` spends less time preparing each frame of
  timelines with thousands of values.
- Timeline items keep their color when older ones leave the window.
- Donut and funnel legends list only the categories the chart draws, so each row
  matches the color of its slice or stage. A category at zero no longer has a row
  or shifts the colors after it.
- With VoiceOver or Switch Control on, charts format spoken entries as you
  visit them. Custom formatters run on first inspection of each entry, and
  returning to it reuses its wording until the accessibility model changes.
- Sankey diagrams with many nodes in a column shrink the gaps between them so
  every node stays inside the plot, instead of overflowing it.
- Scrubbing a right-to-left candle chart with `fadeEffects` on dims the newer
  candles, as line mode does, instead of the older ones.
- Tooltips and `onHover` on bars, scatter, candles and other separate marks select
  only marks inside the plot, instead of one hidden just before its left edge.
- Tooltips on multi-series charts select the nearest sample of any visible series,
  so a first series that stalls or reports rarely no longer holds them back.

## 0.9.0 - 2026-12-22

- Panning back in time keeps the live price out of the past: the line follows
  its own samples to the edge, and the live dot, pulse and badge wait until the
  live edge is in view again. Scrubbing keeps its guide up to that edge.
- Values spanning less than 0.001, such as low-priced tokens, use the full plot
  height instead of a flat line at the bottom.
- Grid lines and labels reach the top of tall charts and charts whose live value
  keeps climbing.
- Histograms label their count axis in plain numbers and announce "11 values" to
  VoiceOver, instead of giving counts the unit of the samples. ECDF charts
  announce their sample count too.
- Calendar heatmaps keep every day in time zones whose clocks change at midnight,
  such as Cairo, Beirut, Santiago and Havana. A chart starting on that day drew
  every later day empty.
- Chart style values (`LivelineBarStyle`, `LivelineGaugeStyle`, and the other
  family styles), `LivelineBulletRange`, and `LivelineChartAppearance` are now
  `Sendable`, so Swift 6 apps can declare them as `static let` constants without
  concurrency errors.
- Charts now follow the system appearance by default: every configuration
  initializer defaults to `theme: .automatic`. Pass `.light` or `.dark` to pin
  a theme. Image export still renders `.automatic` dark unless given a
  `colorScheme`.
- `ecdf:` and `stripPlot:` default to the same fixed blue as other chart
  families, so pinned themes no longer shift with the system appearance.
- A full-year calendar heatmap keeps readable day cells on phones: the gap
  shrinks to at most a third of each cell when the span is narrow, so a 320 pt
  wide year draws 3.8 pt days instead of 2.1 pt. Roomy layouts, short spans and
  a zero gap render as before.
- Gauges ease between readings with the same motion as the other charts, and
  respect Reduce Motion.
- Small decimal grid steps are kept. `formatting.timeAxisTimeZone` lines time ticks up
  with a local clock; leaving it unset keeps UTC boundaries.

## 0.8.0 - 2026-12-17

- Adds `LivelineChart(data:)` and Date/Double key paths for app records.
- Publishes a single bounded update per stream batch and reuses chart preparation,
  distribution fingerprints and rank domains across unchanged frames.
- Fixes decimal price grids, OHLC revisions, RTL distribution and market labels,
  clipped Gantt progress and dependencies, sparse rank inspection, empty audio
  graphs and the animation phase of still exports.

- Fixes narrow numeric-domain positioning, tiny proportional chart values,
  contour interpolation, extreme density bandwidth and financial domains,
  Point-and-Figure integer overflow, and duplicate-ID series visibility.

- Adds empirical cumulative distribution (`ecdf:`) and strip plot (`stripPlot:`)
  families with typed styles, exact tied cumulative steps, deterministic sample
  jitter, numeric axes, shared hover geometry, localized VoiceOver and Audio Graph.
- Adds two deterministic Storybook scenarios, reaching 94 scenarios and 49 chart
  kinds, with reviewed standard and light-mode Dither captures.

- Adds 21 native chart families: violin, ridgeline, calendar heatmap, Gantt,
  chord, parallel coordinates, hexbin, bump, horizon, Marimekko, polar area,
  network, contour, ternary, waffle, volume profile, Renko, Heikin-Ashi,
  market depth, synchronized OHLC with volume, and point-and-figure.
- Gives every new family typed models and styles, deterministic rendering,
  direct tooltip targets, VoiceOver inspection, localized Audio Graph data,
  standard and Dither treatments, and unsafe-input normalization.
- Expands Storybook from 71 to 92 deterministic scenarios and adds a complete
  advanced-chart screenshot set, chart-selection guide, quality standard, and
  repeatable advanced-chart verification gate.
- Adds transform recurrence, accessibility, audio, interaction, standard and
  Dither render, edge-case, strict-concurrency, and release benchmark coverage.
- Refines continuous chart geometry with bounded curves, stitched contour
  isolines, seamless scalar fills, rounded joins, and plot-edge clipping while
  preserving intentional corners in discrete financial and rank encodings.
- Corrects Marimekko gap budgeting and reveal stability, separates axis and
  direct-label gutters, and distributes colliding endpoint labels without
  moving their data marks.
- Adds a 92-scenario screenshot integrity gate, reusable review-board tooling,
  settled visual baselines, a five-gate pixel-quality rubric, and a complete
  48-family audit record.

## 0.7.0 - 2026-08-09

- Improves chart legibility with higher-contrast grid, reference, and time-axis
  labels in both color schemes, plus canvas text that scales to 1.8× at the
  largest accessibility sizes.
- Bundles Spanish translations for chart names, values, controls, empty states,
  VoiceOver summaries, and Audio Graph terminology.
- Reworks the demo into an adaptive native dashboard: automatic system theming,
  an iPad multi-column layout, semantic Dynamic Type, one-time interaction
  guidance, and a quieter chart showcase.
- Turns Storybook into a practical chart workbench with search, family filters,
  responsive cards, static navigation previews, contextual gesture help, and
  selectable SwiftUI examples with copy and share actions.
- Adds a custom Liveline demo app icon and stronger UI regression coverage for
  Storybook discovery and navigation.
- Splits the largest chart and extended-renderer implementations by runtime,
  statistical, and hierarchy responsibilities while preserving the public API.
- Keeps the macOS scroll-wheel monitor clean under complete Swift concurrency
  checking with Xcode 26 while retaining deterministic monitor cleanup.
- Adds a reproducible Remotion 4.0.507 project and a 26-second 1080p release
  film built from authentic native chart frames and final app screenshots.
- Expands the README gallery to all 27 chart families, refreshes all 71 native
  visual baselines, and hardens baseline replacement against macOS provenance
  metadata while retaining strict scenario-scoped parity thresholds.

## 0.6.1 - 2026-08-09

- Restores Xcode 15.4 compatibility for histogram bin construction by avoiding
  a compiler type-check timeout without changing histogram behavior.
- Fixes the remaining DocC warnings-as-errors failures for viewport APIs.
- Stabilizes Storybook scroll-state detection and its cross-version UI
  regression coverage.
- Adds a fail-closed, read-only release readiness check that requires the exact
  remote `main` commit to have completed CI successfully before tagging.

## 0.6.0 - 2026-08-03

- Performance: sorted-input fast-path normalization, min/max-per-column line
  decimation, prepared-chart and waterfall caching, palette memoization,
  allocation-free `bucketWidth`, cached axis-label widths and legend gutter,
  hover-snapshot narrowing for all chart kinds, and accessibility-model
  memoization.
- Accessibility: VoiceOver Audio Graph support (`AXChartDescriptor`) for every
  chart kind, and Dynamic Type scaling for all canvas-drawn text.
- Internationalization: all user-facing strings localized via a stable-key
  string layer; locale-aware `localizedValue`/`localizedTime` formatters.
- Theming: new `LivelineThemeMode.automatic` follows the system color scheme.
- Six new chart kinds: histogram (auto binning), streamgraph (centered stacked
  areas), bullet, treemap (squarified with group headers), sunburst, and
  sankey — each wired through rendering, hover, accessibility, and RTL.
- New features: public image export (`LivelineChartImageExporter`), multiple
  reference lines and shaded bands, standalone `LivelineLegend`,
  `LivelineDataStream` streaming buffer, and opt-in pinch-zoom/pan with
  auto-follow-live.
- Right-to-left layout mirroring via an explicit coordinate transform.
- Fixes window changes snapping the x-axis: the drawn span now eases through
  `displayWindow` smoothing with a half-pixel convergence snap.
- Lowers the deployment floor to iOS 15 / macOS 12 / watchOS 8 (tvOS stays 16)
  with availability gates on `ImageRenderer`-backed export, the legend's
  `Layout` wrap, and continuous hover.

## 0.5.0 - 2026-07-29

- Adds accessible chart summaries and adjustable value inspection, improves
  Dynamic Type sizing and control hit targets, and strengthens labels and
  traits throughout the demo.
- Adds focus-based tvOS chart inspection with deterministic remote navigation.
- Keeps pointer hover and drag-scrub sessions independent so one input path
  cannot clear a selection still owned by the other.
- Hardens chart geometry, rendering, and export option validation, including
  full-ring donut hit testing and frame-accurate MP4 durations.
- Expands package, renderer, accessibility, runtime, and core regression
  coverage, plus iOS demo UI tests on both iOS 17.5 and the current SDK.
- Extends CI validation across all declared Apple platforms and Storybook
  scenario overrides.

## 0.4.0 - 2026-07-26

- Adds an opt-in `showsTooltipOnHover` interaction setting that shows the chart
  tooltip when a cursor rests over the chart, with no press or drag. It is off
  by default, so touch-first charts keep their existing press-to-inspect
  behavior.
- Honors the setting on macOS, on iPadOS with a trackpad, mouse, or Apple Pencil
  hover, and on visionOS; tvOS and watchOS have no cursor and are unaffected.
- Gates the marker, guide, and tooltip on either input path rather than on
  `scrub` alone, so a chart can be hover-only with `scrub` disabled.
- Preserves the pre-hover `LivelineChartInteraction` initializer signature, so
  the public API check reports no breaking changes.

## 0.3.1 - 2026-07-25

- Fixes gesture arbitration for vertically stacked LiveLine charts so vertical
  drags that begin on chart content scroll the containing view smoothly, while
  intentional horizontal drags remain locked to accurate scrubbing.
- Adds unit coverage for direction boundaries, ties, stable intent, and
  idempotent cancellation cleanup, plus five iOS Simulator UI scenarios
  covering vertical and horizontal jitter and scrubbing in both directions.

## 0.3.0 - 2026-07-12

- Adds a universal, configurable ordered-dither chart style with gradient,
  dotted, hatched, and solid variants; coloured bloom; animated sparkles; and
  automatic Reduce Motion support across all chart renderers.
- Adds a hierarchy-wide style override and a configurable 1–120 FPS animation
  limit, with a dashboard-friendly 30 FPS default.
- Adds structured, hit-tested tooltips for all twenty-one chart kinds and fixes
  candlestick and candle-line tooltip geometry.
- Reduces warm dither-frame and active-tooltip work through cached Bayer
  geometry, preselected sparkle candidates, and targeted interaction snapshots.
- Adds an opt-in release benchmark, performance methodology, an interactive
  Storybook style switch, and reproducible dither showcase media.

## 0.2.1 - 2026-07-12

- Refactors the renderer and chart runtime, strengthens input normalization and
  regression coverage, and preserves the existing public API surface.
- Refreshes release and visual-parity documentation and moves maintainer-only
  guidance out of the package README.

## 0.2.0 - 2026-07-10

- Adds customizable time-based bar, range-band, and scatter charts with six deterministic Storybook variants.
- Adds step, lollipop, bubble, box-plot, and waterfall charts with typed customization, normalization tests, and ten deterministic Storybook variants.
- Adds error-bar, dumbbell, stacked-bar, stacked-area, timeline, heatmap, radar, donut, gauge, and funnel charts with typed customization and twenty deterministic Storybook variants.
- Adds intrinsic reveal animation to all eighteen additional chart renderers: paths trace their data, marks grow from semantic baselines, and radial charts sweep their actual angles without showcase-level masks.
- Honors the system Reduce Motion setting by completing renderer reveals immediately and suppressing pulse, particle, and shake effects.
- Centers radial, categorical, loading, and empty renderers with content-aware axis gutters; controlled charts now size their Canvas to the remaining viewport, and gauges use sweep-aware geometry with refined ticks and target pins.
- Prevents candlestick value-axis labels from being clipped after the centering changes.
- Keeps strict upstream visual parity checks for structurally comparable scenarios while documenting control-layout exclusions introduced by the centering fix.
- Improves single-range rendering, formatter-aware grid labels, and empty-state contrast following visual edge-case review.
- Adds Swift Package Index metadata for public DocC hosting.
- Bundles an empty privacy manifest with the Swift package target.
- Preserves the previous public `LivelineChartConfiguration` initializer for source compatibility.
- Adds CI checks for public API compatibility and declared Apple platform builds.
- Fixes platform-specific compile issues across the declared Apple targets.

## 0.1.2 - 2026-07-07

- Adds candle line-mode morphing with staged OHLC collapse, line density ramping, close-price dash crossfade, and smoother live-candle transitions.
- Refreshes deterministic Storybook captures and visual parity artifacts; the accepted diff gate remains `--fail-changed-pct 5 --fail-rms 12`.
- Adds release, optimized package, and macOS package build checks to CI and the release checklist.
- Updates release documentation so tagging and GitHub releases do not imply a repository visibility change.

## 0.1.1 - 2026-07-07

- Documents the SwiftPM release tag and private repository install path.

## 0.1.0 - 2026-07-06

- Initial native SwiftUI Liveline package with line, candlestick, multi-series, Storybook, demo, and visual parity tooling.
