import Foundation

public enum FrontmatterFormat: String, CaseIterable, Sendable, Identifiable {
    case yaml
    case jsonHeader

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .yaml: "YAML ---"
        case .jsonHeader: "JSON header + ---"
        }
    }
}

public enum Frontmatter {
    public static func render(article: Article, format: FrontmatterFormat) -> String {
        switch format {
        case .yaml:
            var fields = ["title: \"\(escapeYAML(article.title))\"", "publishedAt: \"\(escapeYAML(article.date))\""]
            if !article.excerpt.isEmpty { fields.append("excerpt: \"\(escapeYAML(article.excerpt))\"") }
            fields += article.extraFields
            return "---\n" + fields.joined(separator: "\n") + "\n---\n\n" + article.body
        case .jsonHeader:
            var object: [String: Any] = [
                "title": article.title,
                "publishedAt": article.date
            ]
            if !article.excerpt.isEmpty { object["excerpt"] = article.excerpt }
            for line in article.extraFields {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if value.count >= 2, let first = value.first, let last = value.last,
                   (first == "\"" && last == "\"") || (first == "'" && last == "'") {
                    value = String(value.dropFirst().dropLast())
                }
                if !key.isEmpty { object[key] = value }
            }
            let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
            let json = String(data: data, encoding: .utf8) ?? "{}"
            return json + "\n---\n\n" + article.body
        }
    }

    public static func escapeYAML(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
