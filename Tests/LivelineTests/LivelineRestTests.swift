import SwiftUI
import XCTest
@testable import Liveline

final class LivelineRestTests: XCTestCase {
    func testContinuousEffectsNeverRest() {
        let configurations: [LivelineChartConfiguration] = [
            .init(loading: true),
            .init(style: .dither()),
            .init(orderbook: .init(bids: [], asks: [])),
            .init(degen: .init()),
            .init(activePoint: .init(time: 10)),
        ]
        for configuration in configurations {
            let policy = LivelineMotionPolicy.resolve(
                configuration: configuration, capabilities: .line, reduceMotion: false
            )
            XCTAssertTrue(policy.repeatsForever)
        }
        XCTAssertTrue(LivelineMotionPolicy.resolve(
            configuration: .init(), capabilities: .line, reduceMotion: false, snapshotElapsedTime: 0
        ).repeatsForever)
        XCTAssertFalse(LivelineMotionPolicy.resolve(
            configuration: .init(fadeEffects: true), capabilities: .line, reduceMotion: false
        ).repeatsForever)
    }

    func testRestCountsRenderedTimeAndWakeSkipsTheIdleGap() {
        let state = LivelineRenderState()
        let first = state.wake(at: 0)
        _ = state.frame(for: 0, isPaused: false)
        _ = state.frame(for: 60, isPaused: false)
        XCTAssertGreaterThan(state.restDelay, 2.9)
        state.keepMoving()
        XCTAssertEqual(state.restDelay, 3)
        for frame in 1...61 {
            _ = state.frame(for: 60 + Double(frame) / 20, isPaused: false)
        }
        XCTAssertEqual(state.restDelay, 0)
        state.isResting = true
        XCTAssertNotEqual(state.wake(at: 600), first)
        XCTAssertFalse(state.isResting)
        XCTAssertEqual(state.restDelay, 3)
        let timestamp = state.frameTimestamp(63)
        XCTAssertEqual(timestamp, 600)
        XCTAssertEqual(state.peekDeltaMilliseconds(for: timestamp, isPaused: false), 16.667)
        XCTAssertEqual(state.frame(for: timestamp, isPaused: false).deltaMilliseconds, 16.667)
        _ = state.wake(at: 600.01)
        XCTAssertEqual(state.frame(for: 600.01, isPaused: false).deltaMilliseconds, 10, accuracy: 0.001)
    }

    func testPanDuringRestUsesTheCurrentLiveEdgeAndPreservesItsBuffer() {
        let state = LivelineRenderState()
        state.isResting = true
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
            frozen: Double? = nil
        ) throws -> Int {
            let state = LivelineRenderState()
            let semantics = content.semantics(hiddenSeries: [], activeWindow: 10)
            let motion = LivelineMotionPolicy.resolve(
                configuration: configuration, capabilities: semantics.capabilities, reduceMotion: false
            )
            let count = DrawCount()
            let canvas = Canvas { context, size in
                while count.frames < 100, state.restDelay > 0 {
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
