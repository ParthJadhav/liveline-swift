import SwiftUI
import XCTest
@testable import Liveline

final class LivelineRestTests: XCTestCase {
    func testRestRequiresOptInAndAnAnimatedTimeline() {
        var configuration = LivelineChartConfiguration()
        func policy(reduceMotion: Bool = false, export: Bool = false) -> LivelineMotionPolicy {
            LivelineMotionPolicy.resolve(
                configuration: configuration.normalizedForRendering(), capabilities: .line,
                reduceMotion: reduceMotion, rendersSettledFrame: export
            )
        }
        XCTAssertTrue(policy().requiresTimeline)
        XCTAssertFalse(policy().canRest)
        configuration.motion.pausesWhenSettled = true
        XCTAssertTrue(policy().canRest)
        XCTAssertTrue(policy().requiresTimeline)
        XCTAssertFalse(policy().settlesImmediately)
        XCTAssertFalse(policy(reduceMotion: true).canRest)
        XCTAssertFalse(policy(export: true).canRest)
        configuration.paused = true
        XCTAssertFalse(policy().canRest)
    }

    func testContinuousEffectsNeverRest() {
        let configurations: [LivelineChartConfiguration] = [
            .init(loading: true),
            .init(style: .dither()),
            .init(orderbook: .init(bids: [], asks: [])),
            .init(degen: .init()),
            .init(activePoint: .init(time: 10)),
        ]
        for var configuration in configurations {
            configuration.motion.pausesWhenSettled = true
            let policy = LivelineMotionPolicy.resolve(
                configuration: configuration, capabilities: .line, reduceMotion: false
            )
            XCTAssertFalse(policy.canRest)
        }
        var configuration = LivelineChartConfiguration(fadeEffects: true)
        configuration.motion.pausesWhenSettled = true
        XCTAssertFalse(LivelineMotionPolicy.resolve(
            configuration: configuration, capabilities: .line, reduceMotion: false, snapshotElapsedTime: 0
        ).canRest)
        XCTAssertTrue(LivelineMotionPolicy.resolve(
            configuration: configuration, capabilities: .line, reduceMotion: false
        ).canRest)
    }

    private func settle(_ state: LivelineRenderState, startingAt start: Double) {
        for frame in 0...61 {
            _ = state.frame(for: start + Double(frame) / 20, isPaused: false)
        }
        XCTAssertEqual(state.restDelay, 0)
    }

    func testLayoutAloneWakesTheChartAndIdenticalLayoutPreservesRest() throws {
        let state = LivelineRenderState()
        let input = state.nextTimelineInput()
        let small = CGSize(width: 200, height: 150)
        let large = CGSize(width: 400, height: 150)
        let first = try XCTUnwrap(state.updateTimeline(input: input, size: small, at: 0))
        settle(state, startingAt: 0)
        XCTAssertTrue(state.rest(ifCurrent: first))
        XCTAssertEqual(state.updateTimeline(input: input, size: small, at: 5), first)
        XCTAssertTrue(state.isResting)
        let second = try XCTUnwrap(state.updateTimeline(input: input, size: large, at: 6))
        XCTAssertNotEqual(second, first)
        let third = try XCTUnwrap(state.updateTimeline(input: input, size: small, at: 7))
        XCTAssertNotEqual(third, first)
        XCTAssertNotEqual(third, second)
        XCTAssertFalse(state.isResting)
        XCTAssertEqual(state.restDelay, 3)
    }

    func testOldDeadlineCannotPauseNewInputOrAnActiveChart() throws {
        let state = LivelineRenderState()
        let first = try XCTUnwrap(state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 0))
        settle(state, startingAt: 0)
        let second = try XCTUnwrap(state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 4))
        XCTAssertFalse(state.rest(ifCurrent: second))
        settle(state, startingAt: 4)
        XCTAssertFalse(state.rest(ifCurrent: first))
        XCTAssertTrue(state.rest(ifCurrent: second))

        // An interaction, continuous effect or switch to a static canvas
        // withdraws the deadline and wakes the same render state.
        XCTAssertNil(state.updateTimeline(input: nil, size: .zero, at: 100))
        XCTAssertFalse(state.isResting)
        XCTAssertNil(state.lastTimestamp)
        XCTAssertFalse(state.rest(ifCurrent: second))
        for frame in 0...100 {
            _ = state.frame(for: 100 + Double(frame) / 20, isPaused: false)
        }
        XCTAssertEqual(state.restDelay, 3)
        let third = try XCTUnwrap(state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 106))
        settle(state, startingAt: 106)
        XCTAssertFalse(state.rest(ifCurrent: second))
        XCTAssertTrue(state.rest(ifCurrent: third))
    }

    func testRepeatedCachedDatesCannotRewindOrFastForwardAResumedClock() throws {
        for now in [10.0, 600.0] {
            let state = LivelineRenderState()
            let token = try XCTUnwrap(state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 100))
            settle(state, startingAt: 100)
            XCTAssertTrue(state.rest(ifCurrent: token))
            let cached = try XCTUnwrap(state.lastTimestamp)
            _ = state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: now)
            // Two cached dates followed by a tick older than the last draw.
            for (index, date) in [cached, cached, now + 0.005, now + 0.03].enumerated() {
                let current = now + Double(index) / 100
                let timestamp = state.frameTimestamp(date, now: current)
                XCTAssertEqual(timestamp, current)
                let frame = state.frame(for: timestamp, isPaused: false)
                XCTAssertEqual(frame.deltaMilliseconds, index == 0 ? 16.667 : 10, accuracy: 0.001)
            }
            XCTAssertEqual(state.frameTimestamp(now + 0.04, now: now + 0.05), now + 0.04)
        }
    }

    func testRestCountsRenderedTimeAndWakeSkipsTheIdleGap() throws {
        let state = LivelineRenderState()
        let first = try XCTUnwrap(state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 0))
        _ = state.frame(for: 0, isPaused: false)
        _ = state.frame(for: 60, isPaused: false)
        XCTAssertGreaterThan(state.restDelay, 2.9)
        state.keepMoving()
        XCTAssertEqual(state.restDelay, 3)
        settle(state, startingAt: 60)
        XCTAssertTrue(state.rest(ifCurrent: first))
        XCTAssertNotEqual(state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 600), first)
        XCTAssertFalse(state.isResting)
        XCTAssertEqual(state.restDelay, 3)
        let timestamp = state.frameTimestamp(63, now: 600)
        XCTAssertEqual(timestamp, 600)
        XCTAssertEqual(state.peekDeltaMilliseconds(for: timestamp, isPaused: false), 16.667)
        XCTAssertEqual(state.frame(for: timestamp, isPaused: false).deltaMilliseconds, 16.667)
        _ = state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 600.01)
        XCTAssertEqual(state.frame(for: 600.01, isPaused: false).deltaMilliseconds, 10, accuracy: 0.001)
    }

    func testPanDuringRestUsesTheCurrentLiveEdgeAndPreservesItsBuffer() throws {
        let state = LivelineRenderState()
        let token = try XCTUnwrap(state.updateTimeline(input: state.nextTimelineInput(), size: .zero, at: 116))
        settle(state, startingAt: 116)
        XCTAssertTrue(state.rest(ifCurrent: token))
        state.liveRightEdge = 121.5
        state.lastTimestamp = 120
        XCTAssertEqual(state.gestureLiveEdge(latest: 100, window: 30, now: 121), 122.5)
        XCTAssertEqual(state.gestureLiveEdge(latest: 100, window: 30, now: 161), 101.5)
    }
}

