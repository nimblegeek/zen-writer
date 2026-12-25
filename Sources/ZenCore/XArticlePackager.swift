import Foundation

public struct XArticlePackage: Equatable, Sendable {
    public var markdown: String
    public var html: String
    public var rtf: String
    public var plainText: String

    public init(markdown: String, html: String, rtf: String, plainText: String) {
        self.markdown = markdown
        self.html = html
        self.rtf = rtf
        self.plainText = plainText
    }
}

public enum XArticlePackager {
    public static func package(markdown: String) -> XArticlePackage {
        let article = Article(markdown: markdown).preparedForExport
        let body = article.body
        let htmlBody = html(from: body)
        let title = escapeHTML(article.title)
        let html = """
        <article>
        <h1>\(title)</h1>
        \(htmlBody)
        </article>
        """
        return XArticlePackage(
            markdown: article.markdown,
            html: html,
            rtf: rtf(title: article.title, body: body),
            plainText: plainText(title: article.title, body: body)
        )
    }

    public static func html(from markdown: String) -> String {
        var html: [String] = []
        var paragraph: [String] = []
        var listItems: [String] = []
        var listOrdered = false
        var code: [String]? = nil

        func flushParagraph() {
            if !paragraph.isEmpty {
                html.append("<p>\(inline(paragraph.joined(separator: " ")))</p>")
                paragraph = []
            }
        }
        func flushList() {
            if !listItems.isEmpty {
                let tag = listOrdered ? "ol" : "ul"
                html.append("<\(tag)>" + listItems.map { "<li>\(inline($0))</li>" }.joined() + "</\(tag)>")
                listItems = []
            }
        }

        for line in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                flushParagraph(); flushList()
                if let lines = code {
                    html.append("<pre><code>\(escapeHTML(lines.joined(separator: "\n")))</code></pre>")
                    code = nil
                } else {
                    code = []
                }
                continue
            }
            if code != nil { code?.append(line); continue }
            if line.trimmingCharacters(in: .whitespaces).isEmpty { flushParagraph(); flushList(); continue }
            let hashes = line.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), line.dropFirst(hashes).hasPrefix(" ") {
                flushParagraph(); flushList()
                html.append("<h\(hashes)>\(inline(String(line.dropFirst(hashes + 1))))</h\(hashes)>")
                continue
            }
            if line.hasPrefix("> ") {
                flushParagraph(); flushList()
                html.append("<blockquote><p>\(inline(String(line.dropFirst(2))))</p></blockquote>")
                continue
            }
            if ["---", "***", "___"].contains(line) {
                flushParagraph(); flushList()
                html.append("<hr>")
                continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flushParagraph()
                if !listItems.isEmpty && listOrdered { flushList() }
                listOrdered = false
                listItems.append(String(line.dropFirst(2)))
                continue
            }
            if let match = line.range(of: "^\\d+\\. ", options: .regularExpression) {
                flushParagraph()
                if !listItems.isEmpty && !listOrdered { flushList() }
                listOrdered = true
                listItems.append(String(line[match.upperBound...]))
                continue
            }
            flushList()
            paragraph.append(line)
        }
        flushParagraph(); flushList()
        if let code { html.append("<pre><code>\(escapeHTML(code.joined(separator: "\n")))</code></pre>") }
        return html.joined(separator: "\n")
    }

    public static func inline(_ text: String) -> String {
        var result = escapeHTML(text)
        result = replace(result, pattern: "`([^`]+)`", template: "<code>$1</code>")
        result = replace(result, pattern: "\\*\\*([^*]+)\\*\\*", template: "<strong>$1</strong>")
        result = replace(result, pattern: "(?<!\\*)\\*([^*]+)\\*(?!\\*)", template: "<em>$1</em>")
        result = replace(result, pattern: "\\[([^\\]]+)\\]\\(([^)]+)\\)", template: "<a href=\"$2\">$1</a>")
        return result
    }

    public static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func replace(_ text: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    private static func rtf(title: String, body: String) -> String {
        var lines = ["{\\rtf1\\ansi\\deff0", "{\\fonttbl{\\f0 Times New Roman;}}", "\\f0\\fs28"]
        if !title.isEmpty { lines.append("\\b \(rtfEscape(title))\\b0\\par\\par") }
        for raw in body.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { lines.append("\\par"); continue }
            if line.hasPrefix("#") {
                let text = line.drop(while: { $0 == "#" || $0 == " " })
                lines.append("\\b \(rtfEscape(String(text)))\\b0\\par")
            } else {
                lines.append("\(rtfEscape(plainInline(line)))\\par")
            }
        }
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    private static func rtfEscape(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "{": result += "\\{"
            case "}": result += "\\}"
            case "\n": result += "\\par "
            default:
                if scalar.isASCII { result.append(Character(scalar)) }
                else { result += "\\u\(Int16(bitPattern: UInt16(scalar.value & 0xFFFF)))?" }
            }
        }
        return result
    }

    private static func plainText(title: String, body: String) -> String {
        let stripped = body
            .replacingOccurrences(of: "```[\\s\\S]*?```", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[#>*_`\\[\\]()]", with: "", options: .regularExpression)
        return ([title, stripped].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }).joined(separator: "\n\n")
    }

    private static func plainInline(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
    }
}
