import SwiftUI
import ZenCore
import UniformTypeIdentifiers
import AppKit

private enum PublishTab: String, CaseIterable, Identifiable {
    case local = "Local"
    case website = "Website"
    case x = "X"
    case book = "Book"
    var id: String { rawValue }
}

struct ArticleExportView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("articleExportDirectory") private var directoryPath = ""
    @AppStorage(CloudPreferences.websiteOwnerRepo) private var websiteOwnerRepo = ""
    @AppStorage(CloudPreferences.websiteBranch) private var websiteBranch = "main"
    @AppStorage(CloudPreferences.websiteDirectory) private var websiteDirectory = ""
    @AppStorage(CloudPreferences.websiteFormat) private var websiteFormat = FrontmatterFormat.yaml.rawValue
    @AppStorage(CloudPreferences.websiteMode) private var websiteMode = WebsitePublishMode.commit.rawValue
    @AppStorage(CloudPreferences.stealthEnabled) private var stealthEnabled = true
    @AppStorage(CloudPreferences.stealthPhrases) private var stealthPhrases = StealthCheck.defaultPhrases.joined(separator: ", ")
    @AppStorage(CloudPreferences.xUsername) private var xUsername = ""
    let source: String
    let fileURL: URL?
    let archiveRoot: URL
    let theme: WriterTheme
    let writingFont: WriterFont
    let fontSize: Double
    let updateDocument: (String) -> Void
    var openManuscript: () -> Void = {}
    @State private var tab: PublishTab = .local
    @State private var article: Article
    @State private var slug: String
    @State private var prepared: PreparedExport?
    @State private var savedURL: URL?
    @State private var message: String?
    @State private var error: String?
    @State private var confirmReplace = false
    @State private var websitePreview: WebsitePublishPreview?
    @State private var websiteResult: WebsitePublishResult?
    @State private var publishing = false
    @State private var confirmPublish = false
    @State private var confirmPost = false
    @State private var threadPosts: [String] = [""]
    @State private var publishedPosts: [XPublishedPost] = []
    @State private var copiedPackage = false
    @State private var bookTitle = ""
    @State private var bookSubtitle = ""
    @State private var bookAuthor = ""
    @State private var chapterTitle = ""
    @State private var chapterOrder = 1
    @State private var chapterStatus = ChapterStatus.drafting
    @State private var revisionNote = ""
    @State private var bookStatus: BookDraftStatus?
    @State private var selectedBookVersion: BookVersion?
    @State private var selectedVersionMarkdown = ""
    @State private var bookSavedURL: URL?

    init(source: String, fileURL: URL?, archiveRoot: URL, theme: WriterTheme, writingFont: WriterFont = .workSans, fontSize: Double = 16, updateDocument: @escaping (String) -> Void, openManuscript: @escaping () -> Void = {}) {
        self.source = source; self.fileURL = fileURL; self.archiveRoot = archiveRoot
        self.theme = theme; self.writingFont = writingFont; self.fontSize = fontSize; self.updateDocument = updateDocument
        self.openManuscript = openManuscript
        let parsed = Article(markdown: source).preparedForExport
        _article = State(initialValue: parsed)
        let filename = fileURL?.deletingPathExtension().lastPathComponent ?? ""
        _slug = State(initialValue: Article.validSlug(filename) ? filename : Article.slug(from: parsed.title))
        _threadPosts = State(initialValue: XText.splitThread(parsed.excerpt.isEmpty ? parsed.title : parsed.excerpt))
    }

    private var publication: Publication? { try? Publication(article: article, slug: slug) }
    private var format: FrontmatterFormat { FrontmatterFormat(rawValue: websiteFormat) ?? .yaml }
    private var mode: WebsitePublishMode { WebsitePublishMode(rawValue: websiteMode) ?? .commit }
    private var websiteMarkdown: String { (try? WebsitePublisher.markdown(article: article, slug: slug, format: format)) ?? article.markdown(format: format) }
    private var websitePath: String {
        let directory = GitHubRepository.normalizedPath(websiteDirectory)
        return directory.isEmpty ? "\(slug).md" : "\(directory)/\(slug).md"
    }
    private var stealthMatches: [StealthMatch] {
        guard stealthEnabled else { return [] }
        return StealthCheck.scan(article.title + "\n" + article.excerpt + "\n" + article.body + "\n" + threadPosts.joined(separator: "\n"), phrases: StealthCheck.parsePhrases(stealthPhrases))
    }
    private var fingerprint: String { article.markdown + "\n" + slug + "\n" + directoryPath + websiteOwnerRepo + websiteDirectory + websiteFormat + websiteMode }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("From a thought to an article.").font(.system(size: 25, weight: .medium, design: .serif))
                    Text("Export & Publish").font(.system(size: 12, design: .monospaced)).foregroundStyle(Color(theme.muted))
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("Destination", selection: $tab) {
                ForEach(PublishTab.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if tab != .book {
                Form {
                    TextField("Title", text: $article.title)
                    HStack {
                        TextField("Filename", text: $slug)
                        Button("From title") { slug = Article.slug(from: article.title) }
                    }
                    TextField("Date", text: $article.date, prompt: Text("YYYY-MM-DD"))
                    TextField("Excerpt", text: $article.excerpt, axis: .vertical).lineLimit(2...3)
                }.textFieldStyle(.roundedBorder)
            }
            ScrollView {
                switch tab {
                case .local: localTab
                case .website: websiteTab
                case .x: xTab
                case .book: bookTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            if let message { Text(message).font(.caption).foregroundStyle(Color(theme.accent)).textSelection(.enabled) }
        }
        .padding(28).frame(width: 740, height: 760)
        .background(Color(theme.surface)).foregroundStyle(Color(theme.foreground))
        .tint(Color(theme.accent)).preferredColorScheme(theme.scheme)
        .onAppear { loadBookState() }
        .onChange(of: tab) { _, value in if value == .book { loadBookState() } }
        .onChange(of: fingerprint) { _, _ in
            prepared = nil; error = nil; message = nil; savedURL = nil
            websitePreview = nil; websiteResult = nil; publishedPosts = []; copiedPackage = false
        }
        .alert("Replace the existing article?", isPresented: $confirmReplace) {
            Button("Cancel", role: .cancel) { prepared = nil }
            Button("Replace article", role: .destructive) { if let prepared { save(prepared) } }
        } message: {
            Text("\(slug).md already exists in the selected folder. Replacing it updates that local file.")
        }
        .alert(websitePreview?.isUpdate == true ? "Update the website file?" : "Publish this article?", isPresented: $confirmPublish) {
            Button("Cancel", role: .cancel) {}
            Button(mode == .pullRequest ? "Open Pull Request" : "Publish") { Task { await publishWebsite() } }
        } message: {
            Text(websitePreview.map { "\($0.path)\n\($0.isUpdate ? "The existing file SHA will be checked before updating." : "A new file will be created.")" } ?? websitePath)
        }
        .alert(threadPosts.count > 1 ? "Publish this thread to X?" : "Publish this post to X?", isPresented: $confirmPost) {
            Button("Cancel", role: .cancel) {}
            Button("Publish to X") { Task { await publishToX() } }
        } message: {
            Text("This sends \(threadPosts.count) \(threadPosts.count == 1 ? "post" : "posts") with the saved X credentials.")
        }
    }

    private var localTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(slug.isEmpty ? "your-article" : slug).md").font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(theme.muted))
            MarkdownPreview(markdown: article.markdown, theme: theme, fontSize: fontSize, writingFont: writingFont)
                .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(theme.muted).opacity(0.2)))
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quick export folder · optional").font(.caption).bold()
                    Text(directoryPath.isEmpty ? "No folder selected" : directoryPath).font(.system(size: 10, design: .monospaced)).foregroundStyle(Color(theme.muted)).lineLimit(1).truncationMode(.middle).help(directoryPath)
                }
                Spacer()
                if !directoryPath.isEmpty { Button("Clear") { directoryPath = "" } }
                Button("Choose…") { chooseDirectory() }
            }
            HStack {
                Button("Export Markdown…") { export() }.disabled(publication == nil)
                Button("Apply metadata") { updateDocument(article.markdown); message = "Metadata applied. Use ⌘S to save your document." }.disabled(publication == nil)
                Spacer()
                if let savedURL { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([savedURL]) } }
                Button("Save to folder") { prepareSave() }.buttonStyle(.borderedProminent).disabled(publication == nil || directoryPath.isEmpty)
            }
            Text("Export anywhere you like. Choose a blog’s articles folder for a shortcut, or keep your writing completely separate.")
                .font(.system(size: 11)).foregroundStyle(Color(theme.muted))
        }
    }

    private var websiteTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("owner/repo", text: $websiteOwnerRepo)
                TextField("Branch", text: $websiteBranch).frame(width: 120)
            }.textFieldStyle(.roundedBorder)
            HStack {
                TextField("Directory", text: $websiteDirectory, prompt: Text("essays"))
                Picker("Format", selection: $websiteFormat) {
                    ForEach(FrontmatterFormat.allCases) { Text($0.label).tag($0.rawValue) }
                }.frame(width: 180)
                Picker("Mode", selection: $websiteMode) {
                    ForEach(WebsitePublishMode.allCases) { Text($0.label).tag($0.rawValue) }
                }.frame(width: 190)
            }.textFieldStyle(.roundedBorder)
            Text(websitePreview?.path ?? websitePath).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(theme.muted)).textSelection(.enabled)
            ScrollView {
                Text(websiteMarkdown).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 220)
            .padding(10)
            .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(theme.muted).opacity(0.2)))
            if let preview = websitePreview {
                Text(preview.isUnchanged ? "The website already has this version." : preview.isUpdate ? "An existing file will be updated after its SHA is checked." : "This will create a new website file.")
                    .font(.caption).foregroundStyle(Color(theme.muted))
            }
            HStack {
                Button("Review website file") { Task { await reviewWebsite() } }.disabled(publishing || publication == nil)
                Spacer()
                if let url = websiteResult?.primaryURL {
                    Link(websiteResult?.pullRequestURL == nil ? "Open commit" : "Open pull request", destination: url)
                }
                Button(mode == .pullRequest ? "Open Pull Request" : "Publish to website") { confirmPublish = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(publishing || websitePreview == nil || websitePreview?.isUnchanged == true)
            }
            Text("Publishing uses the GitHub token saved in Keychain. Configure the repository here or in Connections & Backup.")
                .font(.system(size: 11)).foregroundStyle(Color(theme.muted))
        }
    }

    private var xTab: some View {
        let package = XArticlePackager.package(markdown: article.markdown)
        return VStack(alignment: .leading, spacing: 12) {
            Toggle("Stealth Check", isOn: $stealthEnabled)
            if stealthEnabled {
                if stealthMatches.isEmpty {
                    Text("No configured phrases found.").font(.caption).foregroundStyle(Color(theme.muted))
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Possible unpublished-book references").font(.caption).bold()
                        ForEach(stealthMatches) { match in
                            Text("“\(match.phrase)” · \(match.snippet)")
                                .font(.system(size: 11, design: .monospaced))
                                .padding(6)
                                .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
            HStack {
                Button("Copy Rich Text for X Articles") { copyPackage(package) }
                Button("Open X Articles Composer") {
                    if let url = URL(string: "https://x.com/compose/articles") { NSWorkspace.shared.open(url) }
                }
                if copiedPackage { Text("Copied HTML, RTF, and Markdown.").font(.caption).foregroundStyle(Color(theme.accent)) }
            }
            Divider()
            Text("COMPANION POST OR THREAD").font(.system(size: 10, design: .monospaced)).tracking(1.4).foregroundStyle(Color(theme.muted))
            ForEach(threadPosts.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 4) {
                    ThreadPostEditor(text: $threadPosts[index], theme: theme)
                        .frame(height: 64)
                        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(theme.muted).opacity(0.2)))
                    HStack {
                        let remaining = XText.remaining(threadPosts[index])
                        Text("\(XText.weightedLength(threadPosts[index])) / \(XText.limit)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(remaining < 0 ? Color.red : Color(theme.muted))
                        Spacer()
                        if threadPosts.count > 1 {
                            Button("Remove") { threadPosts.remove(at: index) }.disabled(threadPosts.count == 1)
                        }
                    }
                }
            }
            HStack {
                Button("Add post") { threadPosts.append("") }
                Button("Split into thread") { threadPosts = XText.splitThread(threadPosts.joined(separator: "\n\n")) }
                Spacer()
                Button(threadPosts.count > 1 ? "Publish thread" : "Publish post") { confirmPost = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(publishing)
            }
            if let first = publishedPosts.first {
                Link("Open published post", destination: first.url)
                ForEach(publishedPosts.dropFirst(), id: \.id) { post in
                    Link(post.url.absoluteString, destination: post.url).font(.caption)
                }
            }
            Text("X Articles have no public publish API, so rich text is copied for the composer. Direct posts use the X credentials saved in Keychain.")
                .font(.system(size: 11)).foregroundStyle(Color(theme.muted))
        }
    }

    private var bookStore: BookStore { BookStore(archiveRoot: archiveRoot) }
    private var sourcePath: String? {
        guard let fileURL else { return nil }
        let path = fileURL.standardizedFileURL.path
        let root = archiveRoot.standardizedFileURL.path
        guard path.hasPrefix(root + "/") else { return nil }
        return String(path.dropFirst(root.count + 1))
    }

    private var bookTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save a dedicated book edition of this text. The standalone essay stays unchanged.")
                .font(.system(size: 12)).foregroundStyle(Color(theme.muted))
            Form {
                TextField("Book title", text: $bookTitle)
                TextField("Subtitle", text: $bookSubtitle)
                TextField("Author", text: $bookAuthor)
                TextField("Chapter title", text: $chapterTitle)
                Stepper("Chapter \(chapterOrder)", value: $chapterOrder, in: 1...999)
                Picker("Status", selection: $chapterStatus) {
                    ForEach(ChapterStatus.allCases) { Text($0.label).tag($0) }
                }
                TextField("Revision note", text: $revisionNote, prompt: Text("Optional, e.g. tightened the opening"))
            }.textFieldStyle(.roundedBorder)
            bookStatusLine
            if let chapter = bookStatus?.chapter, !chapter.versions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SAVED VERSIONS").font(.system(size: 10, design: .monospaced)).tracking(1.4).foregroundStyle(Color(theme.muted))
                    ForEach(chapter.versions.reversed()) { version in
                        Button {
                            browse(version, chapter: chapter)
                        } label: {
                            HStack {
                                Text("v\(version.number)").font(.system(size: 11, design: .monospaced))
                                Text(version.savedAt.formatted(date: .abbreviated, time: .shortened))
                                if !version.note.isEmpty { Text("· \(version.note)").foregroundStyle(Color(theme.muted)) }
                                Spacer()
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            MarkdownPreview(
                markdown: selectedVersionMarkdown.isEmpty ? BookStore.editionMarkdown(title: chapterTitle.isEmpty ? article.title : chapterTitle, source: source) : selectedVersionMarkdown,
                theme: theme,
                fontSize: fontSize,
                writingFont: writingFont
            )
            .frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(theme.muted).opacity(0.2)))
            HStack {
                Button("Save Book Version") { saveBookVersion() }.buttonStyle(.borderedProminent)
                if selectedBookVersion != nil {
                    Button("Show current draft") { selectedBookVersion = nil; selectedVersionMarkdown = "" }
                }
                Spacer()
                if let bookSavedURL { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([bookSavedURL]) } }
                Button("Open Manuscript") { openManuscript() }
            }
            Text("Book files live in the archive’s Book folder as book.json plus Markdown chapter and version files, so private GitHub backup includes every edition.")
                .font(.system(size: 11)).foregroundStyle(Color(theme.muted))
        }
    }

    private var bookStatusLine: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let status = bookStatus, status.versionCount > 0 {
                Text("This document already has a Book Version · \(status.versionCount) \(status.versionCount == 1 ? "version" : "versions")" + (status.lastSavedAt.map { " · last saved \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""))
                    .font(.caption)
                Text(status.hasUnsavedChanges ? "The current draft has unsaved changes compared with the latest Book Version." : "The current draft matches the latest Book Version.")
                    .font(.caption).foregroundStyle(status.hasUnsavedChanges ? Color.orange : Color(theme.muted))
            } else {
                Text("No Book Version has been saved for this document yet.").font(.caption).foregroundStyle(Color(theme.muted))
            }
        }
    }

    private func loadBookState() {
        error = nil
        do {
            let manifest = try bookStore.load()
            if bookTitle.isEmpty { bookTitle = manifest.title }
            if bookSubtitle.isEmpty { bookSubtitle = manifest.subtitle }
            if bookAuthor.isEmpty { bookAuthor = manifest.author }
            let status = try bookStore.draftStatus(sourceMarkdown: source, sourcePath: sourcePath, chapterTitle: chapterTitle.isEmpty ? article.title : chapterTitle)
            bookStatus = status
            if let chapter = status.chapter {
                chapterTitle = chapter.title
                chapterOrder = chapter.order
                chapterStatus = chapter.status
            } else {
                if chapterTitle.isEmpty { chapterTitle = article.title }
                chapterOrder = max(1, (manifest.orderedChapters.last?.order ?? 0) + 1)
            }
        } catch { self.error = error.localizedDescription }
    }

    private func saveBookVersion() {
        error = nil; message = nil
        do {
            let result = try bookStore.saveBookVersion(
                BookSaveRequest(
                    sourceMarkdown: source,
                    sourcePath: sourcePath,
                    chapterTitle: chapterTitle,
                    chapterOrder: chapterOrder,
                    status: chapterStatus,
                    revisionNote: revisionNote,
                    bookTitle: bookTitle,
                    bookSubtitle: bookSubtitle,
                    bookAuthor: bookAuthor
                )
            )
            bookSavedURL = result.chapterURL
            revisionNote = ""
            selectedBookVersion = nil
            selectedVersionMarkdown = ""
            loadBookState()
            NotificationCenter.default.post(name: .zenWriterDocumentSaved, object: nil)
            if result.createdNewVersion {
                message = "Saved Book Version \(result.version.number) of “\(result.chapter.title)”."
            } else {
                message = "This Book Version is already saved."
            }
        } catch { self.error = error.localizedDescription }
    }

    private func browse(_ version: BookVersion, chapter: BookChapter) {
        do {
            selectedVersionMarkdown = try bookStore.versionMarkdown(chapter: chapter, version: version)
            selectedBookVersion = version
        } catch { self.error = error.localizedDescription }
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        panel.message = "Choose any folder for your exported articles."
        if !directoryPath.isEmpty { panel.directoryURL = URL(fileURLWithPath: directoryPath) }
        if panel.runModal() == .OK, let url = panel.url { directoryPath = url.path }
    }
    private func prepareSave() {
        error = nil; message = nil
        do {
            let publication = try Publication(article: article, slug: slug)
            let prepared = try ArticleExporter.prepare(publication, directory: URL(fileURLWithPath: directoryPath))
            self.prepared = prepared
            if prepared.isUpdate && !prepared.isUnchanged { confirmReplace = true }
            else { save(prepared) }
        } catch { self.error = error.localizedDescription }
    }
    private func save(_ prepared: PreparedExport) {
        do {
            savedURL = try ArticleExporter.save(prepared)
            updateDocument(prepared.publication.markdown)
            message = prepared.isUnchanged ? "This version is already saved in the selected folder." : "Saved \(slug).md in your export folder."
        } catch { self.error = error.localizedDescription }
        self.prepared = nil
    }
    private func export() {
        guard let publication else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.markdown]
        panel.nameFieldStringValue = publication.slug + ".md"
        panel.message = "Save a Markdown file with article metadata."
        if panel.runModal() == .OK, let url = panel.url {
            do { try publication.markdown.write(to: url, atomically: true, encoding: .utf8); message = "Exported \(url.lastPathComponent)." }
            catch { self.error = error.localizedDescription }
        }
    }
    private func reviewWebsite() async {
        publishing = true; error = nil; message = nil
        defer { publishing = false }
        do {
            let target = try currentWebsiteTarget()
            websitePreview = try await WebsitePublisher(github: CloudPreferences.githubClient()).preview(article: article, slug: slug, target: target)
            message = "Reviewed \(websitePreview?.path ?? websitePath)."
        } catch { self.error = error.localizedDescription }
    }
    private func publishWebsite() async {
        publishing = true; error = nil; message = nil
        defer { publishing = false }
        do {
            let target = try currentWebsiteTarget()
            let result = try await WebsitePublisher(github: CloudPreferences.githubClient()).publish(
                article: article, slug: slug, target: target, expectedSHA: websitePreview?.existingSHA
            )
            websiteResult = result
            updateDocument(article.markdown(format: format))
            if result.unchanged { message = "The website already has this version of \(result.path)." }
            else if result.pullRequestURL != nil { message = "Opened a pull request for \(result.path)." }
            else { message = "Published \(result.path)." }
        } catch { self.error = error.localizedDescription }
    }
    private func currentWebsiteTarget() throws -> WebsitePublishTarget {
        let repository = try GitHubRepository(ownerRepo: websiteOwnerRepo, branch: websiteBranch)
        return WebsitePublishTarget(repository: repository, directory: websiteDirectory, format: format, mode: mode)
    }
    private func copyPackage(_ package: XArticlePackage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(package.html, forType: .html)
        pasteboard.setString(package.markdown, forType: .string)
        if let rtf = package.rtf.data(using: .utf8) {
            pasteboard.setData(rtf, forType: .rtf)
        }
        copiedPackage = true
        message = "Copied rich text for X Articles."
    }
    private func publishToX() async {
        publishing = true; error = nil; message = nil
        defer { publishing = false }
        do {
            try XText.validate(threadPosts)
            let username = xUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            publishedPosts = try await CloudPreferences.xClient().publish(posts: threadPosts, username: username.isEmpty ? nil : username)
            if let url = publishedPosts.first?.url { message = "Published \(url.absoluteString)" }
        } catch { self.error = error.localizedDescription }
    }
}

private struct ThreadPostEditor: NSViewRepresentable {
    @Binding var text: String
    let theme: WriterTheme

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = true
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        let editor = NSTextView()
        editor.isRichText = false
        editor.drawsBackground = true
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = NSSize(width: 8, height: 8)
        editor.font = .systemFont(ofSize: 13)
        editor.delegate = context.coordinator
        editor.string = text
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        scroll.documentView = editor
        applyTheme(scroll: scroll, editor: editor)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? NSTextView else { return }
        if editor.string != text { editor.string = text }
        applyTheme(scroll: scroll, editor: editor)
    }

    private func applyTheme(scroll: NSScrollView, editor: NSTextView) {
        scroll.backgroundColor = theme.background
        editor.backgroundColor = theme.background
        editor.textColor = theme.foreground
        editor.insertionPointColor = theme.accent
        editor.font = .systemFont(ofSize: 13)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ThreadPostEditor
        init(_ parent: ThreadPostEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            parent.text = editor.string
        }
    }
}
