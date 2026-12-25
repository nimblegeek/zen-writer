import Foundation
import XCTest
@testable import ZenCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class FrontmatterTests: XCTestCase {
    func testYAMLFrontmatterKeepsQuotedFieldsAndBody() throws {
        var article = Article(markdown: "A paragraph.")
        article.title = "Time: to build"
        article.date = "2026-10-24"
        article.excerpt = "Let's make things."
        article.extraFields = ["tags: [writing, learning]"]
        let markdown = article.markdown(format: .yaml)
        XCTAssertTrue(markdown.hasPrefix("---\n"))
        XCTAssertTrue(markdown.contains("title: \"Time: to build\""))
        XCTAssertTrue(markdown.contains("publishedAt: \"2026-10-24\""))
        XCTAssertTrue(markdown.contains("excerpt: \"Let's make things.\""))
        XCTAssertTrue(markdown.contains("tags: [writing, learning]"))
        XCTAssertTrue(markdown.hasSuffix("A paragraph."))
        let parsed = Article(markdown: markdown)
        XCTAssertEqual(parsed.title, "Time: to build")
        XCTAssertEqual(parsed.excerpt, "Let's make things.")
        XCTAssertEqual(parsed.body, "A paragraph.")
    }

    func testJSONHeaderFrontmatterRoundTrips() throws {
        var article = Article(markdown: "Hello **world**.")
        article.title = "Seeking discomfort"
        article.date = "2026-04-01"
        article.excerpt = "A short note."
        let markdown = article.markdown(format: .jsonHeader)
        XCTAssertTrue(markdown.contains("\"title\""))
        XCTAssertTrue(markdown.contains("\"publishedAt\""))
        XCTAssertTrue(markdown.contains("\n---\n\nHello **world**."))
        XCTAssertFalse(markdown.hasPrefix("---\n"))
        let parsed = Article(markdown: markdown)
        XCTAssertEqual(parsed.title, "Seeking discomfort")
        XCTAssertEqual(parsed.date, "2026-04-01")
        XCTAssertEqual(parsed.excerpt, "A short note.")
        XCTAssertEqual(parsed.body, "Hello **world**.")
    }

    func testWebsitePublisherUsesSelectedFormatAndSafePath() throws {
        var article = Article(markdown: "# Seeking discomfort\n\nStay with the hard part.\n")
        article.excerpt = "Notes"
        let yaml = try WebsitePublisher.markdown(article: article, slug: "seeking-discomfort", format: .yaml)
        let json = try WebsitePublisher.markdown(article: article, slug: "seeking-discomfort", format: .jsonHeader)
        XCTAssertTrue(yaml.hasPrefix("---\n"))
        XCTAssertTrue(json.contains("\"title\" : \"Seeking discomfort\"") || json.contains("\"title\": \"Seeking discomfort\""))
        let target = WebsitePublishTarget(
            repository: try GitHubRepository(ownerRepo: "example/site", branch: "main"),
            directory: "essays",
            format: .yaml,
            mode: .commit
        )
        XCTAssertEqual(target.filePath(slug: "seeking-discomfort"), "essays/seeking-discomfort.md")
    }
}

final class BackupPlanTests: XCTestCase {
    func testUnchangedFilesAreSkippedByGitBlobSHA() {
        let data = Data("same".utf8)
        let sha = GitBlob.sha(for: data)
        let plan = BackupPlanner.plan(
            localFiles: [LocalArchiveFile(relativePath: "note.md", data: data)],
            remoteFiles: [GitHubRemoteFile(path: "archive/note.md", sha: sha)],
            lastKnown: ["archive/note.md": sha],
            basePath: "archive"
        )
        XCTAssertEqual(plan.skipped, 1)
        XCTAssertTrue(plan.uploads.isEmpty)
        XCTAssertFalse(plan.hasConflicts)
        XCTAssertEqual(plan.actions, [.skip(path: "archive/note.md", sha: sha)])
    }

