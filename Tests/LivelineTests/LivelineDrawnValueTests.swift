#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import Liveline

/// Reads drawn pixels back and checks that they sit where the data says.
@available(macOS 13, *)
final class LivelineDrawnValueTests: XCTestCase {
    private final class Drawn {
        var layout: LivelineLayout!
        var grid: [Double] = []
    }

    @MainActor
    private func draw(
        _ content: LivelineChartContent,
        frozenRightEdge: Double? = nil,
        now: Double,
        height: Double = 220,
        state: LivelineRenderState = .init()
    ) throws -> (drawn: Drawn, image: NSBitmapImageRep) {
        let drawn = Drawn()
        let content = content.normalized()
        var config = LivelineChartConfiguration(theme: .light, style: .standard)
        config.zoomAndPan = true
        config.badge = true
        let view = Canvas { context, size in
            LivelineRenderer.draw(context: &context, state: state, input: .init(
                content: content, semantics: content.semantics(activeWindow: 30), accent: .blue, configuration: config,
                motion: .init(isPaused: false, requiresTimeline: false, settlesImmediately: true),
                activeWindow: 30, frozenRightEdge: frozenRightEdge, hiddenSeries: [], hoverLocation: nil,
                timestamp: now, size: size
            ))
            drawn.layout = state.interactionSnapshot?.layout
            drawn.grid = state.gridLabelAlphas.keys.sorted()
        }
        .frame(width: 360, height: height)
        .background(Color.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        return (drawn, NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)))
    }

    /// Rows where the series color was drawn in the column showing `time`.
    private func lineRows(_ image: NSBitmapImageRep, _ layout: LivelineLayout, at time: Double) -> [Int] {
        let x = Int(layout.x(for: time))
        return (0..<image.pixelsHigh).filter { y in
            guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
            return color.blueComponent - color.redComponent > 0.6
        }
    }

    @MainActor
    func testPanningBackDoesNotDrawTheLiveValueOnOldSamples() throws {
        // 10 until t=90, then 100. Every sample in the panned window is 10.
        let data = stride(from: 0.0, through: 100, by: 4).map { LivelinePoint(time: $0, value: $0 < 90 ? 10 : 100) }
        let contents: [LivelineChartContent] = [
            .line(data: data, value: 100),
            .series([LivelineSeries(id: "a", data: data, value: 100, color: .blue)]),
        ]
        for content in contents {
            let (drawn, image) = try draw(content, frozenRightEdge: 58, now: 100)
            let expected = drawn.layout.y(for: 10)
            // 56 is the last visible sample, so 57 also proves the line reaches the edge.
            for time in [40.0, 52, 55, 57] {
                let rows = lineRows(image, drawn.layout, at: time)
                XCTAssertFalse(rows.isEmpty, "no line at t=\(time)")
                XCTAssertGreaterThan(CGFloat(rows.min() ?? 0), expected - 8, "the line left 10 at t=\(time)")
            }
        }

        // At the live edge the tip still carries the live value.
        let live = try draw(contents[0], now: 100)
        let tip = lineRows(live.image, live.drawn.layout, at: 99)
        XCTAssertLessThan(CGFloat(try XCTUnwrap(tip.min())), live.drawn.layout.y(for: 90))
    }

    @MainActor
    func testVerySmallValuesUseThePlotHeight() throws {
        let data = (0...30).map { LivelinePoint(time: Double($0), value: 0.00002 + 0.00001 * sin(Double($0) / 3)) }
        let layout = try XCTUnwrap(draw(.line(data: data, value: data[30].value), now: 30).drawn.layout)
        let rows = data.map { layout.y(for: $0.value) }
        XCTAssertGreaterThan(try XCTUnwrap(rows.max()) - XCTUnwrap(rows.min()), layout.chartHeight * 0.5)
    }

    @MainActor
    func testGridReachesTheTopWhileALiveValueClimbs() throws {
        for height in [400.0, 600, 1_000] {
            let state = LivelineRenderState()
            for top in [50.0, 100, 130, 160, 175] {
                let data = (0...30).map { LivelinePoint(time: Double($0), value: Double($0) / 30 * top) }
                let drawn = try draw(.line(data: data, value: top), now: 30, height: height, state: state).drawn
                let highest = try XCTUnwrap(drawn.grid.max())
                XCTAssertLessThanOrEqual(
                    drawn.layout.maxValue - highest, state.gridInterval,
                    "no grid line above \(highest) of \(drawn.layout.maxValue) at \(height)pt"
                )
            }
        }
    }
}
#endif
