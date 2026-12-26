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
    func testUnconstrainedSourceStillPublishesEachSample() async throws {
        let stream = LivelineDataStream()
        var counts: [Int] = []
        let token = stream.$points.dropFirst().sink { counts.append($0.count) }
        defer { token.cancel() }

        @MainActor func read<S: AsyncSequence>(_ source: S) async throws where S.Element == LivelinePoint {
            try await stream.consume(source)
        }
        let values = AsyncStream<LivelinePoint> { continuation in
            for index in 1...4 { continuation.yield(point(TimeInterval(index))) }
            continuation.finish()
        }
        try await read(values)
        XCTAssertEqual(counts, [1, 2, 3, 4])
    }

    @MainActor
    func testConsumeSendableFeedPublishesEveryFiniteSampleAtCapacity() async throws {
        let stream = LivelineDataStream(capacity: 2)
        stream.append(contentsOf: [point(1), point(2)])
        var snapshots: [[Double]] = []
        let token = stream.$points.dropFirst().sink { snapshots.append($0.map(\.value)) }
        defer { token.cancel() }

        let feed = AsyncStream<LivelinePoint> { continuation in
            continuation.yield(point(2))
            continuation.yield(point(0))
            continuation.yield(point(.nan))
            continuation.yield(LivelinePoint(time: 2, value: 20))
            continuation.yield(point(3))
            continuation.finish()
        }
        try await stream.consume(feed)

        XCTAssertEqual(snapshots, [[1, 2], [1, 2], [1, 20], [20, 3]])
    }

    @MainActor
    func testConsumeCancellationFromSubscriberStopsBeforeNextSample() async throws {
        let stream = LivelineDataStream()
        let feed = AsyncStream<LivelinePoint> { continuation in
            for time in 1...100 { continuation.yield(point(TimeInterval(time))) }
            continuation.finish()
        }
        let consumer = Task { try await stream.consume(feed) }
        let token = stream.$points.dropFirst().sink { _ in consumer.cancel() }
        defer { token.cancel() }

        try await consumer.value

        XCTAssertEqual(stream.points, [point(1)])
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
    func testAppendPreservesNotificationsForUnchangedSnapshots() {
        let stream = LivelineDataStream(capacity: 3)
        stream.append(contentsOf: [point(1), point(2), point(3)])

        XCTAssertEqual(updates(of: stream) {
            stream.append(point(3))
            stream.append(point(1))
            stream.append(point(0))
            stream.append(LivelinePoint(time: 4, value: .nan))
            stream.append(contentsOf: [point(2), point(0.5), point(3)])
            stream.append(contentsOf: [point(.nan)])
            stream.append(contentsOf: [])
        }, Array(repeating: [1, 2, 3], count: 5))

        var values: [[Double]] = []
        let token = stream.$points.dropFirst().sink { values.append($0.map(\.value)) }
        defer { token.cancel() }
        stream.append(LivelinePoint(time: 2, value: 20))
        XCTAssertEqual(values, [[1, 20, 3]])

        // A window drops stale samples too, even while there is room for them.
        stream.capacity = 10
        stream.retention = 2
        XCTAssertEqual(updates(of: stream) { stream.append(point(0.5)) }, [[1, 2, 3]])
    }

    @MainActor
    func testDuplicateReplacementPreservesSignedZeroInSnapshots() {
        let stream = LivelineDataStream(capacity: 1)
        stream.append(point(0))
        var snapshots: [LivelinePoint] = []
        let token = stream.$points.dropFirst().sink { snapshots.append(contentsOf: $0) }
        defer { token.cancel() }

        stream.append(LivelinePoint(time: 0, value: -0.0))
        stream.append(contentsOf: [LivelinePoint(time: -0.0, value: -0.0)])

        XCTAssertEqual(snapshots.map { $0.time.sign }, [.plus, .minus])
        XCTAssertEqual(snapshots.map { $0.value.sign }, [.minus, .minus])
        XCTAssertEqual(stream.points.first?.time.sign, .minus)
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
                let batch = (0..<(random(3) == 0 ? random(8) : 1)).map { _ in sample() }
                published = []
                if batch.count == 1 { stream.append(batch[0]) } else { stream.append(contentsOf: batch) }

                for point in batch where point.time.isFinite && point.value.isFinite { seen[point.time] = point.value }
                let oldest = (seen.keys.max() ?? 0) - (retention ?? .infinity)
                let expected = seen.keys.sorted().filter { $0 >= oldest }.suffix(capacity)
                    .map { LivelinePoint(time: $0, value: seen[$0] ?? 0) }
                XCTAssertEqual(stream.points, expected)
                let publishes = batch.count == 1
                    ? batch[0].time.isFinite && batch[0].value.isFinite
                    : !batch.isEmpty
                XCTAssertEqual(published, publishes ? [expected] : [])
            }
        }
    }

    #if compiler(>=6.0)
    @MainActor
    func testConsumeBatchedSkipsUnchangedSnapshots() async throws {
        let stream = LivelineDataStream(capacity: 2)
        stream.append(contentsOf: [point(1), point(2)])
        let token = stream.$points.dropFirst().sink { _ in XCTFail("Unchanged buffer published") }
        defer { token.cancel() }

        let feed = AsyncStream<LivelinePoint> { continuation in
            for sample in [point(0), point(1), point(2), point(.nan)] { continuation.yield(sample) }
            continuation.finish()
        }
        try await stream.consumeBatched(feed)
        XCTAssertEqual(stream.points, [point(1), point(2)])
    }

    @MainActor
    func testConsumeBatchedPublishesALoneSampleWhileTheFeedIsOpen() async throws {
        let stream = LivelineDataStream()
        let (feed, continuation) = AsyncStream<LivelinePoint>.makeStream()
        let published = XCTestExpectation(description: "Published without waiting for a second sample")
        let token = stream.$points.dropFirst().sink { _ in published.fulfill() }
        defer { token.cancel() }

        let consumer = Task { try await stream.consumeBatched(feed) }
        continuation.yield(point(1))
        let result = await XCTWaiter.fulfillment(of: [published], timeout: 5)
        continuation.finish()
        try await consumer.value

        XCTAssertEqual(result, .completed)
        XCTAssertEqual(stream.points, [point(1)])
    }

    @MainActor
    func testConsumeBatchedPublishesABacklogTogether() async throws {
        let source = GatedSamples((0..<1_000).map { point(TimeInterval($0)) })
        let stream = LivelineDataStream(capacity: 600)
        var updates: [[LivelinePoint]] = []
        let token = stream.$points.dropFirst().sink { updates.append($0) }
        defer { token.cancel() }

        let consumer = Task { try await stream.consumeBatched(source) }
        await source.readWhileMainActorIsBusy()
        try await consumer.value

        XCTAssertEqual(updates, [(400..<1_000).map { point(TimeInterval($0)) }])
    }

    @MainActor
    func testConsumeBatchedAppliesABacklogOverChangesMadeMeanwhile() async throws {
        let changes: [(@MainActor (LivelineDataStream) -> Void, [Double])] = [
            ({ $0.removeAll() }, [1, 2, 3]),
            ({ $0.replace([LivelinePoint(time: 2, value: 20), LivelinePoint(time: 9, value: 9)]) }, [1, 2, 3, 9]),
            ({ $0.append(LivelinePoint(time: 4, value: 4)) }, [0, 1, 2, 3, 4]),
        ]
        for (change, expected) in changes {
            let source = GatedSamples([point(3), point(1), point(2)])
            let stream = LivelineDataStream()
            stream.append(point(0))

            let consumer = Task { try await stream.consumeBatched(source) }
            await source.readWhileMainActorIsBusy()
            change(stream)
            try await consumer.value

            XCTAssertEqual(stream.points.map(\.value), expected)
        }
    }

    @MainActor
    func testConsumeBatchedKeepsSamplesReadBeforeAnError() async throws {
        let source = GatedSamples((1...3).map { point(TimeInterval($0)) }, ending: .failure)
        let stream = LivelineDataStream()

        let consumer = Task { try await stream.consumeBatched(source) }
        await source.readWhileMainActorIsBusy()
        do {
            try await consumer.value
            XCTFail("Expected the source's error")
        } catch is GatedSamples.Failure {}

        XCTAssertEqual(stream.points.map(\.time), [1, 2, 3])
    }

    @MainActor
    func testCancellingConsumeBatchedFlushesSamplesAlreadyRead() async throws {
        let stream = LivelineDataStream()
        stream.append(point(0))
        let source = GatedSamples((1...3).map { point(TimeInterval($0)) }, ending: .open)

        let consumer = Task { try await stream.consumeBatched(source) }
        await source.readWhileMainActorIsBusy()
        XCTAssertEqual(stream.points.map(\.time), [0])
        consumer.cancel()
        do {
            try await consumer.value
            XCTFail("Expected the source's cancellation error")
        } catch is CancellationError {}

        XCTAssertEqual(stream.points.map(\.time), [0, 1, 2, 3])
    }

    @MainActor
    func testConsumeBatchedIgnoresSampleReturnedAfterCancellation() async throws {
        let stream = LivelineDataStream()
        let source = GatedSamples([point(1)], ending: .lateSample)
        let consumer = Task { try await stream.consumeBatched(source) }
        await source.readWhileMainActorIsBusy()
        consumer.cancel()
        try await consumer.value

        XCTAssertEqual(stream.points, [point(1)])
    }

    @MainActor
    func testConsumeBatchedCountsAnInFlightPublicationAgainstReadAhead() async throws {
        let samples = (1...8_192).map { point(TimeInterval($0)) }
        let source = GatedSamples(samples, busyUntilRequest: 4_096, pauseBeforeRequest: 2_049)
        let stream = LivelineDataStream(capacity: samples.count)
        var delivered = 0
        let token = stream.$points.dropFirst().sink { snapshot in
            if delivered == 0 {
                // Let the reader fill a second batch while the first is still publishing.
                XCTAssertEqual(snapshot.count, 2_048)
                source.resumeAndWaitForReads()
            }
            // Even a partial flush must finish before the next window of reads.
            if delivered < 4_096 { XCTAssertLessThanOrEqual(source.requestCount, 4_096) }
            delivered = snapshot.count
        }
        defer { token.cancel() }

        let consumer = Task { try await stream.consumeBatched(source) }
        await source.readWhileMainActorIsBusy()
        try await consumer.value

        XCTAssertEqual(stream.points, samples)
    }

    @MainActor
    func testConsumeBatchedStopsReadingWhenTooManySamplesWait() async throws {
        let source = GatedSamples((0..<10_000).map { point(TimeInterval($0)) }, busyUntilRequest: 4_096)
        let stream = LivelineDataStream(capacity: 9_000)
        var lastTime: TimeInterval = -1
        let token = stream.$points.dropFirst().sink { points in
            guard let newest = points.last?.time else { return }
            XCTAssertLessThanOrEqual(newest - lastTime, 4_096)
            lastTime = newest
        }
        defer { token.cancel() }

        let consumer = Task { try await stream.consumeBatched(source) }
        await source.readWhileMainActorIsBusy()
        // The reader must wait for a flush before asking for sample 4,097.
        XCTAssertEqual(source.requestCount, 4_096)
        try await consumer.value

        XCTAssertEqual(stream.points, (1_000..<10_000).map { point(TimeInterval($0)) })
    }
    #endif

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

