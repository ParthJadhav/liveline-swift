import XCTest

@testable import Liveline

final class LivelineCandleSemanticsTests: XCTestCase {
    func testCandleMomentumUsesRecentClosesButKeepsTheFullViewport() {
        for count in [0, 1, 4, 5, 19, 20, 21, 600] {
            // The first close suppresses the trend at 20 samples and falls out at 21.
            let candles = (0..<count).map { index -> LivelineCandle in
                let value = index == 0 && count >= 19 ? 1_000 : Double(index)
                return .init(time: Double(index * 3 + 7), open: value, high: value + 4,
                             low: value, close: value + 1)
            }
            let series = LivelineHeikinAshiSeries(source: candles)
            let volumes = candles.map {
                LivelineCandleVolume(time: $0.time, open: $0.open, high: $0.high,
                                     low: $0.low, close: $0.close, volume: 10)
            }
            let cases: [(LivelineAdvancedChartContent, [LivelineCandle], Bool)] = [
                (.heikinAshi(series, .init()), series.candles, true),
                (.ohlcVolume(volumes, .init()), candles, false),
            ]
            for (content, history, cartesian) in cases {
                let semantics = content.semantics()
                let points = history.map { LivelinePoint(time: $0.time, value: $0.close) }
                XCTAssertEqual(semantics.momentum, LivelineMath.detectMomentum(points: points, lookback: 20))
                XCTAssertEqual(semantics.currentValue, points.last?.value ?? 0)
                XCTAssertEqual(semantics.earliestTime, points.first?.time)
                XCTAssertEqual(semantics.latestTime, points.last?.time)
                XCTAssertEqual(semantics.sampleCount, count)
                XCTAssertEqual(semantics.capabilities, LivelineChartCapabilities(
                    usesValueAxis: cartesian, usesCartesianGrid: cartesian,
                    usesTimeAxis: true, hoverBehavior: .none))
            }
        }
    }

    func testCandleSemanticsUseNormalizedHistoryBeforeTakingMomentum() {
        var candles = (1...24).reversed().map { time in
            LivelineCandle(time: Double(time), open: 10, high: 20, low: 0, close: 10)
        }
        candles.append(.init(time: 24, open: 10, high: 10, low: 0, close: 0))
        candles.append(.init(time: 25, open: 10, high: 10, low: 0, close: .nan))
        let heikin = LivelineAdvancedChartContent.heikinAshi(.init(source: candles), .init())
        var volumes = candles.dropLast().map {
            LivelineCandleVolume(time: $0.time, open: $0.open, high: $0.high,
                                 low: $0.low, close: $0.close, volume: 10)
        }
        // The last duplicate wins. OHLC replaces its invalid close with its open.
        volumes[volumes.count - 1].open = 2
        volumes[volumes.count - 1].close = .nan
        let ohlc = LivelineAdvancedChartContent.ohlcVolume(volumes, .init()).normalized()
        for content in [heikin, ohlc] {
            let semantics = content.semantics()
            XCTAssertEqual(semantics.earliestTime, 1)
            XCTAssertEqual(semantics.latestTime, 24)
            XCTAssertEqual(semantics.sampleCount, 24)
            XCTAssertEqual(semantics.momentum, .down)
        }
        XCTAssertEqual(heikin.semantics().currentValue, 5)
        XCTAssertEqual(ohlc.semantics().currentValue, 2)
    }
}