    func testNewAndLocallyChangedFilesAreUploadedWhenRemoteMatchesLastBackup() {
        let original = Data("old".utf8)
        let updated = Data("new".utf8)
        let created = Data("fresh".utf8)
        let remoteSHA = GitBlob.sha(for: original)
        let plan = BackupPlanner.plan(
            localFiles: [
                LocalArchiveFile(relativePath: "draft.md", data: updated),
                LocalArchiveFile(relativePath: "ideas/new.md", data: created)
            ],
            remoteFiles: [GitHubRemoteFile(path: "draft.md", sha: remoteSHA)],
            lastKnown: ["draft.md": remoteSHA]
        )
        XCTAssertEqual(plan.uploads.count, 2)
        XCTAssertFalse(plan.hasConflicts)
        XCTAssertTrue(plan.actions.contains(.update(path: "draft.md", data: updated, sha: GitBlob.sha(for: updated), remoteSHA: remoteSHA)))
        XCTAssertTrue(plan.actions.contains(.create(path: "ideas/new.md", data: created, sha: GitBlob.sha(for: created))))
    }

    func testRemoteConflictIsDetectedInsteadOfOverwriting() {
        let local = Data("mine".utf8)
        let remoteSHA = GitBlob.sha(for: Data("theirs".utf8))
        let plan = BackupPlanner.plan(
            localFiles: [LocalArchiveFile(relativePath: "note.md", data: local)],
            remoteFiles: [GitHubRemoteFile(path: "note.md", sha: remoteSHA)],
            lastKnown: ["note.md": GitBlob.sha(for: Data("base".utf8))]
        )
        XCTAssertTrue(plan.hasConflicts)
        XCTAssertTrue(plan.uploads.isEmpty)
        XCTAssertEqual(plan.conflicts, [.conflict(path: "note.md", localSHA: GitBlob.sha(for: local), remoteSHA: remoteSHA, lastKnownSHA: GitBlob.sha(for: Data("base".utf8)))])
    }

    func testGitBlobSHAMatchesKnownGitHash() {
        XCTAssertEqual(GitBlob.sha(for: Data("hello\n".utf8)), "ce013625030ba8dba906f756967f9e9ca394464a")
        XCTAssertEqual(GitBlob.sha(for: Data()), "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")
    }
}

final class StealthCheckTests: XCTestCase {
    func testDefaultPhrasesAreDetectedCaseInsensitively() {
        let text = "This Chapter starts the Manuscript, and this book stays private."
        let matches = StealthCheck.scan(text)
        XCTAssertEqual(Set(matches.map(\.phrase)), Set(["this book", "chapter", "manuscript"]))
        XCTAssertEqual(matches.count, 3)
        XCTAssertTrue(matches.allSatisfy { !$0.snippet.isEmpty })
    }

    func testCustomPhrasesAndEmptyNeedles() {
        XCTAssertEqual(StealthCheck.parsePhrases("draft,  secret\nlaunch"), ["draft", "secret", "launch"])
        let matches = StealthCheck.scan("A secret draft.", phrases: ["secret", "  ", "missing"])
        XCTAssertEqual(matches.map(\.phrase), ["secret"])
        XCTAssertTrue(StealthCheck.scan("Nothing here.", phrases: ["manuscript"]).isEmpty)
    }
}

final class XArticlePackagerTests: XCTestCase {
    func testMarkdownConvertsToXArticleHTML() {
        let markdown = """
        # A thought

        Hello **world** and *friends*.

        > Stay with it.

        - One
        - Two

        ```
        let x = 1
        ```
        """
        let html = XArticlePackager.html(from: Article(markdown: markdown).body)
        XCTAssertTrue(html.contains("<h1>A thought</h1>"))
        XCTAssertTrue(html.contains("<strong>world</strong>"))
        XCTAssertTrue(html.contains("<em>friends</em>"))
        XCTAssertTrue(html.contains("<blockquote>"))
        XCTAssertTrue(html.contains("<ul>"))
        XCTAssertTrue(html.contains("<pre><code>"))
        XCTAssertFalse(html.contains("<script>"))
    }

