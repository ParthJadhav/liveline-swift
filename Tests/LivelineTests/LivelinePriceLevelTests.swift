import XCTest

@testable import Liveline

final class LivelinePriceLevelTests: XCTestCase {
    func testOrderedLevelsMatchReversedInputIncludingSignedPrices() {
        let prices: [Double] = [-.greatestFiniteMagnitude, -0.0, .leastNonzeroMagnitude, .greatestFiniteMagnitude]
        let profile = prices.map { LivelinePriceVolume(price: $0, volume: .leastNonzeroMagnitude) }
        let depth = prices.map {
            LivelineOrderBookLevel(price: $0, bidSize: .greatestFiniteMagnitude, askSize: .leastNonzeroMagnitude)
        }

        let volumes = LivelineAdvancedLayout.volumeProfileLevels(profile)
        let sizes = LivelineAdvancedMath.marketDepthLevels(depth)
        XCTAssertEqual(volumes, LivelineAdvancedLayout.volumeProfileLevels(profile.reversed()))
        XCTAssertEqual(sizes, LivelineAdvancedMath.marketDepthLevels(depth.reversed()))
        XCTAssertEqual(volumes.map(\.price.bitPattern), prices.map(\.bitPattern))
        XCTAssertEqual(sizes.map(\.price.bitPattern), prices.map(\.bitPattern))
    }

    func testVolumeProfileFiltersMutatedVolumesAndMergesEqualPrices() {
        var levels: [LivelinePriceVolume] = [
            .init(price: -1, volume: 2), .init(price: -0.0, volume: 3),
            .init(price: 0, volume: 4), .init(price: 1, volume: 5),
        ]
        XCTAssertEqual(LivelineAdvancedLayout.volumeProfileLevels(levels).map(\.volume), [2, 7, 5])

        levels.remove(at: 2)
        for volume in [0.0, -1, .nan] {
            levels[2].volume = volume
            XCTAssertEqual(LivelineAdvancedLayout.volumeProfileLevels(levels), Array(levels.prefix(2)))
        }
        levels[2].volume = .infinity
        XCTAssertEqual(LivelineAdvancedLayout.volumeProfileLevels(levels).last?.volume, 0)

        levels[2].volume = 5
        levels[2].price = .infinity
        XCTAssertEqual(LivelineAdvancedLayout.volumeProfileLevels(levels).map(\.price), [-1, 0, 0])
    }

    func testDepthCanonicalizesMutatedSizesOnBothSides() {
        var levels: [LivelineOrderBookLevel] = [
            .init(price: 1, bidSize: 2), .init(price: 2, bidSize: 3, askSize: 4),
        ]
        for value in [-0.0, -1, .infinity, .nan] {
            for side in [\LivelineOrderBookLevel.bidSize, \LivelineOrderBookLevel.askSize] {
                var mutated = levels
                mutated[1][keyPath: side] = value
                let result = LivelineAdvancedMath.marketDepthLevels(mutated)
                XCTAssertEqual(result[1][keyPath: side].bitPattern, 0.0.bitPattern)
            }
        }
        levels[1].price = .infinity
        XCTAssertEqual(LivelineAdvancedMath.marketDepthLevels(levels).map(\.price), [0, 1])
    }

    func testDepthMergesEqualPricesWithOppositeZeroSigns() {
        let levels: [LivelineOrderBookLevel] = [
            .init(price: -1, bidSize: 2), .init(price: -0.0, bidSize: 3, askSize: 1),
            .init(price: 0, bidSize: 4, askSize: 2),
        ]
        XCTAssertEqual(LivelineAdvancedMath.marketDepthLevels(levels), [
            .init(price: -1, bidSize: 2), .init(price: 0, bidSize: 7, askSize: 3),
        ])
    }
}
