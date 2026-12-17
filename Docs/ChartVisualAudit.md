# Chart visual audit

This is the catalog-level record for the pixel-quality review completed against
the deterministic iPhone 17 Pro baseline. The authoritative scenario inventory
remains `storybook-scenarios.json`; this document records the human visual pass
and the renderer-level conclusions.

The completed baseline record below covers the original 92 scenarios. The new
ECDF (`ecdf-basic`) and strip plot (`strip-plot-basic`) extend the manifest to 94;
their candidate visual review is recorded in the dated follow-up below.

## Defects found and corrected

| Surface | Defect | Correction | Proof |
| --- | --- | --- | --- |
| Marimekko | Spacing was charged at the outer edges and reveal changed each segment's proportions. | Budget only internal column/segment gaps, absorb floating remainder at the final edge, and clip settled geometry during reveal. | Exact bounds, gap, ratio, and interaction-anchor tests plus `marimekko-basic`. |
| Contour | Coarse per-cell line fragments produced angular isolines and translucent checkerboard seams. | Bicubic bounded sampling, marching-squares stitching, closed-path smoothing, grouped opaque-composited fills, rounded joins, and plot clipping. | Dense/closed/in-bounds geometry tests plus `contour-basic`. |
| Horizon | Folded continuous bands used hard linear corners that were difficult to track. | Monotone band paths with rounded baseline edges and plot clipping. Flat fold plateaus remain intentional. | `horizon-basic` at 100% and 200%. |
| Range and stacked area | Continuous upper/lower boundaries exposed faceted diagonals. | Reuse bounded monotone splines for both fills and outlines. | Both range and all three stacked-area scenarios. |
| Violin and ridgeline | Density outlines exposed polygon corners. | Smooth the closed violin hull and use monotone ridge tops with round caps/joins. | `violin-basic` and `ridgeline-basic`. |
| Multi-series labels | A direct series label could share the value-axis gutter and collide with `$100.00`. | Reserve independent data-label and axis-label gutters. | Dark, light, compact, and two-series scenarios. |
| Bump and direct labels | Equal or near-equal endpoints could overlap. | Ordered constrained label distribution with a 13-point preferred gap and leader lines when moved. | `bump-basic` and direct-label geometry tests. |

## Intentional geometry preserved

The review did not smooth step transitions, bump-chart rank segments, candles,
waterfalls, market-depth curves, Renko bricks, point-and-figure symbols,
Marimekko rectangles, waffle cells, or categorical radar/parallel-coordinate
segments. Their corners carry meaning. Visual polish must not rewrite data.

## Catalog result

“Pass” means the family was reviewed in the complete contact-sheet sweep and in
its raw full-resolution screenshots. Families touched by shared renderer changes
were recaptured and reinspected separately.

| Family | Scenarios reviewed | Result |
| --- | --- | --- |
| Line | `line-basic-dark`, `line-basic-light`, `line-no-grid-no-fill`, `line-minimal-badge`, `line-no-badge`, `line-momentum-up`, `line-momentum-down`, `line-exaggerated`, `line-show-value-windows`, `line-rounded-windows`, `line-text-windows`, `line-zoom-pan`, `line-reference`, `line-orderbook`, `line-degen` | Pass |
| State | `line-loading`, `line-empty`, `line-empty-controls`, `candle-loading` | Pass |
| Candles | `candle-basic`, `candle-light`, `candle-line-mode`, `candle-mode-controls`, `candle-no-live`, `candle-wide-window` | Pass |
| Multi-series | `multi-basic`, `multi-light`, `multi-compact`, `multi-two-series` | Pass |
| Bars | `bar-basic`, `bar-signed` | Pass |
| Range bands | `range-basic`, `range-center-line` | Pass |
| Scatter | `scatter-basic`, `scatter-connected` | Pass |
| Step | `step-basic`, `step-centered` | Pass |
| Lollipop | `lollipop-basic`, `lollipop-diamond` | Pass |
| Bubble | `bubble-basic`, `bubble-diameter` | Pass |
| Box plot | `boxplot-basic`, `boxplot-minimal` | Pass |
| Waterfall | `waterfall-basic`, `waterfall-no-connectors` | Pass |
| Error bar | `errorbar-basic`, `errorbar-diamond` | Pass |
| Dumbbell | `dumbbell-basic`, `dumbbell-directional` | Pass |
| Stacked bar | `stackedbar-basic`, `stackedbar-normalized` | Pass |
| Stacked area | `stackedarea-basic`, `stackedarea-normalized`, `stacked-area-stream` | Pass |
| Timeline | `timeline-basic`, `timeline-compact` | Pass |
| Heatmap | `heatmap-basic`, `heatmap-values` | Pass |
| Radar | `radar-basic`, `radar-minimal` | Pass |
| Donut | `donut-basic`, `donut-thin` | Pass |
| Gauge | `gauge-basic`, `gauge-target` | Pass |
| Funnel | `funnel-basic`, `funnel-compact` | Pass |
| Histogram | `histogram-basic` | Pass |
| Bullet | `bullet-basic` | Pass |
| Treemap | `treemap-basic` | Pass |
| Sunburst | `sunburst-basic` | Pass |
| Sankey | `sankey-basic` | Pass |
| Violin | `violin-basic` | Pass |
| Ridgeline | `ridgeline-basic` | Pass |
| Calendar heatmap | `calendar-heatmap-basic` | Pass |
| Gantt | `gantt-basic` | Pass |
| Chord | `chord-basic` | Pass |
| Parallel coordinates | `parallel-basic` | Pass |
| Hexbin | `hexbin-basic` | Pass |
| Bump | `bump-basic` | Pass |
| Horizon | `horizon-basic` | Pass |
| Marimekko | `marimekko-basic` | Pass |
| Polar area | `polar-area-basic` | Pass |
| Network | `network-basic` | Pass |
| Contour | `contour-basic` | Pass |
| Ternary | `ternary-basic` | Pass |
| Waffle | `waffle-basic` | Pass |
| Volume profile | `volume-profile-basic` | Pass |
| Renko | `renko-basic` | Pass |
| Heikin-Ashi | `heikin-ashi-basic` | Pass |
| Market depth | `market-depth-basic` | Pass |
| OHLC + volume | `ohlc-volume-basic` | Pass |
| Point-and-figure | `point-figure-basic` | Pass |