    func testPackageIncludesHTMLRTFAndMarkdown() {
        var article = Article(markdown: "Body text.")
        article.title = "Title"
        let package = XArticlePackager.package(markdown: article.markdown)
        XCTAssertTrue(package.html.contains("<h1>Title</h1>"))
        XCTAssertTrue(package.rtf.contains("{\\rtf1"))
        XCTAssertTrue(package.markdown.contains("title:"))
        XCTAssertTrue(package.plainText.contains("Title"))
    }

    func testHTMLEscapesUnsafeCharacters() {
        let html = XArticlePackager.html(from: "Use <tags> & \"quotes\".")
        XCTAssertTrue(html.contains("&lt;tags&gt;"))
        XCTAssertTrue(html.contains("&amp;"))
        XCTAssertTrue(html.contains("&quot;quotes&quot;"))
    }
}

final class XThreadTests: XCTestCase {
    func testASCIIAndURLWeightsStayWithin280() {
        XCTAssertEqual(XText.weightedLength("Hello"), 5)
        XCTAssertEqual(XText.weightedLength("See https://example.com/very/long/path for more"), 4 + 23 + 9)
        XCTAssertEqual(XText.remaining(String(repeating: "a", count: 280)), 0)
        XCTAssertLessThan(XText.remaining(String(repeating: "a", count: 281)), 0)
    }

    func testThreadValidationRejectsEmptyAndOverlongPosts() {
        XCTAssertThrowsError(try XText.validate(["", "Hello"]))
        XCTAssertThrowsError(try XText.validate([String(repeating: "a", count: 281)]))
        XCTAssertNoThrow(try XText.validate(["First post", "Second post"]))
        XCTAssertThrowsError(try XText.validate(["   "]))
    }

    func testLongTextSplitsIntoValidThread() {
        let text = Array(repeating: "A considered sentence about writing.", count: 20).joined(separator: " ")
        let posts = XText.splitThread(text)
        XCTAssertGreaterThan(posts.count, 1)
        XCTAssertNoThrow(try XText.validate(posts))
    }
}

final class OAuth1SignerTests: XCTestCase {
    func testTwitterSignatureVector() {
        let credentials = OAuth1Credentials(
            consumerKey: "xvz1evFS4wEEPTGEFPHBog",
            consumerSecret: "kAcSOqF21Fu85e7zjz7ZN2U4ZRhfV3WpwPAoE3Z7kBw",
            token: "370773112-GmHxMAgYyLbNEtIKZeRNFsMKPR9EyMZeS9weJAEb",
            tokenSecret: "LswwdoUaIvS8ltyTt5jkRh4J50vUPVVHtR2YPi5kE"
        )
        let url = URL(string: "https://api.twitter.com/1.1/statuses/update.json?include_entities=true")!
        let parameters = [
            "status": "Hello Ladies + Gentlemen, a signed OAuth request!",
            "include_entities": "true",
            "oauth_consumer_key": credentials.consumerKey,
            "oauth_nonce": "kYjzVBB8Y0ZFabxSWbWovY3uYSQ2pTgmZeNu2VS4cg",
            "oauth_signature_method": "HMAC-SHA1",
            "oauth_timestamp": "1318622958",
            "oauth_token": credentials.token,
            "oauth_version": "1.0"
        ]
        XCTAssertEqual(
            OAuth1Signer.signature(method: "POST", url: url, parameters: parameters, credentials: credentials),
            "hCtSmYh+iHYCEqBWrE7C7hYmtUk="
        )
    }

