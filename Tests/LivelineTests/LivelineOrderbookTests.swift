import XCTest
@testable import Liveline

final class LivelineOrderbookTests: XCTestCase {
    private func levels(_ sizes: [Double]) -> [LivelineOrderbookLevel] {
        sizes.map { LivelineOrderbookLevel(price: 100, size: $0) }
    }

    func testSummaryTracksInteriorEditsAndReleasesReplacedBooks() throws {
        let state = LivelineRenderState()
        var book = LivelineOrderbookData(bids: levels([1, 2, 3]), asks: levels([4, 5, 6]))
        weak var previous = state.orderbookSummary(for: book)
        XCTAssertNotNil(previous)
        XCTAssertTrue(previous === state.orderbookSummary(for: book))

        book.bids[1].size = 12
        XCTAssertEqual(state.orderbookSummary(for: book)?.bidTotal, 16)
        XCTAssertNil(previous)
        previous = state.orderbookSummary
        XCTAssertEqual(previous?.askTotal, 15)
        XCTAssertEqual(previous?.maxSize, 12)

        book.asks[1].size = 25
        let edited = try XCTUnwrap(state.orderbookSummary(for: book))
        XCTAssertNil(previous)
        XCTAssertEqual(edited.askTotal, 35)
        XCTAssertEqual(edited.totalWeight, 51)
        XCTAssertEqual(edited.maxSize, 25)
        XCTAssertEqual(edited.pick(randomUnit: 0.5).size, 25)

        XCTAssertNil(state.orderbookSummary(for: .init(bids: [], asks: [])))
        XCTAssertNil(state.orderbookSummary)
        XCTAssertNotNil(state.orderbookSummary(for: book))
        state.reconcile(identity: LivelineChartIdentity(kind: .bars), anchorValue: 0, window: 60)
        XCTAssertNil(state.orderbookSummary)
    }

    func testSeededPicksVisitBidsThenAsksAndIncludeExactBoundary() throws {
        let state = LivelineRenderState()
        let book = LivelineOrderbookData(bids: levels([1, 2]), asks: levels([3, 4]))
        let summary = try XCTUnwrap(state.orderbookSummary(for: book))
        XCTAssertEqual(summary.pick(randomUnit: 0).size, 1)
        XCTAssertTrue(summary.pick(randomUnit: 0.3).isBid)
        XCTAssertFalse(summary.pick(randomUnit: 0.3.nextUp).isBid)
        for expected in [4.0, 3, 4, 4, 2, 3, 2, 4] {
            let pick = summary.pick(randomUnit: state.nextRandom(seed: 42))
            XCTAssertEqual(pick.size, expected)
            XCTAssertEqual(pick.isBid, expected <= 2)
        }
    }

    func testRoundingRemainderFallsBackToFirstLevelEvenWithoutBids() throws {
        let book = LivelineOrderbookData(bids: levels([1]), asks: levels([0.1, 0.1, 0.1]))
        let summary = try XCTUnwrap(LivelineOrderbookSummary(book))
        XCTAssertNotEqual(summary.totalWeight, summary.bidTotal + summary.askTotal)
        // Subtracting these four sizes from the near-end draw leaves a
        // positive remainder. The first level wins even on a one-sided book.
        let pick = summary.pick(randomUnit: 1.0.nextDown)
        XCTAssertTrue(pick.isBid)
        XCTAssertEqual(pick.size, 1)

        let asks = LivelineOrderbookData(bids: [], asks: book.bids + book.asks)
        let asksOnly = try XCTUnwrap(LivelineOrderbookSummary(asks))
        let ask = asksOnly.pick(randomUnit: 1.0.nextDown)
        XCTAssertFalse(ask.isBid)
        XCTAssertEqual(ask.size, 1)
    }
}
