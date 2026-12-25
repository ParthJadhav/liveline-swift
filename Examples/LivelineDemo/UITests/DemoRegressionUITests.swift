import XCTest

final class DemoRegressionUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() {
        app?.terminate()
        app = nil
        super.tearDown()
    }

    func testUnknownStorybookScenarioShowsLaunchFailure() {
        launch(["--storybook-scenario", "does-not-exist"])

        XCTAssertTrue(
            element("storybook-launch-error").existsOrWait(timeout: 5),
            "An unknown Storybook ID must not fall back to the normal app"
        )
    }

    func testMarketClockContinuesDuringScrollTracking() {
        launch(["-live-market-timer-tests"])

        let scroll = app.scrollViews["live-market-test-scroll"]
        XCTAssertTrue(scroll.existsOrWait(timeout: 5))
        let before = diagnosticInt("live-market-update-count")

        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        let end = start.withOffset(CGVector(dx: 0, dy: -60))
        start.press(
            forDuration: 0.1,
            thenDragTo: end,
            withVelocity: .slow,
            thenHoldForDuration: 1.8
        )

        let after = diagnosticInt("live-market-update-count")
        XCTAssertGreaterThanOrEqual(
            after - before,
            2,
            "The common-mode market clock should fire repeatedly during one held scroll gesture"
        )
    }

    func testStorybookDetectsScrollingOnSupportedIOSVersions() throws {
        launch(["-storybook-scroll-tests"])

        let scroll = app.scrollViews["storybook-scroll"]
        let toggle = app.switches["storybook-dither-toggle"]
        XCTAssertTrue(scroll.existsOrWait(timeout: 5))
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in toggle.exists && toggle.isHittable }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        // XCTest can choose a point in the switch's rectangular frame
        // outside its rounded track. Tap the center of the visible control.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // The accessibility value can lag the tap. Verify the switch and the
        // actual animation state before using the counter as a baseline.
        let animated = app.staticTexts["storybook-dither-animated"]
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                toggle.value as? String == "1" && animated.label == "true"
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        XCTAssertEqual(app.staticTexts["storybook-scroll-active"].label, "false")
        let counter = app.staticTexts["storybook-scroll-pause-count"]
        let before = try XCTUnwrap(Int(counter.label))

        scroll.swipeUp(velocity: .slow)

        // A nested waitForExistence inside the predicate consumed the polling
        // budget on busy runners. Read the persistent counter directly.
        let paused = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                guard let count = Int(counter.label) else { return false }
                return count > before
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 5), .completed)
        let resumed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == 'true'"), object: animated
        )
        XCTAssertEqual(XCTWaiter.wait(for: [resumed], timeout: 5), .completed)
    }

    func testStorybookSearchFindsOneNavigableScenario() {
        launch(["--storybook-tab"])

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.existsOrWait(timeout: 5))
        search.tap()
        search.typeText("sankey")

        let filteredCount = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "1 of [0-9]+ scenarios")
        ).firstMatch
        XCTAssertTrue(filteredCount.existsOrWait(timeout: 3))
        let card = element("storybook-card-sankey-basic")
        XCTAssertTrue(card.existsOrWait(timeout: 3))
        XCTAssertFalse(element("storybook-card-line-basic-dark").exists)

        card.tap()
        XCTAssertTrue(app.staticTexts["SwiftUI example"].existsOrWait(timeout: 3))
    }

    func testDitherShowcaseRemainsReachableInLandscape() {
        launch(["--dither-showcase"])
        // Rotate only once the app is running and can acknowledge the change.
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft

        let scroll = app.scrollViews["dither-showcase-scroll"]
        let lastPanel = app.staticTexts["dither-panel-title-radar"]
        XCTAssertTrue(scroll.existsOrWait(timeout: 5))
        let landscape = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                let frame = scroll.frame
                return frame.width > frame.height
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)

        XCTAssertTrue(
            scrollToViewport(lastPanel, in: scroll, maximumSwipes: 8),
            "The final Dither panel should intersect the short landscape viewport"
        )
    }

    func testSpreadChartHasLightAndDarkModeCoverage() {
        launch(["-ui-test-dark-appearance"])

        let scroll = app.scrollViews["live-demo-scroll"]
        let spread = element("live-spread-chart")
        XCTAssertTrue(scroll.existsOrWait(timeout: 5))

        XCTAssertTrue(spread.existsOrWait(timeout: 5))
        XCTAssertEqual(spread.value as? String, "Dark theme")
        XCTAssertTrue(
            scrollToViewport(spread, in: scroll, maximumSwipes: 12),
            "The Spread chart should be reachable in the Live demo"
        )

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Spread chart — Dark appearance"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.terminate()
        launch(["-ui-test-light-appearance"])

        let lightScroll = app.scrollViews["live-demo-scroll"]
        let lightSpread = element("live-spread-chart")
        XCTAssertTrue(lightScroll.existsOrWait(timeout: 5))
        XCTAssertTrue(lightSpread.existsOrWait(timeout: 5))
        XCTAssertEqual(lightSpread.value as? String, "Light theme")
        XCTAssertTrue(
            scrollToViewport(lightSpread, in: lightScroll, maximumSwipes: 12),
            "The Spread chart should be reachable in Light Mode"
        )

        let lightAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        lightAttachment.name = "Spread chart — Light appearance"
        lightAttachment.lifetime = .keepAlways
        add(lightAttachment)
    }

    func testWindowControlsRemainAccessibleAtLargestTextSize() {
        launch([
            "--storybook-scenario",
            "line-show-value-windows",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
        ])

        let control = app.buttons["liveline-window-15s"]
        XCTAssertTrue(control.existsOrWait(timeout: 5))
        XCTAssertEqual(control.label, "15s")
        XCTAssertGreaterThanOrEqual(control.frame.width, 44)
        XCTAssertGreaterThanOrEqual(control.frame.height, 44)

        control.tap()
        XCTAssertEqual(control.value as? String, "Selected")
        XCTAssertTrue(control.isSelected)

        app.terminate()
        launch(["--storybook-scenario", "multi-compact"])

        let alpha = app.buttons["liveline-series-alpha"]
        let beta = app.buttons["liveline-series-beta"]
        let gamma = app.buttons["liveline-series-gamma"]
        XCTAssertTrue(alpha.existsOrWait(timeout: 5))
        XCTAssertEqual(alpha.label, "Alpha")
        XCTAssertEqual(alpha.value as? String, "Visible")
        XCTAssertTrue(alpha.isSelected)

        alpha.tap()
        beta.tap()
        let requiredExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == 'Visible, required'"),
            object: gamma
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [requiredExpectation], timeout: 2),
            .completed
        )
        XCTAssertEqual(alpha.value as? String, "Hidden")
        XCTAssertEqual(beta.value as? String, "Hidden")
        XCTAssertEqual(gamma.value as? String, "Visible, required")
        XCTAssertTrue(gamma.isSelected)

        app.terminate()
        launch(["--storybook-scenario", "candle-mode-controls"])

        let candle = app.buttons["liveline-mode-candle"]
        let line = app.buttons["liveline-mode-line"]
        XCTAssertTrue(candle.existsOrWait(timeout: 5))
        XCTAssertTrue(line.exists)
        XCTAssertEqual(candle.label, "Candle")
        XCTAssertEqual(line.label, "Line")
        XCTAssertEqual(candle.value as? String, "Selected")
        XCTAssertTrue(candle.isSelected)
    }

    private func launch(_ arguments: [String]) {
        app.launchArguments = arguments
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch
    }

    private func scrollToViewport(
        _ element: XCUIElement,
        in scrollView: XCUIElement,
        maximumSwipes: Int
    ) -> Bool {
        for _ in 0..<maximumSwipes {
            if hasMeaningfulIntersection(element, with: scrollView) {
                return true
            }
            scrollView.swipeUp(velocity: .fast)
        }
        return hasMeaningfulIntersection(element, with: scrollView)
    }

    private func hasMeaningfulIntersection(
        _ element: XCUIElement,
        with viewport: XCUIElement
    ) -> Bool {
        guard element.exists, viewport.exists else { return false }

        let elementFrame = element.frame
        let viewportFrame = viewport.frame.insetBy(dx: 0, dy: 8)
        guard
            elementFrame.width > 0,
            elementFrame.height > 0,
            viewportFrame.width > 0,
            viewportFrame.height > 0
        else {
            return false
        }

        let intersection = elementFrame.intersection(viewportFrame)
        return !intersection.isNull
            && intersection.width >= min(44, elementFrame.width)
            && intersection.height >= min(24, elementFrame.height)
    }

    private func diagnosticInt(_ identifier: String) -> Int {
        let diagnostic = app.staticTexts[identifier]
        XCTAssertTrue(diagnostic.existsOrWait(timeout: 2))
        guard let value = Int(diagnostic.label) else {
            XCTFail("Expected integer diagnostic for \(identifier), got \(diagnostic.label)")
            return 0
        }
        return value
    }
}

extension XCUIElement {
    // XCTest waits for its first poll even when the element is already present.
    func existsOrWait(timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }
}
