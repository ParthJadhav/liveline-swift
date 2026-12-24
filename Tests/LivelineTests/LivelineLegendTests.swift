import SwiftUI
import XCTest
@testable import Liveline

final class LivelineLegendTests: XCTestCase {
    private let points = [
        LivelinePoint(time: 1, value: 4),
        LivelinePoint(time: 2, value: 7),
    ]

    func testSeriesItemsKeepIdentityColorAndFallBackToTheIdentifier() {
        let items = LivelineLegendItem.items(series: [
            LivelineSeries(id: "alpha", data: points, value: 7, color: .blue, label: "Alpha"),
            LivelineSeries(id: "beta", data: points, value: 7, color: .orange),
        ])

        XCTAssertEqual(items.map(\.id), ["alpha", "beta"])
        XCTAssertEqual(items.map(\.label), ["Alpha", "beta"])
        XCTAssertEqual(items.map(\.color), [.blue, .orange])
    }

    func testDonutItemsUseTheStylePaletteWhenOneIsSupplied() {
        let categories = [
            LivelineCategoryValue(id: "a", label: "Alpha", value: 6),
            LivelineCategoryValue(id: "b", label: "Beta", value: 4),
            LivelineCategoryValue(id: "c", label: "Gamma", value: 2),
        ]
        let items = LivelineLegendItem.items(
            donut: categories,
            style: LivelineDonutStyle(colors: [.red, .green])
        )

        XCTAssertEqual(items.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(items.map(\.label), ["Alpha", "Beta", "Gamma"])
        // The palette wraps, exactly as the donut renderer wraps it.
        XCTAssertEqual(items.map(\.color), [.red, .green, .red])
    }

    func testDonutItemsFallBackToAccentThenTheBuiltInPalette() {
        let items = LivelineLegendItem.items(
            donut: [
                LivelineCategoryValue(id: "a", label: "Alpha", value: 6),
                LivelineCategoryValue(id: "b", label: "Beta", value: 4),
            ],
            accent: .purple
        )

        XCTAssertEqual(items.first?.color, .purple)
        XCTAssertEqual(items.last?.color, LivelineRenderer.extendedDefaultColors[1])
    }

    func testFunnelAndStackedItemsDeriveLabels() {
        let funnel = LivelineLegendItem.items(funnel: [
            LivelineCategoryValue(id: "visit", label: "Visits", value: 100),
            LivelineCategoryValue(id: "buy", label: "Purchases", value: 10),
        ])
        XCTAssertEqual(funnel.map(\.label), ["Visits", "Purchases"])

        let stacked = LivelineLegendItem.items(stacked: ["Cash", "Credit"], colors: [.mint, .pink])
        XCTAssertEqual(stacked.map(\.label), ["Cash", "Credit"])
        XCTAssertEqual(stacked.map(\.color), [.mint, .pink])
        XCTAssertEqual(Set(stacked.map(\.id)).count, 2)
    }

    func testRadialItemsMatchTheDrawnCategoriesWhenOneIsZero() {
        assertLegendsMatchCharts(
            [
                LivelineCategoryValue(id: "a", label: "Alpha", value: 10),
                LivelineCategoryValue(id: "b", label: "Beta", value: 0),
                LivelineCategoryValue(id: "c", label: "Gamma", value: 5),
            ],
            drawn: ["a", "c"]
        )
    }

    func testFirstDrawnRadialCategoryTakesTheAccentAfterALeadingZero() {
        let categories = [
            LivelineCategoryValue(id: "a", label: "Alpha", value: 0),
            LivelineCategoryValue(id: "b", label: "Beta", value: 10),
            LivelineCategoryValue(id: "c", label: "Gamma", value: 5),
        ]
        assertLegendsMatchCharts(categories, drawn: ["b", "c"])

        XCTAssertEqual(LivelineLegendItem.items(donut: categories, accent: .purple).first?.color, .purple)
        XCTAssertEqual(LivelineLegendItem.items(funnel: categories, accent: .purple).first?.color, .purple)
    }

    func testRadialItemsAreEmptyWhenEveryCategoryIsZero() {
        assertLegendsMatchCharts(
            [
                LivelineCategoryValue(id: "a", label: "Alpha", value: 0),
                LivelineCategoryValue(id: "b", label: "Beta", value: 0),
            ],
            drawn: []
        )
    }

    func testRadialItemsSkipTheRepeatedIdentifiersChartsDrop() {
        assertLegendsMatchCharts(
            [
                LivelineCategoryValue(id: "a", label: "Alpha", value: 10),
                LivelineCategoryValue(id: "a", label: "Alpha again", value: 7),
                LivelineCategoryValue(id: "b", label: "Beta", value: 5),
            ],
            drawn: ["a", "b"]
        )
    }

    func testItemIdentityDefaultsToTheLabel() {
        let item = LivelineLegendItem(label: "Alpha", color: .blue)
        XCTAssertEqual(item.id, "Alpha")
    }

    #if os(macOS)
    @MainActor
    func testLegendRendersInBothAxes() throws {
        let items = LivelineLegendItem.items(series: [
            LivelineSeries(id: "alpha", data: points, value: 7, color: .blue, label: "Alpha"),
            LivelineSeries(id: "beta", data: points, value: 7, color: .orange, label: "Beta"),
        ])

        for axis in LivelineLegendAxis.allCases {
            let legend = LivelineLegend(items: items, axis: axis, theme: .dark)
                .frame(width: 200, height: 80)
            let renderer = ImageRenderer(content: legend)
            renderer.proposedSize = ProposedViewSize(width: 200, height: 80)
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.nsImage, "Failed to render \(axis) legend")
            XCTAssertDrawsContent(image)
        }
    }
    #endif

