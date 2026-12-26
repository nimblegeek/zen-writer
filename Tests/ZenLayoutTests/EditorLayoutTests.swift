import XCTest
@testable import ZenLayout

final class EditorLayoutTests: XCTestCase {
    func testPlaceholderUsesTheSameInsetAsTheTextContainer() {
        XCTAssertEqual(EditorLayout.textInsetWidth, 36)
        XCTAssertEqual(EditorLayout.textInsetHeight, 40)
        XCTAssertEqual(EditorLayout.editorColumnWidth, 800)
    }

    func testPlaceholderTitleTracksEditorFontSize() {
        for size in stride(from: EditorLayout.minimumFontSize, through: EditorLayout.maximumFontSize, by: 1) {
            XCTAssertEqual(EditorLayout.placeholderTitleSize(fontSize: size), size)
        }
    }

    func testPlaceholderTitleClampsOutOfRangeSizes() {
        XCTAssertEqual(EditorLayout.placeholderTitleSize(fontSize: 8), EditorLayout.minimumFontSize)
        XCTAssertEqual(EditorLayout.placeholderTitleSize(fontSize: 40), EditorLayout.maximumFontSize)
    }

    func testSubtitleStaysSmallerThanTitleAcrossFontSizes() {
        for size in stride(from: EditorLayout.minimumFontSize, through: EditorLayout.maximumFontSize, by: 1) {
            XCTAssertLessThan(EditorLayout.placeholderSubtitleSize(fontSize: size), EditorLayout.placeholderTitleSize(fontSize: size))
            XCTAssertGreaterThanOrEqual(EditorLayout.placeholderSubtitleSize(fontSize: size), 12)
        }
        XCTAssertEqual(EditorLayout.placeholderSubtitleSize(fontSize: 18), 13)
    }

    func testLineSpacingScalesWithFontSize() {
        XCTAssertEqual(EditorLayout.lineSpacing(fontSize: 18), 18 * 0.42, accuracy: 0.0001)
        XCTAssertEqual(EditorLayout.lineSpacing(fontSize: 28), 28 * 0.42, accuracy: 0.0001)
    }

    func testCaretHeightIgnoresExtraLineSpacing() {
        let ascender = 14.4
        let descender = -3.6
        let glyphHeight = EditorLayout.caretHeight(ascender: ascender, descender: descender)
        XCTAssertEqual(glyphHeight, 18)

        let inflated = EditorLayout.caretRect(
            originX: 36,
            originY: 40,
            width: 1,
            proposedHeight: glyphHeight + EditorLayout.lineSpacing(fontSize: 18),
            ascender: ascender,
            descender: descender
        )
        XCTAssertEqual(inflated.y, 40)
        XCTAssertEqual(inflated.height, 18)
        XCTAssertLessThan(inflated.height, glyphHeight + EditorLayout.lineSpacing(fontSize: 18))
    }

    func testCaretRectKeepsShorterSystemRects() {
        let rect = EditorLayout.caretRect(
            originX: 10,
            originY: 20,
            width: 1,
            proposedHeight: 16,
            ascender: 14.4,
            descender: -3.6
        )
        XCTAssertEqual(rect.height, 16)
    }
}
