import Foundation
import SwiftUI

/// A bounded, time-ordered buffer of ``LivelinePoint`` values for streaming
/// charts.
///
/// Live feeds arrive one sample at a time and almost always in order. The
/// stream keeps the samples sorted by time, drops everything older than the
/// configured capacity or retention window, and publishes the result so a view
/// can hand it straight to a ``LivelineChart`` initializer:
///
/// ```swift
/// @StateObject private var stream = LivelineDataStream(capacity: 600)
///
/// var body: some View {
///     LivelineChart(data: stream.points, value: stream.points.last?.value ?? 0)
///         .task {
///             try? await stream.consume(ticks)
///         }
/// }
/// ```
///
/// In-order samples can append directly while there is room and no retention
/// window. At capacity, publishing a trimmed array copies the retained samples.
/// Because every published array holds finite, strictly increasing times, it
/// satisfies the renderer's sorted-input fast path — the normalizer hands the
/// caller's own buffer to the render pipeline instead of sorting and copying it
/// on every frame.
///
/// The class is `@MainActor` because `@Published` drives SwiftUI updates.
@MainActor
public final class LivelineDataStream: ObservableObject {
    /// Roughly ten minutes of one-hertz samples: enough history for the longest
    /// built-in window option without letting an unattended feed grow forever.
    public nonisolated static let defaultCapacity = 600

    /// The buffered samples, oldest first, with strictly increasing times.
    @Published public private(set) var points: [LivelinePoint] = []

    /// The largest number of samples the stream keeps. Older samples are
    /// trimmed from the front once the buffer grows past it.
    public var capacity: Int {
        didSet {
            capacity = Self.normalizedCapacity(capacity)
            trim()
        }
    }

    /// An optional time window, in seconds, measured back from the newest
    /// sample. Samples older than it are trimmed even when the buffer is under
    /// capacity. `nil` keeps everything capacity allows.
    public var retention: TimeInterval? {
        didSet {
            retention = Self.normalizedRetention(retention)
            trim()
        }
    }

    /// Creates an empty stream.
    ///
    /// - Parameters:
    ///   - capacity: The largest number of samples to keep. Values below one
    ///     are raised to one.
    ///   - retention: An optional age limit in seconds, relative to the newest
    ///     sample. Non-finite or non-positive values are treated as `nil`.
    public init(capacity: Int = LivelineDataStream.defaultCapacity, retention: TimeInterval? = nil) {
        self.capacity = Self.normalizedCapacity(capacity)
        self.retention = Self.normalizedRetention(retention)
    }

    /// Appends one sample, keeping the buffer sorted by time.
    ///
    /// Each finite sample publishes one trimmed snapshot, even if it repeats
    /// an existing value or falls outside the buffer. The last value at each
    /// timestamp wins. Non-finite times and values are ignored.
    public func append(_ point: LivelinePoint) {
        guard let time = LivelineScalar.time(point.time), point.value.isFinite else { return }
        let point = LivelinePoint(time: time, value: LivelineScalar.value(point.value))
        if retention == nil, points.count < capacity, points.last.map({ $0.time < time }) ?? true {
            points.append(point)
        } else {
            points = mergedPoints([point]) ?? points
        }
    }

    /// Appends a batch of samples, keeping the buffer sorted by time.
    ///
    /// A nonempty batch publishes one trimmed snapshot, even if unchanged.
    public func append(contentsOf newPoints: some Sequence<LivelinePoint>) {
        let batch = Array(newPoints)
        guard !batch.isEmpty else { return }
        points = mergedPoints(LivelineInputNormalizer.points(batch)) ?? points
    }

    /// Sorts, resolves duplicate times and trims before publishing a single update.
    public func replace(_ newPoints: [LivelinePoint]) {
        let sorted = LivelineInputNormalizer.points(newPoints)
        var start = max(0, sorted.count - capacity)
        if let retention, let newest = sorted.last?.time {
            let oldest = newest - retention
            while start < sorted.count && sorted[start].time < oldest { start += 1 }
        }
        points = start == 0 ? sorted : Array(sorted[start...])
    }

    /// Empties the buffer.
    public func removeAll() {
        guard !points.isEmpty else { return }
        points.removeAll(keepingCapacity: true)
    }

    /// Appends every value an asynchronous sequence produces, as it arrives.
    ///
    /// The method returns when the sequence finishes, and rethrows whatever the
    /// sequence throws. Cancelling the surrounding task stops consumption and
    /// leaves the samples appended so far in place.
    ///
    /// Each sample is processed on the main actor before requesting the next.
    /// With a Swift 6 compiler, use `consumeBatched(_:)` to opt into grouping
    /// updates during catch-up.
    ///
    /// ```swift
    /// .task { try? await stream.consume(priceTicks) }
    /// ```
    public func consume<Source: AsyncSequence>(_ sequence: Source) async throws
    where Source.Element == LivelinePoint {
        #if compiler(>=6.0)
        try await consumeIterator(sequence.makeAsyncIterator())
        #else
        for try await point in sequence {
            guard !Task.isCancelled else { return }
            append(point)
        }
        #endif
    }

