import Foundation
import XCTest
@testable import ZenCore

final class BookTests: XCTestCase {
    private var temporary: URL!
    private var store: ArchiveStore!
    private var books: BookStore!

    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true).resolvingSymlinksInPath()
        store = try ArchiveStore(root: temporary.appendingPathComponent("Archive", isDirectory: true))
        books = BookStore(archiveRoot: store.root)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temporary)
    }

    func testManifestPersistsReadableJSONAndRoundTripsMetadata() throws {
        var manifest = BookManifest(title: "Field Notes", subtitle: "A working draft", author: "A. Writer")
        manifest.chapters = [
            BookChapter(id: "chapter-1", title: "Beginnings", order: 1, status: .outline, sourcePath: "essays/beginnings.md", filename: "01-beginnings.md")
        ]
        try books.save(manifest)

        let json = try String(contentsOf: books.manifestURL, encoding: .utf8)
        XCTAssertTrue(json.contains("\"title\" : \"Field Notes\"") || json.contains("\"title\": \"Field Notes\""))
        XCTAssertTrue(json.contains("Beginnings"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: books.chaptersDirectory.path))

        let loaded = try books.load()
        XCTAssertEqual(loaded.title, "Field Notes")
        XCTAssertEqual(loaded.subtitle, "A working draft")
        XCTAssertEqual(loaded.author, "A. Writer")
        XCTAssertEqual(loaded.chapters.first?.status, .outline)
        XCTAssertEqual(loaded.chapters.first?.sourcePath, "essays/beginnings.md")
        XCTAssertTrue(books.exists)
    }

    func testSavingBookVersionWritesEditionAndIncrementsSnapshotsWithoutChangingSource() throws {
        let source = try store.create(name: "A quiet start", parent: store.root, isFolder: false, text: "# A quiet start\n\nThe first paragraph stays in the essay.\n")
        let original = try String(contentsOf: source, encoding: .utf8)
        let firstDate = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try books.saveBookVersion(
            BookSaveRequest(
                sourceMarkdown: original,
                sourcePath: "A quiet start.md",
                chapterTitle: "A Quiet Start",
                chapterOrder: 1,
                status: .drafting,
                revisionNote: "First book edition",
                bookTitle: "Working Title",
                bookSubtitle: "Notes toward a book",
                bookAuthor: "A. Writer"
            ),
            now: firstDate
        )

        XCTAssertTrue(first.createdNewVersion)
        XCTAssertEqual(first.version.number, 1)
        XCTAssertEqual(first.chapter.versionCount, 1)
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), original)
        let edition = try String(contentsOf: first.chapterURL, encoding: .utf8)
        XCTAssertTrue(edition.hasPrefix("# A Quiet Start\n"))
        XCTAssertTrue(edition.contains("The first paragraph stays in the essay."))
        XCTAssertFalse(edition.contains("publishedAt"))
        XCTAssertEqual(try String(contentsOf: first.snapshotURL, encoding: .utf8), edition)
        XCTAssertTrue(first.snapshotURL.path.contains("/Book/versions/"))

        let secondDate = firstDate.addingTimeInterval(90)
        let revised = original + "\nA second paragraph for the book.\n"
        let second = try books.saveBookVersion(
            BookSaveRequest(
                sourceMarkdown: revised,
                sourcePath: "A quiet start.md",
                chapterTitle: "A Quiet Start",
                chapterOrder: 1,
                status: .refining,
                revisionNote: "Added a second paragraph",
                bookTitle: "Working Title",
                bookSubtitle: "Notes toward a book",
                bookAuthor: "A. Writer"
            ),
            now: secondDate
        )
        XCTAssertEqual(second.version.number, 2)
        XCTAssertEqual(second.chapter.versionCount, 2)
        XCTAssertEqual(second.chapter.status, .refining)
        XCTAssertEqual(try books.versionMarkdown(chapter: second.chapter, version: first.version), edition)
        XCTAssertTrue(try books.chapterMarkdown(second.chapter).contains("A second paragraph for the book."))

        let status = try books.draftStatus(sourceMarkdown: revised, sourcePath: "A quiet start.md", chapterTitle: "A Quiet Start")
        XCTAssertEqual(status.versionCount, 2)
        XCTAssertFalse(status.hasUnsavedChanges)
        let dirty = try books.draftStatus(sourceMarkdown: revised + "More.\n", sourcePath: "A quiet start.md", chapterTitle: "A Quiet Start")
        XCTAssertTrue(dirty.hasUnsavedChanges)

        let unchanged = try books.saveBookVersion(
            BookSaveRequest(
                sourceMarkdown: revised,
                sourcePath: "A quiet start.md",
                chapterTitle: "A Quiet Start",
                chapterOrder: 1,
                status: .refining,
                bookTitle: "Working Title"
            ),
            now: secondDate.addingTimeInterval(30)
        )
        XCTAssertFalse(unchanged.createdNewVersion)
        XCTAssertEqual(unchanged.chapter.versionCount, 2)
    }

    func testReorderingChaptersUpdatesOrderFilenamesAndKeepsSnapshots() throws {
        _ = try books.saveBookVersion(request(title: "Alpha", order: 1, path: "alpha.md", body: "Alpha words here."), now: Date(timeIntervalSince1970: 10))
        let beta = try books.saveBookVersion(request(title: "Beta", order: 2, path: "beta.md", body: "Beta words here."), now: Date(timeIntervalSince1970: 20))
        _ = try books.saveBookVersion(request(title: "Gamma", order: 3, path: "gamma.md", body: "Gamma words here."), now: Date(timeIntervalSince1970: 30))

        let moved = try books.moveChapter(id: beta.chapter.id, to: 1)
        XCTAssertEqual(moved.orderedChapters.map(\.title), ["Beta", "Alpha", "Gamma"])
        XCTAssertEqual(moved.orderedChapters.map(\.order), [1, 2, 3])
        XCTAssertEqual(moved.orderedChapters.map(\.filename), ["01-beta.md", "02-alpha.md", "03-gamma.md"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: books.chaptersDirectory.appendingPathComponent("01-beta.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: books.chaptersDirectory.appendingPathComponent("02-beta.md").path))
        XCTAssertEqual(try books.versionMarkdown(chapter: moved.chapter(id: beta.chapter.id)!, version: beta.version).contains("Beta words here."), true)

        let shifted = try books.moveChapter(id: beta.chapter.id, by: 1)
        XCTAssertEqual(shifted.orderedChapters.map(\.title), ["Alpha", "Beta", "Gamma"])
    }

    func testWordAndPageCountMathUsesTwoHundredFiftyWordsPerPage() throws {
        XCTAssertEqual(BookMetrics.pageCount(words: 0), 0)
        XCTAssertEqual(BookMetrics.pageCount(words: 1), 1)
        XCTAssertEqual(BookMetrics.pageCount(words: 250), 1)
        XCTAssertEqual(BookMetrics.pageCount(words: 251), 2)
        XCTAssertEqual(BookMetrics.pageCount(words: 500), 2)

        let words = Array(repeating: "word", count: 260).joined(separator: " ")
        _ = try books.saveBookVersion(request(title: "Long chapter", order: 1, path: "long.md", body: words))
        let progress = try books.progress()
        XCTAssertEqual(progress.chapterCount, 1)
        XCTAssertEqual(progress.chaptersWithVersions, 1)
        XCTAssertEqual(progress.totalWords, BookMetrics.wordCount(of: try books.chapterMarkdown(try books.load().chapters[0])))
        XCTAssertEqual(progress.estimatedPages, BookMetrics.pageCount(words: progress.totalWords))
        XCTAssertGreaterThan(progress.estimatedPages, 1)
    }

    func testCompiledMarkdownAssemblesTitlePageContentsAndOrderedChapters() throws {
        _ = try books.saveBookVersion(request(title: "Second", order: 2, path: "second.md", body: "Later chapter."), now: Date(timeIntervalSince1970: 20))
        _ = try books.saveBookVersion(request(title: "First", order: 1, path: "first.md", body: "Opening chapter."), now: Date(timeIntervalSince1970: 10))
        let markdown = try books.compiledMarkdown()
        XCTAssertTrue(markdown.hasPrefix("# Working Title\n"))
        XCTAssertTrue(markdown.contains("*Notes toward a book*"))
        XCTAssertTrue(markdown.contains("A. Writer"))
        XCTAssertTrue(markdown.contains("# Contents"))
        XCTAssertTrue(markdown.contains("1. First"))
        XCTAssertTrue(markdown.contains("2. Second"))
        let firstRange = try XCTUnwrap(markdown.range(of: "# First"))
        let secondRange = try XCTUnwrap(markdown.range(of: "# Second"))
        XCTAssertTrue(firstRange.lowerBound < secondRange.lowerBound)
        XCTAssertTrue(markdown.contains("Opening chapter."))
        XCTAssertTrue(markdown.contains("Later chapter."))
        XCTAssertTrue(markdown.contains("words · about"))
    }

    func testStandaloneHTMLBookIncludesTOCPrintStylesAndEscapesMarkup() throws {
        _ = try books.saveBookVersion(
            request(title: "Safe <script>", order: 1, path: "safe.md", body: "Use **bold** and <em>not raw</em>."),
            now: Date(timeIntervalSince1970: 40)
        )
        let html = try books.compiledHTML()
        XCTAssertTrue(html.contains("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<title>Working Title</title>"))
        XCTAssertTrue(html.contains("Contents"))
        XCTAssertTrue(html.contains("Safe &lt;script&gt;"))
        XCTAssertFalse(html.contains("<script>"))
        XCTAssertTrue(html.contains("<strong>bold</strong>"))
        XCTAssertTrue(html.contains("&lt;em&gt;not raw&lt;/em&gt;"))
        XCTAssertTrue(html.contains("@media print"))
        XCTAssertTrue(html.contains("page-break-before: always"))
        XCTAssertTrue(html.contains("Emerging manuscript"))
        XCTAssertTrue(html.contains("href=\"#chapter-1-safe-script\""))
    }

    func testArchiveListingHidesManagedBookFolderAndBackupCollectsManifestAndVersions() throws {
        _ = try store.create(name: "Essay", parent: store.root, isFolder: false, text: "Standalone essay.")
        let saved = try books.saveBookVersion(request(title: "Essay", order: 1, path: "Essay.md", body: "Standalone essay."))
        let names = try store.contents().map(\.name)
        XCTAssertEqual(names, ["Essay"])
        XCTAssertFalse(names.contains("Book"))

        let files = try ArchiveBackupService.collectFiles(from: store)
        let paths = files.map(\.relativePath)
        XCTAssertTrue(paths.contains("Essay.md"))
        XCTAssertTrue(paths.contains("Book/book.json"))
        XCTAssertTrue(paths.contains("Book/chapters/\(saved.chapter.filename)"))
        XCTAssertTrue(paths.contains { $0.hasPrefix("Book/versions/") && $0.hasSuffix(".md") })
        XCTAssertEqual(paths, paths.sorted())
    }

    func testTimelineShowsNewestSavedVersionsFirst() throws {
        _ = try books.saveBookVersion(request(title: "One", order: 1, path: "one.md", body: "First."), now: Date(timeIntervalSince1970: 100))
        _ = try books.saveBookVersion(request(title: "Two", order: 2, path: "two.md", body: "Second."), now: Date(timeIntervalSince1970: 200))
        _ = try books.saveBookVersion(request(title: "One", order: 1, path: "one.md", body: "First revised."), now: Date(timeIntervalSince1970: 300))
        let timeline = try books.timeline()
        XCTAssertEqual(timeline.map(\.chapterTitle), ["One", "Two", "One"])
        XCTAssertEqual(timeline.map(\.version.number), [2, 1, 1])
    }

    func testBookSaveRejectsEmptyTitleAndEscapingSourcePaths() throws {
        XCTAssertThrowsError(try books.saveBookVersion(request(title: "Chapter", order: 1, path: "ok.md", body: "Body", bookTitle: "  ")))
        XCTAssertThrowsError(try books.saveBookVersion(request(title: "Chapter", order: 1, path: "../outside.md", body: "Body")))
        XCTAssertThrowsError(try books.updateMetadata(title: "", subtitle: "", author: ""))
    }

    private func request(
        title: String,
        order: Int,
        path: String,
        body: String,
        bookTitle: String = "Working Title"
    ) -> BookSaveRequest {
        BookSaveRequest(
            sourceMarkdown: "# \(title)\n\n\(body)\n",
            sourcePath: path,
            chapterTitle: title,
            chapterOrder: order,
            status: .drafting,
            revisionNote: "",
            bookTitle: bookTitle,
            bookSubtitle: "Notes toward a book",
            bookAuthor: "A. Writer"
        )
    }
}