    /// Checks donut and funnel legends against the segments and stages those
    /// charts draw, with the built-in palette and with a style's own.
    private func assertLegendsMatchCharts(
        _ categories: [LivelineCategoryValue],
        drawn: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let accent = Color.purple
        let palette = LivelinePalette.resolve(accent: accent, mode: .dark, lineWidth: 2)
        let layout = LivelineLayout(
            size: CGSize(width: 320, height: 220),
            padding: LivelineResolvedPadding(top: 20, right: 54, bottom: 28, left: 12),
            minValue: 0,
            maxValue: 10,
            leftEdge: 0,
            rightEdge: 10
        )
        // Charts normalize their content before laying it out.
        let data = LivelineInputNormalizer.categories(categories)

        for colors in [[], [Color.red, .green, .orange]] {
            let donutStyle = LivelineDonutStyle(colors: colors)
            let donut = LivelineLegendItem.items(donut: categories, style: donutStyle, accent: accent)
            let segments = LivelineRenderer.donutGeometry(
                data: data, style: donutStyle, layout: layout, palette: palette, reveal: 1
            ).segments
            XCTAssertEqual(segments.map(\.entry.id), drawn, file: file, line: line)
            XCTAssertEqual(donut.map(\.id), segments.map(\.entry.id), file: file, line: line)
            XCTAssertEqual(donut.map(\.label), segments.map(\.entry.label), file: file, line: line)
            XCTAssertEqual(donut.map(\.color), segments.map(\.color), file: file, line: line)

            let funnelStyle = LivelineFunnelStyle(colors: colors)
            let funnel = LivelineLegendItem.items(funnel: categories, style: funnelStyle, accent: accent)
            let stages = LivelineRenderer.funnelGeometry(
                data: data, style: funnelStyle, layout: layout, palette: palette, reveal: 1
            ).stages
            XCTAssertEqual(stages.map(\.entry.id), drawn, file: file, line: line)
            XCTAssertEqual(funnel.map(\.id), stages.map(\.entry.id), file: file, line: line)
            XCTAssertEqual(funnel.map(\.label), stages.map(\.entry.label), file: file, line: line)
            XCTAssertEqual(funnel.map(\.color), stages.map(\.color), file: file, line: line)
        }
    }
}
