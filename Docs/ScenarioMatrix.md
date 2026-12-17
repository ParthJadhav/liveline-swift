# Scenario Matrix

The iOS demo includes a Storybook tab and a single-scenario launch mode for screenshot capture.

```bash
scripts/capture-storybook.sh
```

Screenshots are written to `Media/storybook`.

For chart-only comparison screenshots without the scenario heading copy:

```bash
scripts/capture-storybook.sh --chart-only
```

Chart-only screenshots are written to `Media/storybook-chart-only`. The capture script supports `STORYBOOK_SCENARIOS` for partial runs, `STORYBOOK_CAPTURE_WAIT_SECONDS` for one global snapshot elapsed time, `STORYBOOK_SCENARIO_WAIT_OVERRIDES` for entries like `line-orderbook=3.10 line-loading=2.80`, `STORYBOOK_ORDERBOOK_RANDOM_SEED` for local orderbook stream tuning, and `STORYBOOK_OUT_DIR` for disposable output. It defaults to the iPhone 17 Pro simulator so the fixed comparison crop cannot silently change with whichever device happens to be booted; `STORYBOOK_DEVICE_ID` or `STORYBOOK_DEVICE_NAME` can select an explicit alternative. Native captures inject elapsed time through the testing SPI environment, advance animations with a fixed 60fps snapshot cursor, then wait an extra 0.60 seconds before taking the simulator screenshot.

To capture the matching upstream React/canvas references:

```bash
scripts/capture-web-references.sh
```

Reference screenshots are written to `Media/web-reference`. The script copies a tiny Vite/Playwright app from `scripts/web-reference` into `.build`, clones `benjitaylor/liveline` into `.build/liveline-upstream` when needed, and renders each scenario at the same iPhone-sized viewport used by the native capture.

To compare native chart-only screenshots against the upstream references:

```bash
scripts/diff-storybook.sh
```

Diff panels are written to `Media/storybook-diff` as reference/native/heatmap triptychs, with numeric metrics in `Media/storybook-diff/summary.csv`.

## Scenarios

The machine-readable manifest at `Examples/LivelineDemo/Resources/storybook-scenarios.json` is authoritative. The table below is generated with `python3 scripts/storybook_manifest.py markdown`; the demo uses `StorybookScenarioIDs.generated.swift`, generated with the same tool's `swift` command. CI verifies both derived artifacts and requires every typed ID to be used by exactly one scenario definition.

