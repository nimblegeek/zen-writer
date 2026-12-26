import AppKit
import SwiftUI
import ZenLayout

struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    let theme: WriterTheme
    let fontSize: Double
    let writingFont: WriterFont

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        let editor = WriterTextView()
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = true
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = NSSize(width: EditorLayout.textInsetWidth, height: EditorLayout.textInsetHeight)
        editor.delegate = context.coordinator
        editor.setAccessibilityLabel("Markdown editor")
        editor.string = text
        scroll.documentView = editor
        context.coordinator.editor = editor
        applyStyle(editor, scroll: scroll)
        DispatchQueue.main.async { editor.window?.makeFirstResponder(editor) }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? WriterTextView else { return }
        if editor.string != text {
            let selection = editor.selectedRange()
            editor.string = text
            editor.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
        }
        applyStyle(editor, scroll: scroll)
    }
    private func applyStyle(_ editor: WriterTextView, scroll: NSScrollView) {
        scroll.backgroundColor = theme.background
        editor.backgroundColor = theme.background
        editor.textColor = theme.foreground
        editor.insertionPointColor = theme.accent
        editor.selectedTextAttributes = [.backgroundColor: theme.selection, .foregroundColor: theme.foreground]
        let font = writingFont.native(size: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = EditorLayout.lineSpacing(fontSize: fontSize)
        editor.font = font
        editor.defaultParagraphStyle = paragraph
        editor.typingAttributes = [.font: font, .foregroundColor: theme.foreground, .paragraphStyle: paragraph]
        editor.placeholderTitleFont = writingFont.native(size: EditorLayout.placeholderTitleSize(fontSize: fontSize), semibold: true)
        editor.placeholderSubtitleFont = WriterFont.workSans.native(size: EditorLayout.placeholderSubtitleSize(fontSize: fontSize))
        editor.placeholderColor = theme.muted.withAlphaComponent(EditorLayout.placeholderOpacity)
        let storage = editor.textStorage
        storage?.beginEditing()
        storage?.addAttributes([.font: font, .foregroundColor: theme.foreground, .paragraphStyle: paragraph], range: NSRange(location: 0, length: storage?.length ?? 0))
        // Styling is display-only: the saved file always remains plain UTF-8 Markdown.
        for (pattern, color) in [("(?m)^#{1,6} .+$", theme.accent), ("(?m)^>.*$", theme.muted), ("`[^`\\n]+`", theme.secondary)] {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                for match in regex.matches(in: editor.string, range: NSRange(location: 0, length: (editor.string as NSString).length)) {
                    storage?.addAttribute(.foregroundColor, value: color, range: match.range)
                }
            }
        }
        storage?.endEditing()
        editor.needsDisplay = true
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        weak var editor: WriterTextView?
        init(_ parent: MarkdownEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let editor else { return }
            parent.text = editor.string
            editor.needsDisplay = true
        }
    }
}

final class WriterTextView: NSTextView {
    var placeholderTitleFont: NSFont = .systemFont(ofSize: EditorLayout.defaultFontSize, weight: .semibold)
    var placeholderSubtitleFont: NSFont = .systemFont(ofSize: 13)
    var placeholderColor: NSColor = .secondaryLabelColor

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawPlaceholderIfNeeded()
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        super.drawInsertionPoint(in: alignedCaretRect(from: rect), color: color, turnedOn: flag)
    }

    override func setNeedsDisplay(_ invalidRect: NSRect, avoidAdditionalLayout flag: Bool) {
        var rect = invalidRect
        rect.size.width += 2
        super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
    }

    private func alignedCaretRect(from rect: NSRect) -> NSRect {
        let font = (typingAttributes[.font] as? NSFont) ?? self.font ?? placeholderTitleFont
        let aligned = EditorLayout.caretRect(
            originX: rect.origin.x,
            originY: rect.origin.y,
            width: rect.size.width,
            proposedHeight: rect.size.height,
            ascender: font.ascender,
            descender: font.descender
        )
        return NSRect(x: aligned.x, y: aligned.y, width: aligned.width, height: aligned.height)
    }

    private func drawPlaceholderIfNeeded() {
        guard string.isEmpty else { return }
        let origin = textContainerOrigin
        let title = NSAttributedString(string: EditorLayout.placeholderTitle, attributes: [
            .font: placeholderTitleFont,
            .foregroundColor: placeholderColor
        ])
        title.draw(at: origin)
        let subtitle = NSAttributedString(string: EditorLayout.placeholderSubtitle, attributes: [
            .font: placeholderSubtitleFont,
            .foregroundColor: placeholderColor
        ])
        let subtitleOrigin = NSPoint(
            x: origin.x,
            y: origin.y + title.size().height + EditorLayout.placeholderSubtitleSpacing
        )
        subtitle.draw(at: subtitleOrigin)
    }
}
