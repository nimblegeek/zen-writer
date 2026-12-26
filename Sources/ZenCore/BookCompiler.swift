import Foundation

public enum BookCompiler {
    public static func markdown(manifest: BookManifest, chapters: [BookChapterSnapshot]) -> String {
        let ordered = chapters.sorted { lhs, rhs in
            if lhs.chapter.order != rhs.chapter.order { return lhs.chapter.order < rhs.chapter.order }
            return lhs.chapter.title.localizedStandardCompare(rhs.chapter.title) == .orderedAscending
        }
        var lines: [String] = []
        let title = manifest.title.trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append("# \(title.isEmpty ? "Untitled Book" : title)")
        lines.append("")
        let subtitle = manifest.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !subtitle.isEmpty {
            lines.append("*\(subtitle)*")
            lines.append("")
        }
        let author = manifest.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty {
            lines.append(author)
            lines.append("")
        }
        let words = ordered.reduce(0) { $0 + $1.wordCount }
        let pages = BookMetrics.pageCount(words: words)
        lines.append("\(words) words · about \(pages) \(pages == 1 ? "page" : "pages")")
        lines.append("")
        lines.append("---")
        lines.append("")
        lines.append("# Contents")
        lines.append("")
        if ordered.isEmpty {
            lines.append("No chapters have been saved yet.")
            lines.append("")
        } else {
            for snapshot in ordered {
                lines.append("\(snapshot.chapter.order). \(snapshot.chapter.title)")
            }
            lines.append("")
        }
        for snapshot in ordered {
            lines.append("---")
            lines.append("")
            let body = chapterBody(snapshot)
            lines.append(body)
            if !body.hasSuffix("\n") { lines.append("") }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    public static func html(manifest: BookManifest, chapters: [BookChapterSnapshot], includeProgressBadge: Bool = true) -> String {
        let ordered = chapters.sorted { lhs, rhs in
            if lhs.chapter.order != rhs.chapter.order { return lhs.chapter.order < rhs.chapter.order }
            return lhs.chapter.title.localizedStandardCompare(rhs.chapter.title) == .orderedAscending
        }
        let title = XArticlePackager.escapeHTML(manifest.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled Book" : manifest.title)
        let subtitle = XArticlePackager.escapeHTML(manifest.subtitle)
        let author = XArticlePackager.escapeHTML(manifest.author)
        let words = ordered.reduce(0) { $0 + $1.wordCount }
        let pages = BookMetrics.pageCount(words: words)
        let ready = ordered.filter { $0.chapter.status == .bookReady }.count
        let inProgress = ordered.count - ready
        let badge: String
        if includeProgressBadge {
            if ordered.isEmpty {
                badge = "<p class=\"badge\">No chapters saved yet</p>"
            } else if inProgress == 0 {
                badge = "<p class=\"badge ready\">Book Ready · \(ordered.count) \(ordered.count == 1 ? "chapter" : "chapters")</p>"
            } else {
                badge = "<p class=\"badge\">Emerging manuscript · \(ready) of \(ordered.count) chapters Book Ready</p>"
            }
        } else {
            badge = ""
        }

        var toc = "<ol class=\"toc\">"
        for snapshot in ordered {
            let anchor = chapterAnchor(snapshot.chapter)
            toc += "<li><a href=\"#\(anchor)\">\(XArticlePackager.escapeHTML(snapshot.chapter.title))</a></li>"
        }
        toc += "</ol>"

        var body = ""
        for snapshot in ordered {
            let anchor = chapterAnchor(snapshot.chapter)
            let chapterTitle = XArticlePackager.escapeHTML(snapshot.chapter.title)
            let status = XArticlePackager.escapeHTML(snapshot.chapter.status.label)
            let article = Article(markdown: snapshot.markdown).preparedForExport
            body += """
            <section class="chapter" id="\(anchor)">
            <p class="kicker">Chapter \(snapshot.chapter.order) · \(status)</p>
            <h1>\(chapterTitle)</h1>
            \(XArticlePackager.html(from: article.body))
            </section>

            """
        }

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title>
        <style>
        :root { color-scheme: light; }
        * { box-sizing: border-box; }
        body { margin: 0; background: #f7f1e3; color: #2c2825; font: 19px/1.7 "Iowan Old Style", "Palatino Linotype", Palatino, "Noto Serif", Georgia, serif; }
        main { max-width: 42rem; margin: 0 auto; padding: 4.5rem 1.5rem 6rem; }
        h1, h2, h3, h4 { font-family: "Avenir Next", "Segoe UI", sans-serif; line-height: 1.25; font-weight: 600; }
        .title-page { min-height: 70vh; display: flex; flex-direction: column; justify-content: center; text-align: center; page-break-after: always; }
        .title-page h1 { font-size: 2.6rem; margin: 0 0 0.6rem; }
        .subtitle { font-style: italic; color: #6b6258; margin: 0 0 1.4rem; }
        .author { letter-spacing: 0.08em; text-transform: uppercase; font-family: "Avenir Next", "Segoe UI", sans-serif; font-size: 0.85rem; }
        .meta { color: #6b6258; font-family: "Avenir Next", "Segoe UI", sans-serif; font-size: 0.9rem; margin-top: 2rem; }
        .badge { display: inline-block; margin: 1.2rem auto 0; padding: 0.35rem 0.8rem; border: 1px solid #cbbfae; border-radius: 999px; font-family: "Avenir Next", "Segoe UI", sans-serif; font-size: 0.78rem; letter-spacing: 0.04em; }
        .badge.ready { border-color: #427b58; color: #427b58; }
        nav { page-break-after: always; }
        nav h2 { font-size: 1.4rem; }
        .toc { padding-left: 1.2rem; }
        .toc li { margin: 0.45rem 0; }
        .toc a { color: inherit; text-decoration: none; border-bottom: 1px solid #d9cbb8; }
        .chapter { page-break-before: always; padding-top: 1rem; }
        .kicker { font-family: "Avenir Next", "Segoe UI", sans-serif; font-size: 0.78rem; letter-spacing: 0.12em; text-transform: uppercase; color: #6b6258; }
        .chapter h1 { font-size: 2rem; margin-top: 0.3rem; }
        p { margin: 0 0 1.1rem; }
        blockquote { margin: 1.4rem 0; padding-left: 1rem; border-left: 2px solid #427b58; color: #5c534a; font-style: italic; }
        pre { overflow: auto; padding: 1rem; background: #efe6d4; border-radius: 8px; font: 0.86rem/1.5 Menlo, Consolas, monospace; }
        code { font-family: Menlo, Consolas, monospace; font-size: 0.9em; }
        a { color: #427b58; }
        hr { border: 0; border-top: 1px solid #d9cbb8; margin: 2rem 0; }
        @media print {
          body { background: white; color: black; font-size: 12pt; }
          main { max-width: none; padding: 0; }
          a { color: inherit; text-decoration: none; }
          .badge { border-color: #999; }
          .title-page, nav, .chapter { page-break-after: always; }
          .chapter { page-break-before: always; }
        }
        </style>
        </head>
        <body>
        <main>
        <header class="title-page">
        <h1>\(title)</h1>
        \(subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "<p class=\"subtitle\">\(subtitle)</p>")
        \(author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "<p class=\"author\">\(author)</p>")
        <p class="meta">\(words) words · about \(pages) \(pages == 1 ? "page" : "pages") · \(ordered.count) \(ordered.count == 1 ? "chapter" : "chapters")</p>
        \(badge)
        </header>
        <nav>
        <h2>Contents</h2>
        \(ordered.isEmpty ? "<p>No chapters have been saved yet.</p>" : toc)
        </nav>
        \(body)
        </main>
        </body>
        </html>
        """
    }

    private static func chapterBody(_ snapshot: BookChapterSnapshot) -> String {
        let markdown = snapshot.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        if markdown.isEmpty { return "# \(snapshot.chapter.title)\n" }
        if markdown.hasPrefix("# ") { return markdown + "\n" }
        return "# \(snapshot.chapter.title)\n\n\(markdown)\n"
    }

    private static func chapterAnchor(_ chapter: BookChapter) -> String {
        let slug = Article.slug(from: chapter.title)
        return "chapter-\(chapter.order)-\(slug.isEmpty ? "untitled" : slug)"
    }
}
