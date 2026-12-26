import Foundation

public enum ChapterStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case outline
    case drafting
    case refining
    case bookReady

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .outline: "Outline"
        case .drafting: "Drafting"
        case .refining: "Refining"
        case .bookReady: "Book Ready"
        }
    }
}

public struct BookVersion: Codable, Equatable, Sendable, Identifiable {
    public var number: Int
    public var savedAt: Date
    public var note: String
    public var filename: String
    public var wordCount: Int

    public var id: String { "\(number)-\(filename)" }

    public init(number: Int, savedAt: Date, note: String, filename: String, wordCount: Int) {
        self.number = number
        self.savedAt = savedAt
        self.note = note
        self.filename = filename
        self.wordCount = wordCount
    }
}

public struct BookChapter: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var order: Int
    public var status: ChapterStatus
    public var sourcePath: String?
    public var filename: String
    public var versions: [BookVersion]

    public init(
        id: String = UUID().uuidString,
        title: String,
        order: Int,
        status: ChapterStatus = .drafting,
        sourcePath: String? = nil,
        filename: String,
        versions: [BookVersion] = []
    ) {
        self.id = id
        self.title = title
        self.order = order
        self.status = status
        self.sourcePath = sourcePath
        self.filename = filename
        self.versions = versions
    }

    public var latestVersion: BookVersion? { versions.max(by: { $0.number < $1.number }) }
    public var versionCount: Int { versions.count }
}

public struct BookManifest: Codable, Equatable, Sendable {
    public var title: String
    public var subtitle: String
    public var author: String
    public var chapters: [BookChapter]

    public init(title: String = "", subtitle: String = "", author: String = "", chapters: [BookChapter] = []) {
        self.title = title
        self.subtitle = subtitle
        self.author = author
        self.chapters = chapters
    }

    public var orderedChapters: [BookChapter] {
        chapters.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    public var hasMetadata: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func chapter(forSourcePath path: String?) -> BookChapter? {
        guard let path, !path.isEmpty else { return nil }
        return chapters.first { $0.sourcePath == path }
    }

    public func chapter(id: String) -> BookChapter? {
        chapters.first { $0.id == id }
    }
}

public enum BookMetrics {
    public static let wordsPerPage = 250

    public static func wordCount(of markdown: String) -> Int {
        Article(markdown: markdown).wordCount
    }

    public static func pageCount(words: Int) -> Int {
        guard words > 0 else { return 0 }
        return Int(ceil(Double(words) / Double(wordsPerPage)))
    }
}

public struct BookProgress: Equatable, Sendable {
    public var chapterCount: Int
    public var chaptersWithVersions: Int
    public var bookReadyCount: Int
    public var totalWords: Int
    public var estimatedPages: Int

    public init(chapterCount: Int, chaptersWithVersions: Int, bookReadyCount: Int, totalWords: Int, estimatedPages: Int) {
        self.chapterCount = chapterCount
        self.chaptersWithVersions = chaptersWithVersions
        self.bookReadyCount = bookReadyCount
        self.totalWords = totalWords
        self.estimatedPages = estimatedPages
    }
}

public struct BookTimelineEntry: Equatable, Sendable, Identifiable {
    public var chapterID: String
    public var chapterTitle: String
    public var chapterOrder: Int
    public var version: BookVersion

    public var id: String { "\(chapterID)-\(version.number)-\(version.filename)" }

    public init(chapterID: String, chapterTitle: String, chapterOrder: Int, version: BookVersion) {
        self.chapterID = chapterID
        self.chapterTitle = chapterTitle
        self.chapterOrder = chapterOrder
        self.version = version
    }
}

public struct BookChapterSnapshot: Equatable, Sendable {
    public var chapter: BookChapter
    public var markdown: String
    public var wordCount: Int

    public init(chapter: BookChapter, markdown: String, wordCount: Int) {
        self.chapter = chapter
        self.markdown = markdown
        self.wordCount = wordCount
    }
}

public struct BookSaveRequest: Equatable, Sendable {
    public var sourceMarkdown: String
    public var sourcePath: String?
    public var chapterTitle: String
    public var chapterOrder: Int
    public var status: ChapterStatus
    public var revisionNote: String
    public var bookTitle: String
    public var bookSubtitle: String
    public var bookAuthor: String

    public init(
        sourceMarkdown: String,
        sourcePath: String? = nil,
        chapterTitle: String,
        chapterOrder: Int,
        status: ChapterStatus,
        revisionNote: String = "",
        bookTitle: String,
        bookSubtitle: String = "",
        bookAuthor: String = ""
    ) {
        self.sourceMarkdown = sourceMarkdown
        self.sourcePath = sourcePath
        self.chapterTitle = chapterTitle
        self.chapterOrder = chapterOrder
        self.status = status
        self.revisionNote = revisionNote
        self.bookTitle = bookTitle
        self.bookSubtitle = bookSubtitle
        self.bookAuthor = bookAuthor
    }
}

public struct BookSaveResult: Equatable, Sendable {
    public var manifest: BookManifest
    public var chapter: BookChapter
    public var version: BookVersion
    public var chapterURL: URL
    public var snapshotURL: URL
    public var createdNewVersion: Bool

    public init(manifest: BookManifest, chapter: BookChapter, version: BookVersion, chapterURL: URL, snapshotURL: URL, createdNewVersion: Bool) {
        self.manifest = manifest
        self.chapter = chapter
        self.version = version
        self.chapterURL = chapterURL
        self.snapshotURL = snapshotURL
        self.createdNewVersion = createdNewVersion
    }
}

public struct BookDraftStatus: Equatable, Sendable {
    public var chapter: BookChapter?
    public var versionCount: Int
    public var lastSavedAt: Date?
    public var hasUnsavedChanges: Bool
    public var latestMarkdown: String?

    public init(chapter: BookChapter?, versionCount: Int, lastSavedAt: Date?, hasUnsavedChanges: Bool, latestMarkdown: String?) {
        self.chapter = chapter
        self.versionCount = versionCount
        self.lastSavedAt = lastSavedAt
        self.hasUnsavedChanges = hasUnsavedChanges
        self.latestMarkdown = latestMarkdown
    }
}