#if os(macOS)
@available(macOS 13, *)
extension LivelineRestTests {
    @MainActor
    func testOnlySettledDrawingsCanStopRequestingAnimationFrames() throws {
        let points = (0...10).map { LivelinePoint(time: Double($0), value: Double($0 + 1)) }
        let candles = points.map {
            LivelineCandle(time: $0.time, open: $0.value, high: $0.value + 1, low: $0.value - 1, close: $0.value)
        }
        func candle(live: Bool) -> LivelineChartContent {
            .candle(data: points, value: 11, candles: candles, candleWidth: 1,
                    liveCandle: live ? candles.last : nil, lineData: [], lineValue: nil)
        }
        let line = LivelineChartContent.line(data: points, value: 11)
        let quiet = LivelineChartConfiguration(pulse: false, autoDetectMomentum: false)
        let donut = LivelineChartContent.donut(data: [.init(id: "a", label: "A", value: 3)], style: .init())

        // Drive the renderer at 20 Hz for five seconds or until it can rest.
        // Measure submitted frames, independent of the host's wall clock.
        final class DrawCount { var frames = 0 }
        @MainActor func frames(
            _ content: LivelineChartContent,
            _ configuration: LivelineChartConfiguration = .init(),
            now: Double = 100,
            frozen: Double? = nil,
            optIn: Bool = true
        ) throws -> Int {
            let state = LivelineRenderState()
            var configuration = configuration
            configuration.motion.pausesWhenSettled = optIn
            let semantics = content.semantics(hiddenSeries: [], activeWindow: 10)
            let motion = LivelineMotionPolicy.resolve(
                configuration: configuration, capabilities: semantics.capabilities, reduceMotion: false
            )
            let wake = state.updateTimeline(
                input: motion.canRest ? state.nextTimelineInput() : nil, size: .zero, at: now
            )
            let count = DrawCount()
            let canvas = Canvas { context, size in
                while count.frames < 100 {
                    if let wake, state.rest(ifCurrent: wake) { break }
                    let index = count.frames
                    count.frames += 1
                    LivelineRenderer.draw(context: &context, state: state, input: .init(
                        content: content, semantics: semantics, accent: .blue,
                        configuration: configuration, motion: motion, activeWindow: 10,
                        frozenRightEdge: frozen, hiddenSeries: [], hoverLocation: nil,
                        timestamp: now + Double(index) / 20, size: size
                    ))
                }
            }.frame(width: 180, height: 120)
            _ = try XCTUnwrap(ImageRenderer(content: canvas).cgImage)
            XCTAssertGreaterThan(count.frames, 0)
            return count.frames
        }

        XCTAssertEqual(try frames(candle(live: false), optIn: false), 100)
        XCTAssertEqual(try frames(donut, .init(fadeEffects: true), optIn: false), 100)
        XCTAssertLessThan(try frames(candle(live: false)), 100)
        XCTAssertLessThan(try frames(line, now: 10, frozen: 8), 100)
        XCTAssertLessThan(try frames(donut, .init(fadeEffects: true)), 100)
        XCTAssertLessThan(try frames(line, quiet), 100)
        XCTAssertEqual(try frames(line, quiet, now: 10), 100)
        XCTAssertEqual(try frames(line, quiet, now: 10, frozen: 11), 100)
        XCTAssertEqual(try frames(candle(live: true), quiet), 100)
        XCTAssertEqual(try frames(line, .init(pulse: false, momentum: .up)), 100)
        XCTAssertEqual(try frames(line, .init(autoDetectMomentum: false)), 100)
        XCTAssertEqual(try frames(.line(data: [], value: 0)), 100)
        XCTAssertEqual(try frames(line, .init(loading: true)), 100)
    }
}
#endif
