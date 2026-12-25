import Foundation

public enum XText {
    public static let limit = 280

    public static func weightedLength(_ text: String) -> Int {
        let replaced = replaceURLs(in: text)
        var length = 0
        for scalar in replaced.unicodeScalars {
            length += weight(of: scalar)
        }
        return length
    }

    public static func remaining(_ text: String) -> Int { limit - weightedLength(text) }

    public static func validate(_ posts: [String]) throws {
        let cleaned = posts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !cleaned.isEmpty, cleaned.contains(where: { !$0.isEmpty }) else {
            throw CloudError.invalid("Write a post before publishing to X.")
        }
        for (index, post) in cleaned.enumerated() {
            if post.isEmpty { throw CloudError.invalid("Post \(index + 1) is empty.") }
            let length = weightedLength(post)
            if length > limit {
                throw CloudError.invalid("Post \(index + 1) is \(length) characters. Keep each post within \(limit) characters.")
            }
        }
    }

    public static func splitThread(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [""] }
        if weightedLength(trimmed) <= limit { return [trimmed] }
        var posts: [String] = []
        var current = ""
        for paragraph in trimmed.components(separatedBy: "\n\n") {
            let candidate = current.isEmpty ? paragraph : current + "\n\n" + paragraph
            if weightedLength(candidate) <= limit {
                current = candidate
            } else {
                if !current.isEmpty { posts.append(current) }
                if weightedLength(paragraph) <= limit {
                    current = paragraph
                } else {
                    posts.append(contentsOf: splitLong(paragraph))
                    current = ""
                }
            }
        }
        if !current.isEmpty { posts.append(current) }
        return posts
    }

    private static func splitLong(_ text: String) -> [String] {
        var posts: [String] = []
        var current = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            let piece = String(word)
            let candidate = current.isEmpty ? piece : current + " " + piece
            if weightedLength(candidate) <= limit {
                current = candidate
            } else {
                if !current.isEmpty { posts.append(current) }
                current = piece
            }
        }
        if !current.isEmpty { posts.append(current) }
        return posts
    }

    private static func replaceURLs(in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "https?://[^\\s]+", options: [.caseInsensitive]) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: String(repeating: "x", count: 23))
    }

    private static func weight(of scalar: Unicode.Scalar) -> Int {
        let value = scalar.value
        if value <= 4351 { return 1 }
        if (8192...8205).contains(value) { return 1 }
        if (8208...8223).contains(value) { return 1 }
        if (8242...8247).contains(value) { return 1 }
        return 2
    }
}
