import Foundation

public struct StealthMatch: Equatable, Sendable, Identifiable {
    public var phrase: String
    public var location: Int
    public var length: Int
    public var snippet: String
    public var id: String { "\(phrase)-\(location)-\(length)" }

    public init(phrase: String, location: Int, length: Int, snippet: String) {
        self.phrase = phrase
        self.location = location
        self.length = length
        self.snippet = snippet
    }
}

public enum StealthCheck {
    public static let defaultPhrases = ["this book", "chapter", "manuscript"]

    public static func parsePhrases(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public static func scan(_ text: String, phrases: [String] = defaultPhrases) -> [StealthMatch] {
        let haystack = text as NSString
        var matches: [StealthMatch] = []
        for phrase in phrases {
            let needle = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty else { continue }
            var search = NSRange(location: 0, length: haystack.length)
            while search.length > 0 {
                let found = haystack.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: search)
                if found.location == NSNotFound { break }
                let snippet = snippet(in: haystack, around: found)
                matches.append(StealthMatch(phrase: needle, location: found.location, length: found.length, snippet: snippet))
                let next = found.location + max(found.length, 1)
                search = NSRange(location: next, length: haystack.length - next)
            }
        }
        return matches.sorted { $0.location < $1.location }
    }

    private static func snippet(in text: NSString, around range: NSRange) -> String {
        let start = max(0, range.location - 28)
        let end = min(text.length, range.location + range.length + 28)
        var snippet = text.substring(with: NSRange(location: start, length: end - start))
            .replacingOccurrences(of: "\n", with: " ")
        if start > 0 { snippet = "…" + snippet }
        if end < text.length { snippet += "…" }
        return snippet
    }
}
