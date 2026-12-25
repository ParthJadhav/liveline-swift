/// Every datum VoiceOver can inspect, formatted when it is read. Counting and
/// stepping through a dense chart never call a formatter.
///
/// Equality formats both sides in full, so keep it out of rendering paths.
struct LivelineAccessibilityEntries: RandomAccessCollection, Equatable {
    typealias Indices = Range<Int>

    private struct Section {
        var start: Int
        var entry: (Int) -> LivelineAccessibilityEntry
    }

    /// The last entry read. A live chart reads the selected one again every
    /// frame, and some entries sort their samples to describe them.
    private final class Memo {
        var index: Int?
        var entry = LivelineAccessibilityEntry(id: "", label: "", value: "")
    }

    private var sections: [Section] = []
    private var memo = Memo()
    private(set) var count = 0

    init() {}

    init<Datum>(
        _ data: [Datum],
        entry: @escaping (Int, Datum) -> LivelineAccessibilityEntry
    ) {
        append(data, entry: entry)
    }

    /// `entry` receives the datum's index within `data`.
    mutating func append<Datum>(
        _ data: [Datum],
        entry: @escaping (Int, Datum) -> LivelineAccessibilityEntry
    ) {
        guard !data.isEmpty else { return }
        // Copies share a memo until one of them grows.
        if !isKnownUniquelyReferenced(&memo) { memo = Memo() }
        sections.append(Section(start: count) { entry($0, data[$0]) })
        count += data.count
    }

    var startIndex: Int { 0 }
    var endIndex: Int { count }

    subscript(position: Int) -> LivelineAccessibilityEntry {
        precondition(indices.contains(position), "Accessibility entry index out of range")
        if memo.index == position { return memo.entry }
        var low = 0
        var high = sections.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if sections[middle].start <= position {
                low = middle
            } else {
                high = middle - 1
            }
        }
        let entry = sections[low].entry(position - sections[low].start)
        memo.entry = entry
        memo.index = position
        return entry
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.count == rhs.count && (lhs.memo === rhs.memo || lhs.elementsEqual(rhs))
    }
}
