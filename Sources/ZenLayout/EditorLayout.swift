import Foundation

/// Shared editor metrics so the AppKit caret, placeholder, and reading preview stay aligned.
public enum EditorLayout {
    public static let textInsetWidth: Double = 36
    public static let textInsetHeight: Double = 40
    public static let editorColumnWidth: Double = 800
    public static let lineSpacingFactor: Double = 0.42
    public static let placeholderTitle = "Make room for a thought."
    public static let placeholderSubtitle = "Write in Markdown. Save with ⌘S."
    public static let placeholderSubtitleSpacing: Double = 12
    public static let placeholderOpacity: Double = 0.65
    public static let defaultFontSize: Double = 18
    public static let minimumFontSize: Double = 14
    public static let maximumFontSize: Double = 28

    public static func lineSpacing(fontSize: Double) -> Double {
        fontSize * lineSpacingFactor
    }

    /// Empty-state title uses the editor size so the caret, placeholder, and first typed glyphs share one line box.
    public static func placeholderTitleSize(fontSize: Double) -> Double {
        clampFontSize(fontSize)
    }

    public static func placeholderSubtitleSize(fontSize: Double) -> Double {
        max(12, clampFontSize(fontSize) * 13 / defaultFontSize)
    }

    public static func clampFontSize(_ fontSize: Double) -> Double {
        min(maximumFontSize, max(minimumFontSize, fontSize))
    }

    /// Caret height follows the font's glyph box, excluding extra paragraph line spacing.
    public static func caretHeight(ascender: Double, descender: Double) -> Double {
        ceil(ascender - descender)
    }

    public static func caretRect(
        originX: Double,
        originY: Double,
        width: Double,
        proposedHeight: Double,
        ascender: Double,
        descender: Double
    ) -> (x: Double, y: Double, width: Double, height: Double) {
        let height = min(proposedHeight, caretHeight(ascender: ascender, descender: descender))
        return (originX, originY, width, height)
    }
}
