import Combine
import XCTest
@testable import Liveline

final class LivelineDataStreamTests: XCTestCase {
    @MainActor
    func testAppendKeepsSamplesOrderedAndReplacesDuplicateTimes() {
        let stream = LivelineDataStream()
        stream.append(LivelinePoint(time: 1, value: 10))
        stream.append(LivelinePoint(time: 3, value: 30))
        // Out of order: must slot in rather than land at the end.
        stream.append(LivelinePoint(time: 2, value: 20))
        // Repeated time: replaces the existing sample, matching the renderer's
        // own duplicate-timestamp rule.
        stream.append(LivelinePoint(time: 3, value: 33))

        XCTAssertEqual(stream.points, [
            LivelinePoint(time: 1, value: 10),
            LivelinePoint(time: 2, value: 20),
            LivelinePoint(time: 3, value: 33),
        ])
    }

    @MainActor
    func testAppendIgnoresNonFiniteSamples() {
        let stream = LivelineDataStream()
        stream.append(LivelinePoint(time: 1, value: 10))
        stream.append(LivelinePoint(time: .nan, value: 5))
        stream.append(LivelinePoint(time: 2, value: .infinity))

        XCTAssertEqual(stream.points, [LivelinePoint(time: 1, value: 10)])
    }

    @MainActor
    func testAppendContentsOfTrimsToCapacityFromTheFront() {
        let stream = LivelineDataStream(capacity: 3)
        stream.append(contentsOf: (1...10).map { LivelinePoint(time: TimeInterval($0), value: Double($0)) })

        XCTAssertEqual(stream.points.map(\.time), [8, 9, 10])
    }

    @MainActor
    func testRetentionDropsSamplesOlderThanTheWindow() {
        let stream = LivelineDataStream(capacity: 100, retention: 5)
        stream.append(contentsOf: (0...10).map { LivelinePoint(time: TimeInterval($0), value: Double($0)) })

        XCTAssertEqual(stream.points.first?.time, 5)
        XCTAssertEqual(stream.points.last?.time, 10)

        // Tightening the window trims immediately.
        stream.retention = 2
        XCTAssertEqual(stream.points.map(\.time), [8, 9, 10])
    }

    @MainActor
    func testRetentionIgnoresNonPositiveWindows() {
        let stream = LivelineDataStream(capacity: 10, retention: -1)
        XCTAssertNil(stream.retention)
        stream.append(contentsOf: (0...3).map { LivelinePoint(time: TimeInterval($0), value: 1) })
        XCTAssertEqual(stream.points.count, 4)
    }

    @MainActor
    func testReplaceSortsDeduplicatesAndTrims() {
        let stream = LivelineDataStream(capacity: 3)
        stream.append(LivelinePoint(time: 99, value: 1))
        stream.replace([
            LivelinePoint(time: 4, value: 4),
            LivelinePoint(time: 1, value: 1),
            LivelinePoint(time: 3, value: 3),
            LivelinePoint(time: 1, value: 11),
            LivelinePoint(time: 2, value: 2),
        ])

        XCTAssertEqual(stream.points, [
            LivelinePoint(time: 2, value: 2),
            LivelinePoint(time: 3, value: 3),
            LivelinePoint(time: 4, value: 4),
        ])
    }

    @MainActor
    func testRemoveAllEmptiesTheBuffer() {
        let stream = LivelineDataStream()
        stream.append(LivelinePoint(time: 1, value: 1))
        stream.removeAll()
        XCTAssertTrue(stream.points.isEmpty)
    }

    /// The whole point of keeping the buffer sorted: the renderer's normalizer
    /// must hand the stream's own array straight through instead of sorting and
    /// copying it on every frame.
    @MainActor
    func testPublishedPointsSatisfyTheNormalizerFastPath() {
        let stream = LivelineDataStream(capacity: 50)
        stream.append(contentsOf: (0..<40).map { LivelinePoint(time: TimeInterval($0), value: Double($0 % 7)) })
        stream.append(LivelinePoint(time: 12.5, value: 3))
        stream.append(LivelinePoint(time: 40, value: 1))

        let points = stream.points
        XCTAssertTrue(LivelineInputNormalizer.points(points).livelineSharesStorage(with: points))
    }