    func testPercentEncodingAndAuthorizationHeader() {
        XCTAssertEqual(OAuth1Signer.percentEncode("Ladies + Gentlemen"), "Ladies%20%2B%20Gentlemen")
        let credentials = OAuth1Credentials(consumerKey: "key", consumerSecret: "secret", token: "token", tokenSecret: "tokenSecret")
        let header = OAuth1Signer.authorizationHeader(
            method: "POST",
            url: URL(string: "https://api.x.com/2/tweets")!,
            credentials: credentials,
            nonce: "abc",
            timestamp: "1318622958"
        )
        XCTAssertTrue(header.hasPrefix("OAuth "))
        XCTAssertTrue(header.contains("oauth_signature="))
        XCTAssertTrue(header.contains("oauth_consumer_key=\"key\""))
    }
}

final class MockHTTPClient: HTTPPerforming, @unchecked Sendable {
    struct Stub {
        var status: Int
        var body: Data
        var matcher: (URLRequest) -> Bool
    }

    private let lock = NSLock()
    private var stubs: [Stub] = []
    private var recorded: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { recorded } }

    func enqueue(status: Int, json: Any, matcher: @escaping (URLRequest) -> Bool = { _ in true }) {
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        lock.withLock { stubs.append(Stub(status: status, body: data, matcher: matcher)) }
    }

    func enqueue(status: Int, text: String, matcher: @escaping (URLRequest) -> Bool = { _ in true }) {
        lock.withLock { stubs.append(Stub(status: status, body: Data(text.utf8), matcher: matcher)) }
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let stub: Stub = try lock.withLock {
            recorded.append(request)
            guard let index = stubs.firstIndex(where: { $0.matcher(request) }) else {
                throw CloudError.invalid("No mock response for \(request.url?.absoluteString ?? "")")
            }
            return stubs.remove(at: index)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        return (stub.body, response)
    }
}

final class KeychainAndHTTPFlowTests: XCTestCase {
    func testMemoryCredentialStoreRoundTripAndDelete() throws {
        let store = MemoryCredentialStore()
        try CredentialVault.save("ghp_example", key: .githubToken, store: store)
        XCTAssertEqual(try CredentialVault.load(.githubToken, store: store), "ghp_example")
        XCTAssertTrue(CredentialVault.hasGitHubToken(store: store))
        try CredentialVault.save("  ", key: .githubToken, store: store)
        XCTAssertNil(try CredentialVault.load(.githubToken, store: store))
        try CredentialVault.save("oauth2", key: .xOAuth2AccessToken, store: store)
        XCTAssertTrue(CredentialVault.hasXCredentials(store: store))
    }

