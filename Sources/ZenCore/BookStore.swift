import Foundation

public struct BookStore: Sendable {
    public static let folderName = "Book"
    public static let manifestFilename = "book.json"
    public static let chaptersFolderName = "chapters"
    public static let versionsFolderName = "versions"

    public let archiveRoot: URL

    public init(archiveRoot: URL) {
        self.archiveRoot = archiveRoot.standardizedFileURL.resolvingSymlinksInPath()
    }

    public var bookDirectory: URL { archiveRoot.appendingPathComponent(Self.folderName, isDirectory: true) }
    public var manifestURL: URL { bookDirectory.appendingPathComponent(Self.manifestFilename) }
    public var chaptersDirectory: URL { bookDirectory.appendingPathComponent(Self.chaptersFolderName, isDirectory: true) }
    public var versionsDirectory: URL { bookDirectory.appendingPathComponent(Self.versionsFolderName, isDirectory: true) }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: manifestURL.path)
    }

    public static func isManagedBookFolder(_ url: URL, archiveRoot: URL) -> Bool {
        let folder = url.standardizedFileURL
        let root = archiveRoot.standardizedFileURL
        guard folder.lastPathComponent == folderName, folder.deletingLastPathComponent().path == root.path else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent(manifestFilename).path)
    }

    public func load() throws -> BookManifest {
        guard exists else { return BookManifest() }
        let data = try Data(contentsOf: manifestURL)
        guard String(data: data, encoding: .utf8) != nil else {
            throw ArticleError.invalid("The book manifest is not UTF-8 JSON.")
        }
        do {
            return try Self.decoder.decode(BookManifest.self, from: data)
        } catch {
            throw ArticleError.invalid("The book manifest could not be read. Check Book/book.json.")
        }
    }

    public func save(_ manifest: BookManifest) throws {
        try prepareDirectories()
        try validateInsideBook(manifestURL)
        let data = try Self.encoder.encode(manifest)
        try data.write(to: manifestURL, options: .atomic)
    }

    public func updateMetadata(title: String, subtitle: String, author: String) throws -> BookManifest {
        var manifest = try load()
        manifest.title = try validatedLine(title, field: "book title")
        manifest.subtitle = try optionalLine(subtitle, field: "subtitle")
        manifest.author = try optionalLine(author, field: "author")
        try save(manifest)
        return manifest
    }

    public func draftStatus(sourceMarkdown: String, sourcePath: String?, chapterTitle: String) throws -> BookDraftStatus {
        let manifest = try load()
        let chapter = manifest.chapter(forSourcePath: sourcePath)
        guard let chapter else {
            return BookDraftStatus(chapter: nil, versionCount: 0, lastSavedAt: nil, hasUnsavedChanges: true, latestMarkdown: nil)
        }
        let latest = try? chapterMarkdown(chapter)
        let edition = Self.editionMarkdown(title: chapterTitle.isEmpty ? chapter.title : chapterTitle, source: sourceMarkdown)
        let unsaved = latest != edition
        return BookDraftStatus(
            chapter: chapter,
            versionCount: chapter.versionCount,
            lastSavedAt: chapter.latestVersion?.savedAt,
            hasUnsavedChanges: unsaved,
            latestMarkdown: latest
        )
    }

    @discardableResult
    public func saveBookVersion(_ request: BookSaveRequest, now: Date = Date()) throws -> BookSaveResult {
        let title = try validatedLine(request.bookTitle, field: "book title")
        let chapterTitle = try validatedLine(request.chapterTitle, field: "chapter title")
        guard request.chapterOrder >= 1, request.chapterOrder <= 999 else {
            throw ArticleError.invalid("Use a chapter number between 1 and 999.")
        }
        let body = request.sourceMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { throw ArticleError.invalid("Write something before saving a book version.") }
        let note = try optionalLine(request.revisionNote, field: "revision note")
        let sourcePath = try normalizedSourcePath(request.sourcePath)

        try prepareDirectories()
        var manifest = try load()
        manifest.title = title
        manifest.subtitle = try optionalLine(request.bookSubtitle, field: "subtitle")
        manifest.author = try optionalLine(request.bookAuthor, field: "author")

        let edition = Self.editionMarkdown(title: chapterTitle, source: request.sourceMarkdown)
        let existing = manifest.chapter(forSourcePath: sourcePath) ?? matchingChapter(in: manifest, title: chapterTitle, sourcePath: sourcePath)
        var chapter = existing ?? BookChapter(
            title: chapterTitle,
            order: request.chapterOrder,
            status: request.status,
            sourcePath: sourcePath,
            filename: Self.chapterFilename(order: request.chapterOrder, title: chapterTitle)
        )

        let previousMarkdown = existing.flatMap { try? chapterMarkdown($0) }
        let metadataUnchanged = existing.map {
            $0.title == chapterTitle && $0.status == request.status && $0.order == request.chapterOrder
        } ?? false
        let unchanged = previousMarkdown == edition && note.isEmpty && existing?.latestVersion != nil && metadataUnchanged

        chapter.title = chapterTitle
        chapter.order = request.chapterOrder
        chapter.status = request.status
        chapter.sourcePath = sourcePath ?? chapter.sourcePath
        chapter.filename = Self.chapterFilename(order: request.chapterOrder, title: chapterTitle)

        let version: BookVersion
        let snapshotURL: URL
        let createdNewVersion: Bool
        if unchanged, let latest = chapter.latestVersion {
            version = latest
            snapshotURL = versionsDirectory.appendingPathComponent(chapter.id, isDirectory: true).appendingPathComponent(latest.filename)
            createdNewVersion = false
        } else {
            let nextNumber = (chapter.latestVersion?.number ?? 0) + 1
            let filename = Self.snapshotFilename(number: nextNumber, date: now)
            let folder = versionsDirectory.appendingPathComponent(chapter.id, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            snapshotURL = folder.appendingPathComponent(filename)
            try validateInsideBook(snapshotURL)
            try edition.write(to: snapshotURL, atomically: true, encoding: .utf8)
            version = BookVersion(
                number: nextNumber,
                savedAt: now,
                note: note,
                filename: filename,
                wordCount: BookMetrics.wordCount(of: edition)
            )
            chapter.versions.append(version)
            createdNewVersion = true
        }

        if let index = manifest.chapters.firstIndex(where: { $0.id == chapter.id }) {
            manifest.chapters[index] = chapter
        } else {
            manifest.chapters.append(chapter)
        }
        try resequenceOrders(&manifest, preferredID: chapter.id, preferredOrder: request.chapterOrder)
        if let updated = manifest.chapter(id: chapter.id) { chapter = updated }
        let chapterURL = chaptersDirectory.appendingPathComponent(chapter.filename)
        try validateInsideBook(chapterURL)
        try edition.write(to: chapterURL, atomically: true, encoding: .utf8)
        try save(manifest)
        return BookSaveResult(
            manifest: manifest,
            chapter: chapter,
            version: version,
            chapterURL: chapterURL,
            snapshotURL: snapshotURL,
            createdNewVersion: createdNewVersion
        )
    }

    public func chapterMarkdown(_ chapter: BookChapter) throws -> String {
        let url = chaptersDirectory.appendingPathComponent(chapter.filename)
        try validateInsideBook(url)
        return try String(contentsOf: url, encoding: .utf8)
    }

    public func versionMarkdown(chapter: BookChapter, version: BookVersion) throws -> String {
        let url = versionsDirectory
            .appendingPathComponent(chapter.id, isDirectory: true)
            .appendingPathComponent(version.filename)
        try validateInsideBook(url)
        return try String(contentsOf: url, encoding: .utf8)
    }

    public func snapshots() throws -> [BookChapterSnapshot] {
        let manifest = try load()
        return manifest.orderedChapters.map { chapter in
            let markdown = (try? chapterMarkdown(chapter)) ?? ""
            return BookChapterSnapshot(chapter: chapter, markdown: markdown, wordCount: BookMetrics.wordCount(of: markdown))
        }
    }

    public func progress() throws -> BookProgress {
        let snapshots = try snapshots()
        let words = snapshots.reduce(0) { $0 + $1.wordCount }
        return BookProgress(
            chapterCount: snapshots.count,
            chaptersWithVersions: snapshots.filter { $0.chapter.versionCount > 0 }.count,
            bookReadyCount: snapshots.filter { $0.chapter.status == .bookReady }.count,
            totalWords: words,
            estimatedPages: BookMetrics.pageCount(words: words)
        )
    }

    public func timeline(limit: Int = 24) throws -> [BookTimelineEntry] {
        let manifest = try load()
        let entries = manifest.chapters.flatMap { chapter in
            chapter.versions.map {
                BookTimelineEntry(chapterID: chapter.id, chapterTitle: chapter.title, chapterOrder: chapter.order, version: $0)
            }
        }
        return Array(entries.sorted { $0.version.savedAt > $1.version.savedAt }.prefix(max(0, limit)))
    }

    @discardableResult
    public func moveChapter(id: String, to destinationOrder: Int) throws -> BookManifest {
        var manifest = try load()
        guard let index = manifest.chapters.firstIndex(where: { $0.id == id }) else {
            throw ArticleError.invalid("That chapter is no longer in the book.")
        }
        let clamped = min(max(1, destinationOrder), max(1, manifest.chapters.count))
        try resequenceOrders(&manifest, preferredID: id, preferredOrder: clamped)
        try rewriteChapterFilenames(&manifest)
        try save(manifest)
        _ = index
        return manifest
    }

    @discardableResult
    public func moveChapter(id: String, by offset: Int) throws -> BookManifest {
        let manifest = try load()
        guard let chapter = manifest.chapter(id: id) else {
            throw ArticleError.invalid("That chapter is no longer in the book.")
        }
        return try moveChapter(id: id, to: chapter.order + offset)
    }

    public func compiledMarkdown() throws -> String {
        let manifest = try load()
        return BookCompiler.markdown(manifest: manifest, chapters: try snapshots())
    }

    public func compiledHTML(includeProgressBadge: Bool = true) throws -> String {
        let manifest = try load()
        return BookCompiler.html(manifest: manifest, chapters: try snapshots(), includeProgressBadge: includeProgressBadge)
    }

    public static func editionMarkdown(title: String, source: String) -> String {
        let article = Article(markdown: source).preparedForExport
        var body = article.body.replacingOccurrences(of: "\r\n", with: "\n")
        if body.hasPrefix("# ") {
            var lines = body.components(separatedBy: "\n")
            lines.removeFirst()
            if lines.first == "" { lines.removeFirst() }
            body = lines.joined(separator: "\n")
        }
        body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let heading = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if heading.isEmpty { return body.isEmpty ? "" : body + "\n" }
        if body.isEmpty { return "# \(heading)\n" }
        return "# \(heading)\n\n\(body)\n"
    }

    public static func chapterFilename(order: Int, title: String) -> String {
        let slug = Article.slug(from: title)
        let safe = slug.isEmpty ? "chapter" : slug
        return String(format: "%02d-%@.md", order, safe)
    }

    public static func snapshotFilename(number: Int, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "\(formatter.string(from: date))-v\(number).md"
    }

    public static func collectBackupFiles(from store: ArchiveStore) throws -> [LocalArchiveFile] {
        let book = BookStore(archiveRoot: store.root)
        guard book.exists else { return [] }
        var files: [LocalArchiveFile] = []
        try collect(from: book.bookDirectory, root: store.root, into: &files)
        return files.sorted { $0.relativePath < $1.relativePath }
    }

    private func matchingChapter(in manifest: BookManifest, title: String, sourcePath: String?) -> BookChapter? {
        if sourcePath != nil { return nil }
        return manifest.chapters.first { $0.sourcePath == nil && $0.title == title }
    }

    private func prepareDirectories() throws {
        try FileManager.default.createDirectory(at: bookDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: chaptersDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: versionsDirectory, withIntermediateDirectories: true)
        try validateInsideArchive(bookDirectory)
    }

    private func resequenceOrders(_ manifest: inout BookManifest, preferredID: String, preferredOrder: Int) throws {
        var remaining = manifest.orderedChapters.filter { $0.id != preferredID }
        let insertAt = min(max(0, preferredOrder - 1), remaining.count)
        if let preferred = manifest.chapter(id: preferredID) {
            remaining.insert(preferred, at: insertAt)
        }
        for (offset, chapter) in remaining.enumerated() {
            if let index = manifest.chapters.firstIndex(where: { $0.id == chapter.id }) {
                manifest.chapters[index].order = offset + 1
            }
        }
        try rewriteChapterFilenames(&manifest)
    }

    private func rewriteChapterFilenames(_ manifest: inout BookManifest) throws {
        try prepareDirectories()
        var used: Set<String> = []
        for index in manifest.chapters.indices {
            var filename = Self.chapterFilename(order: manifest.chapters[index].order, title: manifest.chapters[index].title)
            if used.contains(filename) {
                let slug = Article.slug(from: manifest.chapters[index].title)
                filename = String(format: "%02d-%@-%@.md", manifest.chapters[index].order, slug.isEmpty ? "chapter" : slug, String(manifest.chapters[index].id.prefix(8)))
            }
            used.insert(filename)
            let previous = manifest.chapters[index].filename
            manifest.chapters[index].filename = filename
            let from = chaptersDirectory.appendingPathComponent(previous)
            let to = chaptersDirectory.appendingPathComponent(filename)
            try validateInsideBook(to)
            if previous != filename, FileManager.default.fileExists(atPath: from.path) {
                if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }
                try FileManager.default.moveItem(at: from, to: to)
            }
        }
    }

    private func normalizedSourcePath(_ path: String?) throws -> String? {
        guard var path, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        path = path.replacingOccurrences(of: "\\", with: "/")
        guard !path.hasPrefix("/"), !path.contains(".."), !path.contains("\0") else {
            throw ArticleError.invalid("Keep the source path inside the archive.")
        }
        return path
    }

    private func validatedLine(_ value: String, field: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ArticleError.invalid("Add a \(field).") }
        guard !trimmed.contains("\n"), !trimmed.contains("\r"), !trimmed.contains("\0"), trimmed.count <= 200 else {
            throw ArticleError.invalid("Keep the \(field) on a single line.")
        }
        return trimmed
    }

    private func optionalLine(_ value: String, field: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("\n"), !trimmed.contains("\r"), !trimmed.contains("\0"), trimmed.count <= 240 else {
            throw ArticleError.invalid("Keep the \(field) on a single line.")
        }
        return trimmed
    }

    private func validateInsideArchive(_ url: URL) throws {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        guard resolved.path == archiveRoot.path || resolved.path.hasPrefix(archiveRoot.path + "/") else {
            throw ArticleError.invalid("Book files must stay inside the writing archive.")
        }
    }

    private func validateInsideBook(_ url: URL) throws {
        try validateInsideArchive(url)
        let resolved = url.standardizedFileURL
        guard resolved.path == bookDirectory.path || resolved.path.hasPrefix(bookDirectory.path + "/") else {
            throw ArticleError.invalid("Book files must stay inside the Book folder.")
        }
    }

    private static func collect(from directory: URL, root: URL, into files: inout [LocalArchiveFile]) throws {
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        for entry in entries {
            let url = entry.standardizedFileURL
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey])
            if values.isSymbolicLink == true { continue }
            if values.isDirectory == true {
                try collect(from: url, root: root, into: &files)
            } else if values.isRegularFile == true {
                let ext = url.pathExtension.lowercased()
                guard ["json", "md", "markdown"].contains(ext) else { continue }
                let data = try Data(contentsOf: url)
                let relative = String(url.path.dropFirst(root.standardizedFileURL.path.count + 1))
                files.append(LocalArchiveFile(relativePath: relative, data: data))
            }
        }
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
