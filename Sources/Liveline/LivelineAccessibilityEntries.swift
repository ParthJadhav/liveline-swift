/// Every datum VoiceOver can inspect. Counting and moving the index never
/// call a formatter. Each entry gets its wording on the first read.
///
/// Equality formats both sides in full, so keep it out of rendering paths.
struct LivelineAccessibilityEntries: RandomAccessCollection, Equatable {
    typealias Indices = Range<Int>

    private struct Section {
        var start: Int
        var entry: (Int, LivelineChartFormatting) -> LivelineAccessibilityEntry
    }

    /// Keep the first reading across frames and return visits, even when a
    /// formatter reads mutable state. Space scales with visited entries.
    private final class Memo {
        var visited: [Int: LivelineAccessibilityEntry] = [:]
    }

    // Sections receive these at read time so the render cache can keep the
    // data and visited strings without keeping the caller's closures alive.
    var formatting = LivelineChartFormatting()
    private var sections: [Section] = []
    private var memo = Memo()
    private(set) var count = 0

    init() {}

    /// `entry` receives the datum's index within `data`.
    mutating func append<Datum>(
        _ data: [Datum],
        entry: @escaping (Int, Datum, LivelineChartFormatting) -> LivelineAccessibilityEntry
    ) {
        guard !data.isEmpty else { return }
        // Copies share a memo until one of them grows.
        if !isKnownUniquelyReferenced(&memo) { memo = Memo() }
        sections.append(Section(start: count) { entry($0, data[$0], $1) })
        count += data.count
    }

    var startIndex: Int { 0 }
    var endIndex: Int { count }

    subscript(position: Int) -> LivelineAccessibilityEntry {
        precondition(indices.contains(position), "Accessibility entry index out of range")
        if let entry = memo.visited[position] { return entry }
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
        let section = sections[low]
        let entry = section.entry(position - section.start, formatting)
        memo.visited[position] = entry
        return entry
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.count == rhs.count && (lhs.memo === rhs.memo || lhs.elementsEqual(rhs))
    }
}