    func testGitHubConnectionAndBackupUseMockedHTTPAndSkipUnchangedFiles() async throws {
        let http = MockHTTPClient()
        let tokenStore = MemoryCredentialStore()
        try CredentialVault.save("test-token", key: .githubToken, store: tokenStore)
        let token = try XCTUnwrap(CredentialVault.load(.githubToken, store: tokenStore))
        let unchanged = Data("# Same\n".utf8)
        let changed = Data("# Updated\n".utf8)
        let unchangedSHA = GitBlob.sha(for: unchanged)
        let previousSHA = GitBlob.sha(for: Data("# Old\n".utf8))

        http.enqueue(status: 200, json: ["full_name": "example/notes", "private": true, "default_branch": "main", "html_url": "https://github.com/example/notes"]) { $0.url?.path.hasSuffix("/repos/example/notes") == true && $0.httpMethod == "GET" }
        http.enqueue(status: 200, json: ["object": ["sha": "commit1"]]) { $0.url?.path.contains("/git/ref/heads/main") == true }
        http.enqueue(status: 200, json: ["tree": ["sha": "tree1"]]) { $0.url?.path.contains("/git/commits/commit1") == true }
        http.enqueue(status: 200, json: ["tree": [
            ["path": "same.md", "type": "blob", "sha": unchangedSHA],
            ["path": "draft.md", "type": "blob", "sha": previousSHA]
        ]]) { $0.url?.path.contains("/git/trees/tree1") == true }
        http.enqueue(status: 200, json: [
            "content": ["path": "draft.md", "sha": GitBlob.sha(for: changed), "html_url": "https://github.com/example/notes/blob/main/draft.md"],
            "commit": ["sha": "commit2", "html_url": "https://github.com/example/notes/commit/commit2"]
        ]) { $0.httpMethod == "PUT" && ($0.url?.path.contains("/contents/draft.md") == true) }

        let github = GitHubClient(http: http, token: token)
        let repository = try GitHubRepository(ownerRepo: "example/notes")
        let info = try await github.testConnection(repository: repository)
        XCTAssertEqual(info.fullName, "example/notes")
        XCTAssertTrue(info.isPrivate)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try ArchiveStore(root: root)
        _ = try store.create(name: "same", parent: store.root, isFolder: false, text: "# Same\n")
        _ = try store.create(name: "draft", parent: store.root, isFolder: false, text: "# Updated\n")
        defer { try? FileManager.default.removeItem(at: root) }

        let result = try await ArchiveBackupService(github: github).backup(store: store, repository: repository, lastKnown: ["draft.md": previousSHA, "same.md": unchangedSHA])
        XCTAssertEqual(result.uploaded, 1)
        XCTAssertEqual(result.skipped, 1)
        XCTAssertEqual(result.snapshot["same.md"], unchangedSHA)
        XCTAssertEqual(http.requests.filter { $0.httpMethod == "PUT" }.count, 1)
        XCTAssertEqual(http.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
    }

    func testBackupStopsOnRemoteConflictWithoutUploading() async throws {
        let http = MockHTTPClient()
        http.enqueue(status: 200, json: ["object": ["sha": "commit1"]]) { $0.url?.path.contains("/git/ref/heads/main") == true }
        http.enqueue(status: 200, json: ["tree": ["sha": "tree1"]]) { $0.url?.path.contains("/git/commits/commit1") == true }
        http.enqueue(status: 200, json: ["tree": [
            ["path": "note.md", "type": "blob", "sha": GitBlob.sha(for: Data("remote".utf8))]
        ]]) { $0.url?.path.contains("/git/trees/tree1") == true }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try ArchiveStore(root: root)
        _ = try store.create(name: "note", parent: store.root, isFolder: false, text: "local")
        defer { try? FileManager.default.removeItem(at: root) }

        let github = GitHubClient(http: http, token: "token")
        do {
            _ = try await ArchiveBackupService(github: github).backup(
                store: store,
                repository: try GitHubRepository(ownerRepo: "example/notes"),
                lastKnown: ["note.md": GitBlob.sha(for: Data("base".utf8))]
            )
            XCTFail("Expected a conflict")
        } catch let error as CloudError {
            XCTAssertEqual(error, .conflict("Remote backup files changed independently: note.md. Nothing was overwritten."))
        }
        XCTAssertTrue(http.requests.allSatisfy { $0.httpMethod != "PUT" })
    }

    func testWebsitePublishChecksSHAAndReturnsCommitLink() async throws {
        let http = MockHTTPClient()
        var article = Article(markdown: "Publish this.")
        article.title = "Seeking discomfort"
        article.date = "2026-04-01"
        let markdown = try WebsitePublisher.markdown(article: article, slug: "seeking-discomfort", format: .yaml)
        let existingSHA = GitBlob.sha(for: Data("old".utf8))
        http.enqueue(status: 200, json: [
            "path": "essays/seeking-discomfort.md",
            "sha": existingSHA,
            "content": Data("old".utf8).base64EncodedString(),
            "html_url": "https://github.com/example/site/blob/main/essays/seeking-discomfort.md"
        ]) { $0.httpMethod == "GET" && ($0.url?.path.contains("/contents/essays/seeking-discomfort.md") == true) }
        http.enqueue(status: 200, json: [
            "path": "essays/seeking-discomfort.md",
            "sha": existingSHA,
            "content": Data("old".utf8).base64EncodedString(),
            "html_url": "https://github.com/example/site/blob/main/essays/seeking-discomfort.md"
        ]) { $0.httpMethod == "GET" }
        http.enqueue(status: 200, json: [
            "content": ["path": "essays/seeking-discomfort.md", "sha": GitBlob.sha(for: Data(markdown.utf8)), "html_url": "https://github.com/example/site/blob/main/essays/seeking-discomfort.md"],
            "commit": ["sha": "abc123", "html_url": "https://github.com/example/site/commit/abc123"]
        ]) { $0.httpMethod == "PUT" }

        let publisher = WebsitePublisher(github: GitHubClient(http: http, token: "token"))
        let target = WebsitePublishTarget(repository: try GitHubRepository(ownerRepo: "example/site"), directory: "essays")
        let preview = try await publisher.preview(article: article, slug: "seeking-discomfort", target: target)
        XCTAssertEqual(preview.path, "essays/seeking-discomfort.md")
        XCTAssertEqual(preview.existingSHA, existingSHA)
        let result = try await publisher.publish(article: article, slug: "seeking-discomfort", target: target, expectedSHA: existingSHA)
        XCTAssertEqual(result.commitURL?.absoluteString, "https://github.com/example/site/commit/abc123")
        let put = try XCTUnwrap(http.requests.first { $0.httpMethod == "PUT" })
        let body = try XCTUnwrap(put.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["sha"] as? String, existingSHA)
    }

    func testWebsitePublishRejectsStaleSHA() async throws {
        let http = MockHTTPClient()
        var article = Article(markdown: "Publish this.")
        article.title = "Title"
        http.enqueue(status: 200, json: [
            "path": "title.md",
            "sha": "current-sha",
            "content": Data("changed remotely".utf8).base64EncodedString()
        ])
        let publisher = WebsitePublisher(github: GitHubClient(http: http, token: "token"))
        let target = WebsitePublishTarget(repository: try GitHubRepository(ownerRepo: "example/site"), directory: "")
        do {
            _ = try await publisher.publish(article: article, slug: "title", target: target, expectedSHA: "reviewed-sha")
            XCTFail("Expected a conflict")
        } catch let error as CloudError {
            XCTAssertEqual(error, .conflict("The website file changed since you reviewed it. Check the current version before publishing again."))
        }
    }

    func testXThreadPublishesWithReplyChainAndOAuth2() async throws {
        let http = MockHTTPClient()
        http.enqueue(status: 201, json: ["data": ["id": "11", "text": "First"]]) { request in
            guard let body = request.httpBody, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
            return json["text"] as? String == "First" && json["reply"] == nil
        }
        http.enqueue(status: 201, json: ["data": ["id": "12", "text": "Second"]]) { request in
            guard let body = request.httpBody, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
            let reply = json["reply"] as? [String: Any]
            return json["text"] as? String == "Second" && reply?["in_reply_to_tweet_id"] as? String == "11"
        }
        let client = XClient(http: http, oauth2AccessToken: "user-token")
        let posts = try await client.publish(posts: ["First", "Second"], username: "writer")
        XCTAssertEqual(posts.map(\.id), ["11", "12"])
        XCTAssertEqual(posts[0].url.absoluteString, "https://x.com/writer/status/11")
        XCTAssertEqual(http.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer user-token")
    }

    func testUnauthenticatedGitHubRequestFailsClearly() async throws {
        let github = GitHubClient(http: MockHTTPClient(), token: "")
        do {
            _ = try await github.testConnection(repository: try GitHubRepository(ownerRepo: "example/notes"))
            XCTFail("Expected authentication failure")
        } catch let error as CloudError {
            XCTAssertEqual(error, .unauthenticated)
        }
    }
}
