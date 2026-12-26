import XCTest
@testable import Liveline

final class LivelineStackedNormalizationTests: XCTestCase {
    func testOrderedStacksKeepStorageAtScalarBounds() {
        let time = LivelineScalar.maximumTimeMagnitude
        let value = LivelineScalar.maximumValueMagnitude
        let source = [
            LivelineStackedPoint(time: -time, values: []),
            LivelineStackedPoint(time: -0.0, values: [-value, -0.0, .leastNonzeroMagnitude, value]),
            LivelineStackedPoint(time: time, values: [1]),
        ]

        let result = LivelineInputNormalizer.stacked(source)
        XCTAssertTrue(result.livelineSharesStorage(with: source))
        XCTAssertEqual(result.map { $0.time.bitPattern }, source.map { $0.time.bitPattern })
        XCTAssertEqual(result.map { $0.values.map(\.bitPattern) }, source.map { $0.values.map(\.bitPattern) })
    }

    func testLastSegmentIsRepairedEvenWhenTimesAreOrdered() {
        let limit = LivelineScalar.maximumValueMagnitude
        let repairs: [(Double, Double)] = [
            (.nan, 0), (.infinity, 0), (-.infinity, 0),
            (limit.nextUp, limit), (-limit.nextUp, -limit),
        ]
        for (input, expected) in repairs {
            var source = [
                LivelineStackedPoint(time: 1, values: [2]),
                LivelineStackedPoint(time: 2, values: [-0.0]),
            ]
            // Mutate after initialization, which already replaces non-finite values.
            source[1].values.append(input)

            let result = LivelineInputNormalizer.stacked(source)
            XCTAssertEqual(result.map(\.time), [1, 2])
            XCTAssertEqual(result.last?.values.map(\.bitPattern), [-0.0, expected].map(\.bitPattern))
        }
    }

    func testStackedTimeRepairsAndDuplicateResolution() {
        let limit = LivelineScalar.maximumTimeMagnitude
        func normalized(_ times: [Double]) -> [LivelineStackedPoint] {
            LivelineInputNormalizer.stacked(times.enumerated().map { index, time in
                LivelineStackedPoint(time: time, values: [Double(index)])
            })
        }

        XCTAssertTrue(normalized([]).isEmpty)
        XCTAssertEqual(normalized([3, 2, 1]).map(\.values), [[2], [1], [0]])
        XCTAssertEqual(normalized([1, 2, 2]).map(\.values), [[0], [2]])
        XCTAssertEqual(normalized([1, 2, .nan]).map(\.time), [1, 2])
        XCTAssertEqual(normalized([1, 2, .infinity]).map(\.time), [1, 2])
        XCTAssertEqual(normalized([-limit.nextUp, limit.nextUp]).map(\.time), [-limit, limit])
        XCTAssertEqual(normalized([limit, limit.nextUp]).map(\.values), [[1]])
    }
}
