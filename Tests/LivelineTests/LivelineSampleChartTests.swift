#if os(macOS)
import AppKit
#endif
#if canImport(Accessibility)
import Accessibility
#endif
import SwiftUI
import XCTest
@testable import Liveline

final class LivelineSampleChartTests: XCTestCase {
    private var series: [LivelineDistributionSeries] {
        [.init(id: "a", label: "Alpha", values: [3, 1, 2, 2]),
         .init(id: "empty", label: "Empty", values: []),
         .init(id: "b", label: "Beta", values: [1, 4, 4])]
    }

    private func layout(rtl: Bool = false) -> LivelineLayout {
        .init(size: CGSize(width: 360, height: 240),
              padding: .init(top: 20, right: 20, bottom: 20, left: 20),
              minValue: 0, maxValue: 1, leftEdge: 0, rightEdge: 1, isRTL: rtl)
    }

    func testCumulativeTiesProduceExactRightContinuousSteps() {
        let steps = LivelineSampleChartGeometry.cumulative([3, 1, 2, 2, .nan, .infinity])
        XCTAssertEqual(steps.map(\.value), [1, 2, 3])
        XCTAssertEqual(steps.map(\.count), [1, 2, 1])
        XCTAssertEqual(steps.map(\.probability), [0.25, 0.75, 1])
        let body = CGRect(x: 0, y: 0, width: 100, height: 100)
        let vertices = LivelineSampleChartGeometry.stepVertices(steps, domain: 1...3, body: body, rtl: false)
        XCTAssertEqual(vertices, [
            CGPoint(x: 0, y: 100), CGPoint(x: 0, y: 100), CGPoint(x: 0, y: 75),
            CGPoint(x: 50, y: 75), CGPoint(x: 50, y: 25),
            CGPoint(x: 100, y: 25), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 0),
        ])
        XCTAssertTrue(zip(vertices, vertices.dropFirst()).allSatisfy { $0.x == $1.x || $0.y == $1.y })
    }

    func testDomainsPreserveTinyAndExtremeSamplesWithoutInventedTime() {
        let body = CGRect(x: 20, y: 10, width: 200, height: 100)
        for values in [[1e-100, 2e-100, 3e-100], [-Double.greatestFiniteMagnitude, 0, Double.greatestFiniteMagnitude]] {
            let source = [LivelineDistributionSeries(id: "x", label: "X", values: values)]
            let domain = LivelineSampleChartGeometry.domain(source)
            let xs = values.map { LivelineSampleChartGeometry.x($0, domain: domain, body: body, rtl: false) }
            XCTAssertEqual(xs, [20, 120, 220])
            XCTAssertEqual(values.map { LivelineSampleChartGeometry.x($0, domain: domain, body: body, rtl: true) }, [220, 120, 20])
        }
        XCTAssertEqual(LivelineSampleChartGeometry.x(5, domain: 5...5, body: body, rtl: false), 120)
    }

    func testStripDotsAreActualDeterministicSamplesInsideTheirRows() {
        let style = LivelineStripPlotStyle(pointRadius: 12, jitter: 1)
        let body = LivelineSampleChartGeometry.body(layout: layout(), textScale: .standard, leftGutter: 80, inset: 12)
        let marks = LivelineSampleChartGeometry.stripMarks(series: series, style: style, body: body, rtl: false)
        XCTAssertEqual(marks, LivelineSampleChartGeometry.stripMarks(series: series, style: style, body: body, rtl: false))
        XCTAssertEqual(marks.map(\.value), [3, 1, 2, 2, 1, 4, 4])
        XCTAssertEqual(marks.map(\.group), [0, 0, 0, 0, 1, 1, 1])
        XCTAssertNotEqual(marks[2].center.y, marks[3].center.y)
        let plot = LivelineRenderer.advancedPlotRect(layout())
        for mark in marks {
            XCTAssertGreaterThanOrEqual(mark.center.x - mark.radius, plot.minX)
            XCTAssertLessThanOrEqual(mark.center.x + mark.radius, plot.maxX)
            XCTAssertGreaterThanOrEqual(mark.center.y - mark.radius, plot.minY)
            XCTAssertLessThanOrEqual(mark.center.y + mark.radius, plot.maxY)
            let rowLower = body.minY + CGFloat(mark.group) * body.height / 2
            XCTAssertGreaterThanOrEqual(mark.center.y - mark.radius, rowLower)
            XCTAssertLessThanOrEqual(mark.center.y + mark.radius, rowLower + body.height / 2)
        }
    }

    func testInvalidMutableInputsAreNormalizedAndEmptyContentStaysEmpty() {
        var unsafe = LivelineDistributionSeries(id: "unsafe", label: "Unsafe", values: [])
        unsafe.values = [.nan, .infinity, -.infinity]
        for content in [LivelineAdvancedChartContent.ecdf([unsafe], .init(lineWidth: .nan)),
                        .stripPlot([unsafe], .init(pointRadius: .infinity, jitter: .nan, opacity: .nan))] {
            let normalized = content.normalized()
            XCTAssertTrue(normalized.isEmpty)
            XCTAssertEqual(normalized.accessibilityEntryCount, 0)
            XCTAssertEqual(normalized.prepared(leftEdge: 0, rightEdge: 1, configuration: .init()).primaryValue, 0)
            XCTAssertTrue(LivelineAdvancedAudioGraph.make(content: normalized, visibleRange: nil).series.allSatisfy { $0.points.isEmpty })
            XCTAssertFalse(normalized.semantics().capabilities.usesTimeAxis)
            XCTAssertNil(normalized.semantics().latestTime)
        }
    }

    func testHoverUsesIdenticalSettledGeometryInRTLAndDynamicType() throws {
        let scale = LivelineTextScale(factor: LivelineTextScale.maximumFactor)
        for rtl in [false, true] {
            let layout = layout(rtl: rtl)
            let palette = LivelinePalette.resolve(accent: .blue, mode: .dark, lineWidth: 2)
            let stripStyle = LivelineStripPlotStyle()
            let stripBody = LivelineSampleChartGeometry.body(layout: layout, textScale: scale, leftGutter: scale.scaled(82), inset: stripStyle.resolvedPointRadius)
            let marks = LivelineSampleChartGeometry.stripMarks(series: series, style: stripStyle, body: stripBody, rtl: rtl)
            let stripTargets = LivelineAdvancedInteractionBuilder.targets(content: .stripPlot(series, stripStyle), layout: layout,
                palette: palette, configuration: .init(), targetLocation: nil, textScale: scale)
            XCTAssertEqual(stripTargets.map { $0.selection.anchor }, marks.map(\.center))
            XCTAssertEqual(stripTargets.map { $0.selection.hover.value }, marks.map(\.value))
            XCTAssertEqual(Set(stripTargets.map { $0.selection.hover.time }).count, marks.count)
            let ecdfStyle = LivelineECDFStyle()
            let ecdfBody = LivelineSampleChartGeometry.ecdfBody(layout: layout, textScale: scale, style: ecdfStyle, count: 2)
            let ecdfTargets = LivelineAdvancedInteractionBuilder.targets(content: .ecdf(series, ecdfStyle), layout: layout,
                palette: palette, configuration: .init(), targetLocation: nil, textScale: scale)
            XCTAssertEqual(ecdfTargets.count, 5)
            XCTAssertEqual(ecdfTargets[1].selection.hover.time, 2)
            XCTAssertEqual(ecdfTargets[1].selection.hover.value, 0.75)
            XCTAssertEqual(ecdfTargets[1].selection.anchor.y, ecdfBody.maxY - ecdfBody.height * 0.75)
            XCTAssertTrue(ecdfTargets[1].selection.rows.contains { $0.label == LivelineStrings.labelCumulativeProbability && $0.value == "75.0%" })
        }
    }

    func testAccessibilityAndAudioDescribeSamplesAndCumulativeProbabilities() {
        let ecdf = LivelineAdvancedChartContent.ecdf(series, .init())
        XCTAssertEqual(ecdf.accessibilityEntryCount, 5)
        XCTAssertEqual(ecdf.accessibilityEntries(formatValue: { String($0) }, formatTime: { _ in "WRONG TIME" }).count, 5)
        XCTAssertTrue(ecdf.prepared(leftEdge: 0, rightEdge: 1, configuration: .init()).hasData)
        let ecdfContent = LivelineChartContent.advanced(ecdf)
        let model = LivelineAudioGraphModel.make(content: ecdfContent, semantics: ecdfContent.semantics(), configuration: .init(), hiddenSeries: [], activeWindow: 10, title: "ECDF", summary: "Samples")
        XCTAssertEqual(model.xAxis, .numeric(1...4))
        XCTAssertEqual(model.valueRange, 0...1)
        XCTAssertTrue(model.usesProbabilityAxis)
        XCTAssertEqual(model.valueDescription(0.5, formatValue: { "$" + String($0) }), 0.5.formatted(.percent.precision(.fractionLength(1))))
        XCTAssertEqual(model.series[0].points.map(\.value), [0.25, 0.75, 1])
        XCTAssertFalse(model.series[0].isContinuous, "No Audio Graph interpolation between discrete jumps")
        let strip = LivelineAdvancedChartContent.stripPlot(series, .init())
        XCTAssertEqual(strip.accessibilityEntryCount, 7)
        let stripAudio = LivelineAdvancedAudioGraph.make(content: strip, visibleRange: nil)
        XCTAssertEqual(stripAudio.categoryOrder, ["Alpha", "Beta"])
        XCTAssertEqual(stripAudio.series.flatMap(\.points).map(\.value), [3, 1, 2, 2, 1, 4, 4])
    }

    func testECDFPaintedPlateausAndJumpsAreSelectableInEitherDirection() throws {
        let source = [LivelineDistributionSeries(id: "a", label: "A", values: [1, 2, 3])]
        for rtl in [false, true] {
            let layout = layout(rtl: rtl)
            let targets = LivelineAdvancedInteractionBuilder.targets(content: .ecdf(source, .init()), layout: layout,
                palette: .resolve(accent: .blue, mode: .dark, lineWidth: 2), configuration: .init(), targetLocation: nil, textScale: .standard)
            let snapshot = LivelineInteractionSnapshot(layout: layout, points: [], behavior: .discrete, isEnabled: true, targets: targets)
            let plateau = CGPoint(x: (targets[0].selection.anchor.x + targets[1].selection.anchor.x) / 2, y: targets[0].selection.anchor.y)
            let plateauSelection = try XCTUnwrap(LivelineHoverResolver.resolveSelection(location: plateau, snapshot: snapshot))
            XCTAssertEqual(plateauSelection.hover.value, 1.0 / 3.0)
            XCTAssertEqual(plateauSelection.hover.time, 1)
            let jump = CGPoint(x: targets[1].selection.anchor.x, y: (targets[0].selection.anchor.y + targets[1].selection.anchor.y) / 2)
            let jumpSelection = try XCTUnwrap(LivelineHoverResolver.resolveSelection(location: jump, snapshot: snapshot))
            XCTAssertEqual(jumpSelection.hover.value, 2.0 / 3.0)
            XCTAssertEqual(jumpSelection.hover.time, 2)
        }
    }

    #if canImport(Accessibility)
    func testActualAudioGraphNumericAxisRetainsAllFiniteObservationMagnitudes() throws {
        for values in [[-Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude], [1e-200, 3e-200], [Double.greatestFiniteMagnitude]] {
            let content = LivelineChartContent.advanced(.ecdf([.init(id: "a", label: "A", values: values)], .init()))
            let model = LivelineAudioGraphModel.make(content: content, semantics: content.semantics(), configuration: .init(), hiddenSeries: [], activeWindow: 10, title: "ECDF", summary: "")
            let descriptor = model.makeChartDescriptor(formatValue: { String($0) }, formatTime: { _ in "WRONG TIME" })
            let axis = try XCTUnwrap(descriptor.xAxis as? AXNumericDataAxisDescriptor)
            XCTAssertLessThan(axis.range.lowerBound, axis.range.upperBound)
            for value in values { XCTAssertTrue(axis.range.contains(value)) }
            if values.count > 1 { XCTAssertEqual(axis.range, values.min()!...values.max()!) }
            let yAxis = try XCTUnwrap(descriptor.yAxis as? AXNumericDataAxisDescriptor)
            XCTAssertEqual(yAxis.title, LivelineStrings.labelCumulativeProbability)
            XCTAssertEqual(yAxis.valueDescriptionProvider(0.5), 0.5.formatted(.percent.precision(.fractionLength(1))))
        }
    }
    #endif

    func testCachedCumulativeStatisticsRefreshWhenObservationsChange() {
        let state = LivelineRenderState()
        XCTAssertEqual(state.ecdfSeries(series)[0].steps.last?.value, 3)
        var updated = series
        updated[0].values.append(8)
        XCTAssertEqual(state.ecdfSeries(updated)[0].steps.last?.value, 8)
        XCTAssertEqual(state.ecdfSeries(updated)[0].steps.last?.probability, 1)
    }

    @MainActor
    func testCompactLongLabelAndRTLGeometryStayInsidePlot() throws {
        let longLabel = String(repeating: "Very long category 👩🏽‍💻 ", count: 20)
        let source = [LivelineDistributionSeries(id: "a", label: longLabel, values: [1, 2, 2, 3])]
        for size in [CGSize(width: 120, height: 10), CGSize(width: 80, height: 60), CGSize(width: 160, height: 100), CGSize(width: 360, height: 240)] {
            for rtl in [false, true] {
                var layout = layout(rtl: rtl)
                layout.size = size
                if size.height < 40 { layout.padding = .init(top: 0, right: 0, bottom: 0, left: 0) }
                let scale = LivelineTextScale(factor: LivelineTextScale.maximumFactor)
                let ecdfBody = LivelineSampleChartGeometry.ecdfBody(layout: layout, textScale: scale, style: .init(), count: 1)
                let stripBody = LivelineSampleChartGeometry.body(layout: layout, textScale: scale, leftGutter: scale.scaled(82), inset: 3)
                let plot = LivelineRenderer.advancedPlotRect(layout)
                for body in [ecdfBody, stripBody] {
                    XCTAssertGreaterThanOrEqual(body.minX, plot.minX)
                    XCTAssertLessThanOrEqual(body.maxX, plot.maxX)
                    XCTAssertGreaterThanOrEqual(body.minY, plot.minY)
                    XCTAssertLessThanOrEqual(body.maxY, plot.maxY)
                }
                let marks = LivelineSampleChartGeometry.stripMarks(series: source, style: .init(), body: stripBody, rtl: rtl)
                for mark in marks {
                    XCTAssertGreaterThanOrEqual(mark.center.x - mark.radius, plot.minX)
                    XCTAssertLessThanOrEqual(mark.center.x + mark.radius, plot.maxX)
                    XCTAssertGreaterThanOrEqual(mark.center.y - mark.radius, plot.minY)
                    XCTAssertLessThanOrEqual(mark.center.y + mark.radius, plot.maxY)
                }
                let thickStyle = LivelineECDFStyle(lineWidth: 12, showsLabels: false)
                let thickBody = LivelineSampleChartGeometry.ecdfBody(layout: layout, textScale: scale, style: thickStyle, count: 1)
                let halfStroke = min(thickStyle.resolvedLineWidth, thickBody.width * 0.2, thickBody.height * 0.2) * 0.5
                XCTAssertGreaterThanOrEqual(thickBody.minX - halfStroke, plot.minX)
                XCTAssertLessThanOrEqual(thickBody.maxX + halfStroke, plot.maxX)
                XCTAssertGreaterThanOrEqual(thickBody.minY - halfStroke, plot.minY)
                XCTAssertLessThanOrEqual(thickBody.maxY + halfStroke, plot.maxY)
                let targets = LivelineAdvancedInteractionBuilder.targets(content: .stripPlot(source, .init()), layout: layout,
                    palette: .resolve(accent: .blue, mode: .dark, lineWidth: 2), configuration: .init(), targetLocation: nil, textScale: scale)
                XCTAssertEqual(targets.first?.selection.heading, longLabel)
                if #available(macOS 13, iOS 16, tvOS 16, watchOS 9, *) {
                    let width = max(0, (rtl ? plot.maxX - stripBody.maxX : stripBody.minX - plot.minX) - scale.scaled(5))
                    let renderer = ImageRenderer(content: Canvas { context, _ in
                        let shortened = LivelineRenderer.sampleLabel(longLabel, context: context, font: scale.font(10), width: width)
                        XCTAssertLessThanOrEqual(LivelineRenderer.measureText(shortened, context: context, font: scale.font(10)).width, width)
                    }.frame(width: size.width, height: size.height))
                    renderer.proposedSize = ProposedViewSize(size)
                    XCTAssertNotNil(renderer.cgImage)
                }
            }
        }
    }

    #if os(macOS)
    @MainActor
    func testECDFExportContainsVisibleCumulativeMarks() throws {
        if #available(macOS 13, *) {
            let config = LivelineChartConfiguration(theme: .light, badge: false, pulse: false, paused: true)
            let exporter = LivelineChartImageExporter(size: CGSize(width: 360, height: 240), scale: 1, elapsedTime: 3, backgroundColor: .white, colorScheme: .light)
            let chart = LivelineChart(ecdf: [.init(id: "a", label: "A", values: [1, 2, 2, 3])],
                                     color: .red, style: .init(lineWidth: 3, showsLabels: false, colors: [.red]), configuration: config)
            let png = try XCTUnwrap(exporter.pngData(chart))
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
            var redPixels = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                       color.redComponent > 0.8, color.greenComponent < 0.4, color.blueComponent < 0.4 {
                        redPixels += 1
                    }
                }
            }
            XCTAssertGreaterThan(redPixels, 500, "The staircase must render, rather than a loading placeholder.")
        }
    }
    #endif

    @MainActor
    func testBothFamiliesExportStableStandardAndDitherFrames() throws {
        if #available(macOS 13, iOS 16, tvOS 16, watchOS 9, *) {
            for style in [LivelineChartStyle.standard, .dither(.init(animated: false))] {
                let configuration = LivelineChartConfiguration(style: style, badge: false, pulse: false, paused: true, randomSeed: 42)
                let exporter = LivelineChartImageExporter(size: CGSize(width: 360, height: 240), scale: 1, elapsedTime: 3)
                for chart in [LivelineChart(ecdf: series, configuration: configuration), LivelineChart(stripPlot: series, configuration: configuration)] {
                    let png = try XCTUnwrap(exporter.pngData(chart))
                    XCTAssertGreaterThan(png.count, 1000)
                    XCTAssertEqual(png, exporter.pngData(chart))
                }
            }
        }
    }
}
