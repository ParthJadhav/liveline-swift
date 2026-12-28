#if canImport(Accessibility)
import SwiftUI
import XCTest
@testable import Liveline

// Older descriptors only accept a span and ignore the frozen edge. Allow the
// same range assertions to run there. The stored property takes precedence.
private protocol SpanOnlyDescriptor {}
extension LivelineChartDescriptor: SpanOnlyDescriptor {}
private extension SpanOnlyDescriptor {
    var frozenRightEdge: TimeInterval? {
        get { nil }
        set {}
    }
}

final class LivelineAudioGraphViewportTests: XCTestCase {
    @MainActor
    func testAudioGraphKeepsPannedHistoryUntilReturningToLive() {
        func line(through latest: Int) -> LivelineChartContent {
            let data = stride(from: 0, through: latest, by: 10).map {
                LivelinePoint(time: Double($0), value: Double($0) * 2)
            }
            return .line(data: data, value: Double(latest) * 2)
        }

        let history = LivelineViewport(span: 30, frozenEnd: 50)
        let content = line(through: 100)
        var chart = LivelineChartDescriptor(
            content: content,
            semantics: content.semantics(activeWindow: history.span),
            configuration: LivelineChartConfiguration(formatTime: { "T\(Int($0))" }),
            hiddenSeries: [],
            activeWindow: history.span,
            title: "Line chart",
            summary: ""
        )
        chart.frozenRightEdge = history.frozenEnd
        let descriptor = chart.makeChartDescriptor()
        func check(_ range: ClosedRange<Double>, labels: [String]) {
            XCTAssertEqual((descriptor.xAxis as? AXNumericDataAxisDescriptor)?.range, range)
            XCTAssertEqual(descriptor.series.first?.dataPoints.compactMap(\.label), labels)
            XCTAssertEqual(descriptor.yAxis?.range, (range.lowerBound * 2)...(range.upperBound * 2))
        }
        check(20...50, labels: ["T20", "T30", "T40", "T50"])

        chart.content = line(through: 110)
        chart.semantics = chart.content.semantics(activeWindow: history.span)
        chart.updateChartDescriptor(descriptor)
        check(20...50, labels: ["T20", "T30", "T40", "T50"])

        let limits = LivelineViewportLimits(domain: 0...110, minimumSpan: 1, maximumSpan: 110)
        let live = history.followingLive(limits: limits)
        chart.activeWindow = live.span
        chart.frozenRightEdge = live.frozenEnd
        chart.updateChartDescriptor(descriptor)
        check(80...110, labels: ["T80", "T90", "T100", "T110"])
    }
}
#endif
