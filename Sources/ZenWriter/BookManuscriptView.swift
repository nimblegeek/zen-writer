import SwiftUI
import UniformTypeIdentifiers
import ZenCore
import AppKit

struct BookManuscriptView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var archive: ArchiveModel
    let theme: WriterTheme
    let writingFont: WriterFont
    let fontSize: Double
    var window: NSWindow?

    @State private var manifest = BookManifest()
    @State private var snapshots: [BookChapterSnapshot] = []
    @State private var progress = BookProgress(chapterCount: 0, chaptersWithVersions: 0, bookReadyCount: 0, totalWords: 0, estimatedPages: 0)
    @State private var timeline: [BookTimelineEntry] = []
    @State private var compiledMarkdown = ""
    @State private var selectedChapterID: String?
    @State private var previewVersion: BookVersion?
    @State private var previewMarkdown = ""
    @State private var title = ""
    @State private var subtitle = ""
    @State private var author = ""
    @State private var error: String?
    @State private var message: String?
    @State private var exportedURL: URL?

    private var store: BookStore { BookStore(archiveRoot: archive.root) }
    private var selectedSnapshot: BookChapterSnapshot? { snapshots.first { $0.chapter.id == selectedChapterID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(manifest.hasMetadata ? manifest.title : "Book / Manuscript")
                        .font(.system(size: 25, weight: .medium, design: .serif))
                    Text("Watch the book emerge from saved chapter versions.").font(.system(size: 12, design: .monospaced)).foregroundStyle(Color(theme.muted))
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            summary
            metadataEditor
            HStack(alignment: .top, spacing: 16) {
                chapterList.frame(width: 280)
                VStack(alignment: .leading, spacing: 12) {
                    timelineView
                    compiledPreview
                }
            }.frame(maxHeight: .infinity)
            exportBar
            if let error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            if let message { Text(message).font(.caption).foregroundStyle(Color(theme.accent)).textSelection(.enabled) }
        }
        .padding(28).frame(width: 980, height: 760)
        .background(Color(theme.surface)).foregroundStyle(Color(theme.foreground))
        .tint(Color(theme.accent)).preferredColorScheme(theme.scheme)
        .onAppear { reload() }
    }

    private var summary: some View {
        HStack(spacing: 18) {
            stat("Author", manifest.author.isEmpty ? "Not set" : manifest.author)
            stat("Words", "\(progress.totalWords)")
            stat("Pages", "~\(progress.estimatedPages)")
            stat("Chapters", "\(progress.chaptersWithVersions)/\(progress.chapterCount) saved")
            stat("Book Ready", "\(progress.bookReadyCount)")
            Spacer()
        }
        .padding(12)
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: WriterCorners.card, style: .continuous))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(.system(size: 10, design: .monospaced)).tracking(1.2).foregroundStyle(Color(theme.muted))
            Text(value).font(WriterFont.workSans.swiftUI(size: 13, semibold: true))
        }
    }

    private var metadataEditor: some View {
        HStack {
            TextField("Book title", text: $title)
            TextField("Subtitle", text: $subtitle)
            TextField("Author", text: $author)
            Button("Save details") { saveMetadata() }
        }.textFieldStyle(.roundedBorder)
    }

    private var chapterList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CHAPTERS").font(.system(size: 10, design: .monospaced)).tracking(1.4).foregroundStyle(Color(theme.muted))
            if snapshots.isEmpty {
                Text("Save a Book Version from Export & Publish to begin the manuscript.")
                    .font(.system(size: 12)).foregroundStyle(Color(theme.muted))
                    .padding(.top, 8)
            } else {
                List {
                    ForEach(snapshots, id: \.chapter.id) { snapshot in
                        chapterRow(snapshot)
                            .listRowBackground(selectedChapterID == snapshot.chapter.id ? Color(theme.selection) : Color.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { select(snapshot) }
                    }
                    .onMove(perform: move)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(maxHeight: .infinity)
            }
        }
        .padding(12)
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: WriterCorners.card, style: .continuous))
    }

    private func chapterRow(_ snapshot: BookChapterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(snapshot.chapter.order). \(snapshot.chapter.title)").font(WriterFont.workSans.swiftUI(size: 13, semibold: true)).lineLimit(1)
                Spacer()
                Text(snapshot.chapter.status.label)
                    .font(.system(size: 10, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Color(theme.selection), in: Capsule())
            }
            HStack {
                Text("\(snapshot.wordCount) words · \(snapshot.chapter.versionCount) \(snapshot.chapter.versionCount == 1 ? "version" : "versions")")
                    .font(.system(size: 11)).foregroundStyle(Color(theme.muted))
                Spacer()
                Button { move(snapshot.chapter.id, by: -1) } label: { Image(systemName: "chevron.up") }
                    .disabled(snapshot.chapter.order == 1)
                Button { move(snapshot.chapter.id, by: 1) } label: { Image(systemName: "chevron.down") }
                    .disabled(snapshot.chapter.order == snapshots.count)
                Button("Open") { open(snapshot.chapter) }.disabled(snapshot.chapter.sourcePath == nil)
            }.buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private var timelineView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("EVOLUTION / REVISION TIMELINE").font(.system(size: 10, design: .monospaced)).tracking(1.4).foregroundStyle(Color(theme.muted))
            if timeline.isEmpty {
                Text("Saved book versions will appear here as the manuscript grows.").font(.system(size: 12)).foregroundStyle(Color(theme.muted))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(timeline) { entry in
                            Button {
                                previewTimeline(entry)
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Circle().fill(Color(theme.accent)).frame(width: 7, height: 7).padding(.top, 5)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Ch. \(entry.chapterOrder) · \(entry.chapterTitle) · v\(entry.version.number)")
                                            .font(WriterFont.workSans.swiftUI(size: 12, semibold: true))
                                        Text(entry.version.savedAt.formatted(date: .abbreviated, time: .shortened) + (entry.version.note.isEmpty ? "" : " · \(entry.version.note)"))
                                            .font(.system(size: 11)).foregroundStyle(Color(theme.muted))
                                    }
                                    Spacer()
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height: 120)
            }
            if let previewVersion {
                Text("Viewing version \(previewVersion.number)").font(.caption).foregroundStyle(Color(theme.muted))
            }
        }
        .padding(12)
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: WriterCorners.card, style: .continuous))
    }

    private var compiledPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(previewVersion == nil ? "COMPILED BOOK PREVIEW" : "SAVED VERSION PREVIEW")
                .font(.system(size: 10, design: .monospaced)).tracking(1.4).foregroundStyle(Color(theme.muted))
            MarkdownPreview(
                markdown: previewVersion == nil ? compiledMarkdown : previewMarkdown,
                theme: theme,
                fontSize: fontSize,
                writingFont: writingFont
            )
            .frame(minHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(theme.muted).opacity(0.2)))
        }
    }

    private var exportBar: some View {
        HStack {
            Button("Show Book folder") {
                NSWorkspace.shared.open(store.bookDirectory)
            }.disabled(!store.exists)
            if previewVersion != nil {
                Button("Show compiled book") { previewVersion = nil; previewMarkdown = "" }
            }
            Spacer()
            if let exportedURL { Button("Show export in Finder") { NSWorkspace.shared.activateFileViewerSelecting([exportedURL]) } }
            Button("Export Markdown…") { export(kind: .markdown) }.disabled(snapshots.isEmpty)
            Button("Export HTML Book…") { export(kind: .html) }.buttonStyle(.borderedProminent).disabled(snapshots.isEmpty)
        }
    }

    private func reload() {
        error = nil
        do {
            manifest = try store.load()
            snapshots = try store.snapshots()
            progress = try store.progress()
            timeline = try store.timeline()
            compiledMarkdown = try store.exists ? store.compiledMarkdown() : "# Untitled Book\n\nSave a Book Version to begin.\n"
            title = manifest.title
            subtitle = manifest.subtitle
            author = manifest.author
            if selectedChapterID == nil { selectedChapterID = snapshots.first?.chapter.id }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveMetadata() {
        do {
            manifest = try store.updateMetadata(title: title, subtitle: subtitle, author: author)
            message = "Book details saved in Book/book.json."
            reload()
        } catch { self.error = error.localizedDescription }
    }

    private func select(_ snapshot: BookChapterSnapshot) {
        selectedChapterID = snapshot.chapter.id
        previewVersion = nil
        previewMarkdown = ""
    }

    private func previewTimeline(_ entry: BookTimelineEntry) {
        guard let chapter = manifest.chapter(id: entry.chapterID) else { return }
        do {
            previewMarkdown = try store.versionMarkdown(chapter: chapter, version: entry.version)
            previewVersion = entry.version
            selectedChapterID = chapter.id
        } catch { self.error = error.localizedDescription }
    }

    private func move(_ chapterID: String, by offset: Int) {
        do {
            _ = try store.moveChapter(id: chapterID, by: offset)
            reload()
        } catch { self.error = error.localizedDescription }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        guard let source = offsets.first, snapshots.indices.contains(source) else { return }
        let chapter = snapshots[source].chapter
        let target = destination > source ? destination : destination + 1
        do {
            _ = try store.moveChapter(id: chapter.id, to: target)
            reload()
        } catch { self.error = error.localizedDescription }
    }

    private func open(_ chapter: BookChapter) {
        guard let path = chapter.sourcePath else { return }
        archive.open(archive.root.appendingPathComponent(path), from: window)
    }

    private enum ExportKind { case markdown, html }

    private func export(kind: ExportKind) {
        error = nil; message = nil
        do {
            let panel = NSSavePanel()
            let slug = Article.slug(from: manifest.title.isEmpty ? "manuscript" : manifest.title)
            switch kind {
            case .markdown:
                panel.allowedContentTypes = [.markdown]
                panel.nameFieldStringValue = "\(slug.isEmpty ? "manuscript" : slug).md"
                panel.message = "Save the compiled manuscript as Markdown."
            case .html:
                panel.allowedContentTypes = [.html]
                panel.nameFieldStringValue = "\(slug.isEmpty ? "manuscript" : slug).html"
                panel.message = "Save a self-contained HTML book for Safari, print, or beta readers."
            }
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let contents = kind == .markdown ? try store.compiledMarkdown() : try store.compiledHTML()
            try contents.write(to: url, atomically: true, encoding: .utf8)
            exportedURL = url
            message = "Exported \(url.lastPathComponent)."
        } catch { self.error = error.localizedDescription }
    }
}