    #if compiler(>=6.0)
    // Transfer the fresh iterator once, keeping publication on the main actor.
    private func consumeIterator<I: AsyncIteratorProtocol>(_ iterator: sending I) async throws
    where I.Element == LivelinePoint {
        var iterator = iterator
        while !Task.isCancelled, let point = try await iterator.next() {
            guard !Task.isCancelled else { return }
            append(point)
        }
    }

    /// Consumes a feed off the main actor and publishes only changed snapshots.
    ///
    /// The first sample schedules a main-actor update without a timer. Samples
    /// that arrive before it runs share that update. Unlike ``consume(_:)``,
    /// this may skip intermediate states. Every 4,096 reads, the consumer
    /// waits for publication, including any update already in progress.
    /// Updates merge with the buffer as it stands on the main actor.
    ///
    /// Completion, failure and cancellation wait for queued samples to publish.
    /// When switching feeds, cancel and await the old consumer before clearing
    /// the buffer. As with ``consume(_:)``, the source must respond to cancellation.
    public nonisolated func consumeBatched<Source: AsyncSequence & Sendable>(_ sequence: Source) async throws
    where Source.Element == LivelinePoint {
        var iterator = sequence.makeAsyncIterator()
        let inbox = LivelineDataStreamInbox()
        var flush: Task<Void, Never>?
        var readAhead = 0
        do {
            while !Task.isCancelled, let point = try await iterator.next() {
                guard !Task.isCancelled else { break }
                if inbox.add(point) {
                    flush = Task { @MainActor in
                        let batch = LivelineInputNormalizer.points(inbox.drain())
                        if let merged = self.mergedPoints(batch) {
                            self.points = merged
                        }
                    }
                }
                // Draining the inbox starts an update. Subscribers may still be
                // processing it while the reader fills the inbox again.
                readAhead += 1
                if readAhead == LivelineDataStreamInbox.limit {
                    await flush?.value
                    readAhead = 0
                }
            }
        } catch {
            await flush?.value
            throw error
        }
        await flush?.value
    }
    #endif

    // MARK: - Internals

    /// Merge sorted, unique samples, newer ones winning ties. A nil result
    /// lets each caller decide whether to republish an unchanged snapshot.
    private func mergedPoints(_ batch: [LivelinePoint]) -> [LivelinePoint]? {
        guard let last = batch.last else { return nil }
        let old = points
        let newest = max(last.time, old.last?.time ?? last.time)
        var oldest = retention.map { newest - $0 } ?? -.infinity
        if old.count >= capacity, let first = old.first { oldest = max(oldest, first.time) }
        // Samples behind the window or a full buffer would be trimmed on arrival.
        let batch = batch.drop { $0.time < oldest }
        guard let first = batch.first else { return nil }

        // Only the buffer from the first new sample onwards needs merging.
        let split = insertionIndex(for: first.time, in: old)
        var tail: [LivelinePoint] = []
        tail.reserveCapacity(old.count - split + batch.count)
        var index = split
        var changed = false
        for point in batch {
            while index < old.count, old[index].time < point.time {
                tail.append(old[index])
                index += 1
            }
            if index < old.count, old[index].time == point.time {
                // A replacement can change the sign of zero without changing ==.
                changed = changed || old[index].value.bitPattern != point.value.bitPattern
                    || old[index].time.bitPattern != point.time.bitPattern
                index += 1
            } else {
                changed = true
            }
            tail.append(point)
        }
        guard changed else { return nil }
        tail.append(contentsOf: old[index...])

        let excess = split + tail.count - capacity
        let start = max(excess, insertionIndex(for: oldest, in: old))
        var merged: [LivelinePoint] = []
        merged.reserveCapacity(split + tail.count - start)
        merged.append(contentsOf: old[min(start, split)..<split])
        merged.append(contentsOf: tail[max(start - split, 0)...])
        return merged
    }

    /// First index whose time is greater than or equal to `time`.
    private func insertionIndex(for time: TimeInterval, in points: [LivelinePoint]) -> Int {
        var lower = 0
        var upper = points.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if points[middle].time < time {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower
    }

    private func trim() {
        if let retention, let newest = points.last?.time {
            let oldest = newest - retention
            if let first = points.first, first.time < oldest {
                let index = insertionIndex(for: oldest, in: points)
                if index > 0 {
                    points.removeFirst(index)
                }
            }
        }
        if points.count > capacity {
            points.removeFirst(points.count - capacity)
        }
    }

    private static func normalizedCapacity(_ capacity: Int) -> Int {
        max(capacity, 1)
    }

    private static func normalizedRetention(_ retention: TimeInterval?) -> TimeInterval? {
        retention.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}

#if compiler(>=6.0)
/// Samples read from a transferable feed and not yet appended.
private final class LivelineDataStreamInbox: @unchecked Sendable {
    /// Maximum reads between waits for the main actor.
    static let limit = 4_096

    private let lock = NSLock()
    private var samples: [LivelinePoint] = []

    /// Returns true for the first arrival, which must schedule the flush.
    func add(_ point: LivelinePoint) -> Bool {
        lock.withLock {
            samples.append(point)
            return samples.count == 1
        }
    }

    func drain() -> [LivelinePoint] {
        lock.withLock {
            defer { samples = [] }
            return samples
        }
    }
}
#endif
