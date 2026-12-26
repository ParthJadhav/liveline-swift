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

    /// Keep first readings even when formatters read mutable state. Compact
    /// small groups independently so a swipe never has to copy the whole chart.
    private final class Memo {
        private static let pageSize = 256
        // A live update usually needs just the selected entry. Keep it inline
        // so this path allocates neither a page nor a dictionary buffer.
        private var first: (index: Int, entry: LivelineAccessibilityEntry)?
        private var pages: [Int: Page] = [:]

        private struct Page {
            var sparse: [Int: LivelineAccessibilityEntry] = [:]
            var dense: [LivelineAccessibilityEntry?] = []

            func entry(at offset: Int) -> LivelineAccessibilityEntry? {
                dense.isEmpty ? sparse[offset] : dense[offset]
            }

            mutating func record(_ entry: LivelineAccessibilityEntry, at offset: Int) {
                if dense.isEmpty {
                    // At half occupancy an indexed array saves the keys and
                    // spare capacity of a growing dictionary.
                    if sparse.count < Memo.pageSize / 2 {
                        sparse[offset] = entry
                        return
                    }
                    dense = Array(repeating: nil, count: Memo.pageSize)
                    for (key, value) in sparse { dense[key] = value }
                    sparse = [:]
                }
                dense[offset] = entry
            }
        }

        func copy() -> Memo {
            let copy = Memo()
            copy.first = first
            copy.pages = pages
            return copy
        }

        func entry(at index: Int) -> LivelineAccessibilityEntry? {
            guard let first else { return nil }
            if index == first.index { return first.entry }
            return pages[index / Self.pageSize]?.entry(at: index % Self.pageSize)
        }

        func record(_ entry: LivelineAccessibilityEntry, at index: Int) {
            guard first != nil else {
                first = (index, entry)
                return
            }
            pages[index / Self.pageSize, default: Page()].record(entry, at: index % Self.pageSize)
        }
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
        // Preserve first readings, but keep newly appended sections independent.
        if !isKnownUniquelyReferenced(&memo) { memo = memo.copy() }
        sections.append(Section(start: count) { entry($0, data[$0], $1) })
        count += data.count
    }

    var startIndex: Int { 0 }
    var endIndex: Int { count }

    subscript(position: Int) -> LivelineAccessibilityEntry {
        precondition(indices.contains(position), "Accessibility entry index out of range")
        if let entry = memo.entry(at: position) { return entry }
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
        memo.record(entry, at: position)
        return entry
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.count == rhs.count && (lhs.memo === rhs.memo || lhs.elementsEqual(rhs))
    }
}
