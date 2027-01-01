import XCTest
@testable import Liveline

/// Evenly spaced decimals divide to just under a whole number of bins, so a
/// sample on an edge must still land in the bin that starts there.
final class LivelineHistogramBinEdgeTests: XCTestCase {
    private let tenths = (0...10).map { Double($0) / 10 }
    private let onePerBin = [1, 1, 1, 1, 1, 1, 1, 1, 1, 2]

    func testEvenlySpacedDecimalsFillEveryBin() {
        XCTAssertEqual(counts(tenths), onePerBin)
    }

    func testEvenlySpacedDecimalsFillEveryBinFromAnyStart() {
        for start in [1, 50, 1_000_003, -5, -10, -73] {
            let values = (0...10).map { Double(start + $0) / 10 }
            XCTAssertEqual(counts(values), onePerBin, "start \(Double(start) / 10)")
        }
    }

    func testSampleGenuinelyBelowAnEdgeStaysInTheLowerBin() {
        for sample in [0.2999999, 0.3 - 1e-12] {
            XCTAssertEqual(counts(tenths + [sample]), [1, 1, 2, 1, 1, 1, 1, 1, 1, 2], "sample \(sample)")
        }
    }

    func testVoiceOverAndAudioGraphReportTheSameCounts() {
        let configuration = LivelineChartConfiguration()
        let content = LivelineChartContent.histogram(
            values: tenths,
            style: LivelineHistogramStyle(binning: .count(10))
        )
        let voiceOver = LivelineChartAccessibilityModel.make(
            content: content,
            semantics: content.semantics(),
            configuration: configuration,
            hiddenSeries: []
        )
        XCTAssertEqual(
            voiceOver.entries.map { $0.value.prefix { $0 != " " } },
            onePerBin.map { Substring(String($0)) }
        )

        let audioGraph = LivelineAudioGraphModel.make(
            content: content,
            semantics: content.semantics(),
            configuration: configuration,
            hiddenSeries: [],
            activeWindow: 60,
            title: "Histogram",
            summary: "11 samples"
        )
        XCTAssertEqual(audioGraph.series.first?.points.map(\.value), onePerBin.map(Double.init))
    }

    private func counts(_ values: [Double]) -> [Int] {
        LivelineMath.histogramBins(values: values, binning: .count(10)).map(\.count)
    }
}