## Release evidence

- 92 manifest scenarios, 92 uniquely owned PNG baselines, one reference size.
- Focused geometry tests cover spacing budgets, closed isolines, duplicate
  contour coordinates, direct-label separation, and gutter ownership.
- Shared interaction geometry covers Marimekko hit targets.
- Standard and Dither renderer smoke tests cover the advanced catalog.
- The contour result is cached across reveal frames and benchmarked in the
  opt-in release performance suite.
- Release acceptance still requires the commands in
  [Chart Visual Quality Standard](ChartQuality.md) and
  [Development and Verification](Development.md) to pass on the release commit.

## 2026-10-03 follow-up

Parallel chart audits reproduced defects before fixing them. Independent review
also reproduced and rechecked the new families' edge cases.

| Surface | Correction | Regression proof |
| --- | --- | --- |
| Numeric positioning | Clamp outliers before scaling and preserve differences in narrow large domains. | Core chart regressions, including parallel-coordinate midpoint placement. |
| Proportional marks | Preserve tiny positive Marimekko, chord, polar, network, hexbin and financial proportions. | Core and advanced scale-invariance tests. |
| Contour | Keep extreme coordinates finite and retain levels/crossings in tiny or narrow scalar fields. | Sampling, fill bounds, crossing locations and inspected midpoint tests. |
| Density | Preserve finite huge-bandwidth samples and original quantiles. | Advanced bandwidth and tiny-observation tests. |
| Financial charts | Bound Point-and-Figure symbol indices with integer arithmetic; reject unrepresentable accumulated columns and keep singleton domains finite. | Before-fix integer trap and extreme-domain regressions. |
| Series controls | Count distinct visible IDs so duplicate IDs cannot hide the last visible series. | Runtime selection regression. |
| ECDF | Exact tied cumulative steps, populated render readiness, numeric/percentage Audio Graph axes and full staircase hit regions. | Family geometry, visible-pixel export, actual AX descriptor and selection tests. |
| Strip plot | Actual observations with deterministic perpendicular jitter and shared hit geometry. | Sample identity, row bounds and interaction tests. |
| New-family adaptive layout | Measure/truncate labels to their gutters and bound dots/strokes on very short plots. | Compact, RTL, maximum text scale and 120-by-10 plot regressions. |

Visual evidence: all 94 standard scenarios were captured at 1206x2622 into
`.build/chart-agent-catalog` and reviewed in 11 contact sheets in
`.build/chart-agent-review-board`. New scenarios were recaptured after independent
review fixes. Standard and light-mode Dither new-family captures were inspected;
Dither crops were checked at 100% and 200%. The two reviewed Dither PNGs were
added to `Media/storybook-new-charts`; historical baselines were preserved.
Compact/RTL/Dynamic Type correctness is covered by geometry and renderer tests;
these checks are separate from the default simulator screenshots.

Local verification logs are in `.build/chart-agent-verification`: package tests
ran 328 library tests and nine CLI tests with zero failures and one opt-in
benchmark skipped. The release benchmark passed separately. Release build and
minimum-platform type-checks for iOS 15, macOS 12, watchOS 8, tvOS 16 and visionOS
1 succeeded. Manifest validation and its four tests passed. All 12 demo UI tests passed on
the iPhone 17 Pro iOS 26.5 simulator; results are in
`.build/chart-agent-ui/navigation.xcresult`.

Strict concurrency with warnings as errors remains blocked on Swift 6.4 by the
pre-existing generic AsyncIterator diagnostic in `LivelineDataStream.consume`.
Legacy deployment targets do not support the newer actor-isolation-aware iterator
requirement; adding a Sendable constraint would restrict the public API. The
streaming API was preserved. visionOS type-checking also reports existing
`onChange` deprecations. This follow-up is local chart evidence; complete release
acceptance still requires the publishing gates.

## 0.8.0 release review

The iPhone 17 Pro review covered ECDF, strip plot, bump, Gantt, ridgeline,
market depth, hexbin and point-and-figure. A second pass verified the spread
labels at 99.82 and 100.18 above the depth curves, a point-and-figure legend
clear of the first column, and hexagon heights that follow the row spacing.
The three updated light Dither images are in the advanced gallery. The earlier
review boards are historical.
