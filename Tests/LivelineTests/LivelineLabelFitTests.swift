#if os(macOS)
import SwiftUI
import XCTest
@testable import Liveline

/// Labels drawn on a mark are shortened to it.
@available(macOS 13, *)
@MainActor
final class LivelineLabelFitTests: XCTestCase {
    private let font = Font.system(size: 10, weight: .semibold)

    private func withContext(_ body: @escaping (GraphicsContext) -> Void) {
        let ran = expectation(description: "drawn")
        ran.assertForOverFulfill = false
        _ = ImageRenderer(content: Canvas { context, _ in
            body(context)
            ran.fulfill()
        }.frame(width: 100, height: 100)).cgImage
        wait(for: [ran], timeout: 1)
    }

    func testAFunnelLabelGivesUpItsNameBeforeItsValue() {
        withContext { [font] context in
            func label(_ name: String?, _ value: String?, _ width: CGFloat) -> String? {
                LivelineRenderer.funnelLabel(name: name, value: value, width: width, context: context, font: font)
            }
            XCTAssertEqual(label("Visit", "100", 200), "Visit · 100")
            let shortened = label("Completed registration", "1,234", 90) ?? ""
            XCTAssertTrue(shortened.hasPrefix("C") && shortened.hasSuffix("… · 1,234"), shortened)
            XCTAssertLessThanOrEqual(LivelineRenderer.measureText(shortened, context: context, font: font).width, 91)
            XCTAssertEqual(label("Completed registration", "1,234", 32), "1,234")
            XCTAssertNil(label("Visit", "1,234", 10))
            XCTAssertNil(label("Visit", nil, 10))
            XCTAssertNil(label("Visit", "1", -5))
        }
    }

    func testTheNumberInARingFitsAndDoesNotJitterWhileCounting() {
        withContext { context in
            func size(_ text: String, preferred: CGFloat = 40, width: CGFloat = 100) -> CGFloat {
                LivelineRenderer.fittedFontSize(
                    text, preferred: preferred, minimum: 24, maximumWidth: width, context: context, textScale: .standard
                )
            }
            XCTAssertEqual(size("72"), 40)
            XCTAssertEqual(size("72", preferred: 24, width: 1), 24)
            XCTAssertEqual(size("1111.11"), size("8888.88"))
            XCTAssertLessThan(size("8888.88"), 40)
            XCTAssertEqual(size("1,234,567,890.12"), 24)
        }
    }
}
#endif
