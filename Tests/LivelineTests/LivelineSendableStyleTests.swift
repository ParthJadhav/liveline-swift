import XCTest
@testable import Liveline

/// Compile-time guard: Swift 6 apps declare shared chart styles as
/// `static let`, which requires `Sendable`. The package builds in Swift 5 mode,
/// so a removed conformance fails the strict build
/// (`swift build --build-tests -Xswiftc -strict-concurrency=complete
/// -Xswiftc -warnings-as-errors`), not plain `swift test`.
final class LivelineSendableStyleTests: XCTestCase {
    private func requireSendable<T: Sendable>(_: T.Type) {}

    func testPublicStyleValuesAreSendable() {
        requireSendable(LivelineChartAppearance.self)
        requireSendable(LivelineChartStyle.self)
        requireSendable(LivelineDitherStyle.self)
        requireSendable(LivelineBulletRange.self)

        requireSendable(LivelineBarStyle.self)
        requireSendable(LivelineRangeStyle.self)
        requireSendable(LivelineScatterStyle.self)
        requireSendable(LivelineStepStyle.self)
        requireSendable(LivelineLollipopStyle.self)
        requireSendable(LivelineBubbleStyle.self)
        requireSendable(LivelineBoxPlotStyle.self)
        requireSendable(LivelineWaterfallStyle.self)
        requireSendable(LivelineECDFStyle.self)
        requireSendable(LivelineStripPlotStyle.self)

        requireSendable(LivelineErrorBarStyle.self)
        requireSendable(LivelineDumbbellStyle.self)
        requireSendable(LivelineStackedBarStyle.self)
        requireSendable(LivelineStackedAreaStyle.self)
        requireSendable(LivelineTimelineStyle.self)
        requireSendable(LivelineHeatmapStyle.self)
        requireSendable(LivelineRadarStyle.self)
        requireSendable(LivelineDonutStyle.self)
        requireSendable(LivelineGaugeStyle.self)
        requireSendable(LivelineFunnelStyle.self)
        requireSendable(LivelineHistogramStyle.self)
        requireSendable(LivelineBulletStyle.self)
        requireSendable(LivelineTreemapStyle.self)
        requireSendable(LivelineSunburstStyle.self)
        requireSendable(LivelineSankeyStyle.self)

        requireSendable(LivelineViolinStyle.self)
        requireSendable(LivelineRidgelineStyle.self)
        requireSendable(LivelineCalendarHeatmapStyle.self)
        requireSendable(LivelineGanttStyle.self)
        requireSendable(LivelineBumpStyle.self)
        requireSendable(LivelineHorizonStyle.self)
        requireSendable(LivelineChordStyle.self)
        requireSendable(LivelineParallelCoordinatesStyle.self)
        requireSendable(LivelineHexbinStyle.self)
        requireSendable(LivelineMarimekkoStyle.self)
        requireSendable(LivelinePolarAreaStyle.self)
        requireSendable(LivelineNetworkStyle.self)
        requireSendable(LivelineContourStyle.self)
        requireSendable(LivelineTernaryStyle.self)
        requireSendable(LivelineWaffleStyle.self)

        requireSendable(LivelineVolumeProfileStyle.self)
        requireSendable(LivelineRenkoStyle.self)
        requireSendable(LivelineHeikinAshiStyle.self)
        requireSendable(LivelineMarketDepthStyle.self)
        requireSendable(LivelineOHLCVolumeStyle.self)
        requireSendable(LivelinePointAndFigureStyle.self)
    }

    func testStylesCrossTaskBoundaries() async {
        let bullet = LivelineBulletStyle(
            measure: 72, target: 80, ranges: [LivelineBulletRange(value: 50, color: .red)])
        let received = await Task.detached { bullet }.value
        XCTAssertEqual(received.measure, 72)
        XCTAssertEqual(received.ranges, bullet.ranges)
    }
}