    @MainActor
    func testConsumeAppendsValuesFromAnAsyncSequence() async throws {
        let stream = LivelineDataStream()
        let sequence = AsyncStream<LivelinePoint> { continuation in
            for index in 1...4 {
                continuation.yield(LivelinePoint(time: TimeInterval(index), value: Double(index)))
            }
            continuation.finish()
        }

        try await stream.consume(sequence)

        XCTAssertEqual(stream.points.map(\.value), [1, 2, 3, 4])
    }

    @MainActor
    func testAppendAtCapacityPublishesOnceAndNeverExceedsCapacity() {
        let stream = LivelineDataStream(capacity: 3)
        stream.append(contentsOf: [point(1), point(3), point(5)])

        XCTAssertEqual(updates(of: stream) { stream.append(point(6)) }, [[3, 5, 6]])
        XCTAssertEqual(updates(of: stream) { stream.append(point(4)) }, [[4, 5, 6]])
        XCTAssertEqual(updates(of: stream) { stream.append(contentsOf: [point(4.5), point(7)]) }, [[5, 6, 7]])

        // The new sample moves the window past two older ones.
        stream.retention = 2
        stream.capacity = 10
        XCTAssertEqual(updates(of: stream) { stream.append(point(8.5)) }, [[7, 8.5]])
    }

    @MainActor
    func testAppendPublishesOnlyWhenTheBufferChanges() {
        let stream = LivelineDataStream(capacity: 3)
        stream.append(contentsOf: [point(1), point(2), point(3)])

        XCTAssertEqual(updates(of: stream) {
            stream.append(point(3))
            stream.append(point(1))
            stream.append(point(0))
            stream.append(LivelinePoint(time: 4, value: .nan))
            stream.append(contentsOf: [point(2), point(0.5), point(3)])
            stream.append(contentsOf: [])
        }, [])

        var values: [[Double]] = []
        let token = stream.$points.dropFirst().sink { values.append($0.map(\.value)) }
        defer { token.cancel() }
        stream.append(LivelinePoint(time: 2, value: 20))
        XCTAssertEqual(values, [[1, 20, 3]])

        // A window drops stale samples too, even while there is room for them.
        stream.capacity = 10
        stream.retention = 2
        XCTAssertEqual(updates(of: stream) { stream.append(point(0.5)) }, [])
    }

    /// Whatever the order, appending must match sorting everything the stream
    /// has seen, keeping the last value for each time, and trimming.
    @MainActor
    func testRandomAppendsMatchSortingDeduplicatingAndTrimming() {
        var seed: UInt64 = 7
        func random(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        func sample() -> LivelinePoint {
            let time = random(40) == 0 ? Double.nan : Double(random(25))
            return LivelinePoint(time: time, value: random(40) == 0 ? .infinity : Double(random(4)))
        }

        for _ in 0..<300 {
            let capacity = 1 + random(12)
            let retention = random(2) == 0 ? nil : TimeInterval(1 + random(10))
            let stream = LivelineDataStream(capacity: capacity, retention: retention)
            var seen: [TimeInterval: Double] = [:]
            var published: [[LivelinePoint]] = []
            let token = stream.$points.dropFirst().sink { published.append($0) }
            defer { token.cancel() }

            for _ in 0..<30 {
                let before = stream.points
                let batch = (0..<(random(3) == 0 ? random(8) : 1)).map { _ in sample() }
                published = []
                if batch.count == 1 { stream.append(batch[0]) } else { stream.append(contentsOf: batch) }

                for point in batch where point.time.isFinite && point.value.isFinite { seen[point.time] = point.value }
                let oldest = (seen.keys.max() ?? 0) - (retention ?? .infinity)
                let expected = seen.keys.sorted().filter { $0 >= oldest }.suffix(capacity)
                    .map { LivelinePoint(time: $0, value: seen[$0] ?? 0) }
                XCTAssertEqual(stream.points, expected)
                XCTAssertEqual(published, expected == before ? [] : [expected])
            }
        }
    }

    private func point(_ time: TimeInterval) -> LivelinePoint {
        LivelinePoint(time: time, value: time)
    }

    /// The times in every array published while `body` runs.
    @MainActor
    private func updates(of stream: LivelineDataStream, during body: () -> Void) -> [[TimeInterval]] {
        var updates: [[TimeInterval]] = []
        let token = stream.$points.dropFirst().sink { updates.append($0.map(\.time)) }
        defer { token.cancel() }
        body()
        return updates
    }
}