<!-- BEGIN GENERATED SCENARIO TABLE -->
| ID | Area | Coverage |
| --- | --- | --- |
| `line-basic-dark` | Line | Default dark line with grid, fill, and badge. |
| `line-basic-light` | Line | Default light theme. |
| `line-no-grid-no-fill` | Line | Minimal chart with no grid and no fill. |
| `line-minimal-badge` | Line | Minimal badge variant. |
| `line-no-badge` | Line | Badge disabled and compact right padding. |
| `line-momentum-up` | Line | Forced up momentum. |
| `line-momentum-down` | Line | Forced down momentum. |
| `line-exaggerated` | Line | Tight Y-axis. |
| `line-show-value-windows` | Line | Live value display and window controls. |
| `line-rounded-windows` | Line | Rounded window controls. |
| `line-text-windows` | Line | Text-only window controls. |
| `line-zoom-pan` | Line | Pinch zoom, drag pan, long-press scrub, and the Live re-engage control. |
| `line-reference` | Line | Reference line and label. |
| `line-orderbook` | Line | Orderbook stream labels with static pulse suppressed for diff stability. |
| `line-degen` | Line | Particle/shake mode. |
| `line-loading` | State | Loading line. |
| `line-empty` | State | Empty state. |
| `line-empty-controls` | State | Empty state centered below value and window controls. |
| `candle-basic` | Candles | OHLC bars with live candle. |
| `candle-light` | Candles | Light theme candles. |
| `candle-line-mode` | Candles | Candle data rendered as line. |
| `candle-mode-controls` | Candles | Built-in line/candle icon mode controls. |
| `candle-no-live` | Candles | Committed bars only. |
| `candle-wide-window` | Candles | Wider time range and smaller candles. |
| `candle-loading` | State | Candle loading setup. |
| `multi-basic` | Multi-series | Three lines and series chips. |
| `multi-light` | Multi-series | Light theme multi-series. |
| `multi-compact` | Multi-series | Dot-only series chips. |
| `multi-two-series` | Multi-series | Two series. |
| `bar-basic` | Bars | Rounded positive time buckets. |
| `bar-signed` | Bars | Narrow square bars diverging from a custom target baseline. |
| `range-basic` | Range bands | Filled forecast interval with emphasized boundaries. |
| `range-center-line` | Range bands | Light interval with a dashed center estimate. |
| `scatter-basic` | Scatter | Independent circular observations. |
| `scatter-connected` | Scatter | Diamond observations with a curved connection. |
| `step-basic` | Step | Trailing transitions with a subtle fill. |
| `step-centered` | Step | Centered transitions with an unfilled heavy line. |
| `lollipop-basic` | Lollipop | Signed circular heads around zero. |
| `lollipop-diamond` | Lollipop | Diamond heads around a custom target. |
| `bubble-basic` | Bubble | Request volume mapped to visible area. |
| `bubble-diameter` | Bubble | Linear diameter scaling with bold outlines. |
| `boxplot-basic` | Box plot | Filled rolling five-number summaries. |
| `boxplot-minimal` | Box plot | Narrow outlined summaries with heavy medians. |
| `waterfall-basic` | Waterfall | Connected cumulative gains and losses. |
| `waterfall-no-connectors` | Waterfall | Wide square changes without connectors. |
| `errorbar-basic` | Error bar | Circular estimates with capped uncertainty intervals. |
| `errorbar-diamond` | Error bar | Diamond estimates with wider caps and translucent centers. |
| `dumbbell-basic` | Dumbbell | Paired before/after values with gradient connectors. |
| `dumbbell-directional` | Dumbbell | Square endpoints with direction chevrons. |
| `stackedbar-basic` | Stacked bar | Absolute multi-segment time buckets. |
| `stackedbar-normalized` | Stacked bar | Segment shares normalized to 100 percent. |
| `stackedarea-basic` | Stacked area | Layered absolute volumes with boundaries. |
| `stackedarea-normalized` | Stacked area | Layered composition normalized to 100 percent. |
| `timeline-basic` | Timeline | Labeled overlapping intervals across three lanes. |
| `timeline-compact` | Timeline | Slim square intervals without guides or labels. |
| `heatmap-basic` | Heatmap | Regional load intensity across four labeled rows. |
| `heatmap-values` | Heatmap | Wide rounded cells with embedded values. |
| `radar-basic` | Radar | Six labeled axes, five grid levels, fill, and markers. |
| `radar-minimal` | Radar | Unlabeled three-level outline with no markers. |
| `donut-basic` | Donut | Composition ring with outside labels and center total. |
| `donut-thin` | Donut | Thin ring with value-bearing labels. |
| `gauge-basic` | Gauge | Tick-marked 240-degree capacity gauge. |
| `gauge-target` | Gauge | Half-circle SLA gauge with target marker. |
| `funnel-basic` | Funnel | Labeled conversion stages with values. |
| `funnel-compact` | Funnel | Tight square stages with labels only. |
| `stacked-area-stream` | Stacked area | Centered baseline streamgraph without a value axis. |
| `histogram-basic` | Histogram | Automatically binned sample frequencies. |
| `bullet-basic` | Bullet | Measure against a target across qualitative bands. |
| `treemap-basic` | Treemap | Squarified spend hierarchy with one nested group. |
| `sunburst-basic` | Sunburst | Two-ring acquisition breakdown with labelled arcs. |
| `sankey-basic` | Sankey | Three-column funnel flow with proportional ribbons. |
| `violin-basic` | Violin | Mirrored kernel densities with quartiles, medians, and labels. |
| `ridgeline-basic` | Ridgeline | Overlapping density profiles for three distributions. |
| `calendar-heatmap-basic` | Calendar heatmap | Fourteen week civil-day activity grid with month and weekday labels. |
| `gantt-basic` | Gantt | Progress-bearing tasks with dependency connectors. |
| `chord-basic` | Chord | Weighted relationships between proportional team arcs. |
| `parallel-basic` | Parallel coordinates | Four records compared across five independently scaled axes. |
| `hexbin-basic` | Hexbin | Weighted two-dimensional observations aggregated into hexagonal bins. |
| `bump-basic` | Bump | Five crossing rank series with point markers and end labels. |
| `horizon-basic` | Horizon | Three folded positive and negative deviation bands. |
| `marimekko-basic` | Marimekko | Region width and plan share encoded across two proportional dimensions. |
| `polar-area-basic` | Polar area | Equal-angle radial sectors with area-scaled category values. |
| `network-basic` | Network | Deterministic weighted service topology with direct labels. |
| `contour-basic` | Contour | Seven filled scalar-field levels with boundary lines. |
| `ternary-basic` | Ternary | Three-part compositions in a labelled triangular domain. |
| `waffle-basic` | Waffle | One hundred cells and a categorical legend. |
| `volume-profile-basic` | Volume profile | Horizontal price-level volume with point-of-control emphasis. |
| `renko-basic` | Renko | Fixed-size directional price bricks. |
| `heikin-ashi-basic` | Heikin-Ashi | Smoothed derived candles with distinct rising and falling bodies. |
| `market-depth-basic` | Market depth | Cumulative bid and ask liquidity with spread and midpoint. |
| `ohlc-volume-basic` | OHLC + volume | Synchronized candle and volume panes on a shared time axis. |
| `point-figure-basic` | Point-and-figure | Three-box reversal columns rendered with X and O symbols. |
| `ecdf-basic` | ECDF | Exact right-continuous cumulative fractions, tied observations, numeric values and probability axis. |
| `strip-plot-basic` | Strip plot | Actual grouped samples, deterministic perpendicular jitter, numeric axis and category labels. |
<!-- END GENERATED SCENARIO TABLE -->

## Parity Notes

The gallery is the audit surface for visual work. Nineteen structurally equivalent upstream/native scenarios must pass the web-reference diff before marking parity complete. Eight scenarios with controls inside the upstream plot layout are reported as intentional exclusions because Liveline Swift gives those controls dedicated space; the 65 native-only scenarios and those eight exclusions are reviewed through deterministic captures. Static parity scenarios suppress the live pulse unless pulse behavior is the thing being inspected. The current native renderer ports the web loading waveform, empty-state center gap, curved badge path, momentum badge colors, live dot structure, icon mode controls, centered reference labels, baseline-adjusted axis text, segmented candle wicks, live candle glow, deterministic snapshot timing, time-axis intervals, grid/time-axis label state, and coarse/fine grid interval selection.