#if compiler(>=6.0)
/// Samples a test can have read while it keeps the main actor busy.
private final class GatedSamples: AsyncSequence, AsyncIteratorProtocol, @unchecked Sendable {
    typealias Element = LivelinePoint
    struct Failure: Error {}
    enum Ending { case finished, failure, open, lateSample }

    private let samples: [LivelinePoint]
    private let ending: Ending
    private let busyUntilRequest: Int
    private let pauseBeforeRequest: Int?
    private let start = DispatchSemaphore(value: 0)
    private let read = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var requests = 0

    init(
        _ samples: [LivelinePoint],
        ending: Ending = .finished,
        busyUntilRequest: Int? = nil,
        pauseBeforeRequest: Int? = nil
    ) {
        self.samples = samples
        self.ending = ending
        self.pauseBeforeRequest = pauseBeforeRequest
        self.busyUntilRequest = busyUntilRequest ?? (samples.count + 1)
    }

    var requestCount: Int { lock.withLock { requests } }

    func makeAsyncIterator() -> GatedSamples { self }

    func next() async throws -> LivelinePoint? {
        let index = advance()
        if index < samples.count { return samples[index] }
        switch ending {
        case .finished: return nil
        case .failure: throw Failure()
        case .open:
            try await Task.sleep(nanoseconds: 60_000_000_000)
            return nil
        case .lateSample:
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            return LivelinePoint(time: 99, value: 99)
        }
    }

    /// Release the reader and hold the main actor until the next gate.
    /// By default that is the request after the last sample was queued.
    @MainActor
    func readWhileMainActorIsBusy() async {
        while requestCount == 0 { await Task.yield() }
        resumeAndWaitForReads()
    }

    @MainActor
    func resumeAndWaitForReads() {
        start.signal()
        XCTAssertEqual(read.wait(timeout: .now() + 10), .success)
    }

    private func advance() -> Int {
        let request = lock.withLock {
            requests += 1
            return requests
        }
        if request == pauseBeforeRequest { read.signal() }
        if request == 1 || request == pauseBeforeRequest { start.wait() }
        if request == busyUntilRequest { read.signal() }
        return request - 1
    }
}
#endif
