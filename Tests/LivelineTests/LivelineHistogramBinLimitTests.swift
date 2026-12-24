// Exit tests need the Swift 6.2 toolchain and a platform that can spawn processes.
#if compiler(>=6.2) && os(macOS)
import Testing
@testable import Liveline

struct LivelineHistogramBinLimitTests {
    /// Runs in a child process: an oversized bin count traps, which would
    /// otherwise take down the whole test run instead of failing this test.
    @Test func nearlyConstantSamplesWithASpikeStopAtTheBinLimit() async {
        await #expect(processExitsWith: .success) {
            let values: [Double] = [0.3, 0.3, 0.1 + 0.2, 0.1 + 0.2, 1000]
            let samples = values.sorted()

            // The middle half differs only by floating-point noise, so
            // Freedman-Diaconis asks for more bins than an `Int` can hold.
            let iqr = LivelineMath.quantile(sortedSamples: samples, 0.75)
                - LivelineMath.quantile(sortedSamples: samples, 0.25)
            #expect(iqr > 0)

            for binning in [LivelineHistogramBinning.automatic, .freedmanDiaconis] {
                #expect(LivelineMath.histogramBinCount(sortedSamples: samples, binning: binning) == 512)

                let bins = LivelineMath.histogramBins(values: values, binning: binning)
                #expect(bins.count == 512)
                #expect(bins.map(\.count).reduce(0, +) == 5)
                #expect(bins.first?.count == 4)
                #expect(bins.last?.count == 1)
            }
        }
    }
}
#endif
