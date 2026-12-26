# Zen Writer

An open-source native macOS Markdown writing app, built as a personal space for clear thinking. SwiftUI for the window and document lifecycle, AppKit for the text editor. Plain UTF-8 Markdown files; no database and no runtime web view.

## Run

The app requires macOS 14 or newer. It runs by itself: no website, local web server, browser, account, or internet connection is needed.

To build from source, use Xcode or working Swift command-line tools with Swift 6.0 or newer. Clone the repository over HTTPS; no GitHub account is required to clone a public repository.

```sh
git clone https://github.com/nimblegeek/zen-writer.git
cd zen-writer
./scripts/build-app.sh
open 'build/Zen Writer.app'
```

Open `Package.swift` in Xcode to work on the source. `./scripts/test.sh` runs the core tests with the same toolchain. The build script prefers the installed Xcode toolchain when available, without changing the machine's global developer directory.

Copy `build/Zen Writer.app` into `~/Applications` or `/Applications` to install it. The app bundle contains everything it needs; the source project is only needed for development.

The generated app is ad-hoc signed for local use and is not notarized by Apple. The GitHub releases are preview builds for Apple Silicon Macs running macOS 14 or newer; downloaded copies may be blocked by Gatekeeper. Building from source is available with the commands above.

## Releases

Pull requests to `main` run `./scripts/test.sh` and `./scripts/build-app.sh` on an Apple Silicon macOS runner. Each merge to `main` packages the app and updates the rolling [latest release](https://github.com/nimblegeek/zen-writer/releases/tag/latest) with the ZIP and SHA-256 checksum. Pushing a `v*` tag publishes a matching versioned release.

[GitHub releases](https://github.com/nimblegeek/zen-writer/releases) contain the app ZIP and a SHA-256 checksum. Extract the ZIP and copy `Zen Writer.app` into `~/Applications`. Your writing archive is stored separately from the app bundle and is preserved when the app is replaced. There is no automatic updater.

To test, build, verify the local signature, and package a release for your Mac’s architecture:

```sh
./scripts/package-release.sh
```

Artifacts are written to `build/releases/`, which is excluded from Git. The package contains the app, not your archive or document preferences.

## Writing

- **⌘N / ⌘O / ⌘S**: new, open, and save a normal `.md` file. macOS handles document autosave and multiple windows.
- **⌘F**: find in the native editor. Standard undo, spelling, and text editing shortcuts work.
- **⇧⌘P**: switch between Markdown and a native reading preview.
- **⇧⌘F**: focus mode; repeat to leave.
- **Aa** opens the font and appearance panel: **Work Sans** for writing, **Noto Serif** for essays and reading, **Menlo** for technical documents, and **Circular style**. Work Sans and Noto Serif are bundled with their SIL OFL licenses. Menlo is included with macOS. Existing JetBrains Mono preferences migrate to Menlo. Circular uses an installed Circular font when available, otherwise macOS’s Avenir Next; the interface names the actual font. Font family, text size, and the **Gruvbox Light**, **Gruvbox Dark**, or **Tokyo Night** theme persist across launches. The editor and reading preview use the selected font; code blocks in the preview use Menlo.
- The preview handles headings, paragraphs, links, emphasis, basic lists, quotes, and fenced code. It is a reading preview, not an exact renderer of the website. Embedded media, tables, and nested lists remain in the Markdown but are not fully rendered in this first version.

## Window and menus

The app has softly rounded, continuous window corners and its own themed title bar, window buttons, document strip, archive selection, and font/document menus. Drag an empty part of the top bar to move the window; double-click it to zoom. The top-left controls close, minimize, and maximize or restore the window. Closing still uses macOS document handling to protect unsaved writing.

The **…** menu contains New, Open, Save, Export & Publish, Book / Manuscript, and Connections & Backup. The macOS global menu bar, keyboard shortcuts, and standard file dialogs remain available. Appearance changes only affect how Markdown is displayed, never the file’s contents.

## Local writing archive

**⌘B** shows or hides the sidebar, also available through the toolbar or **Archive** menu. Use the folder and pencil buttons to create folders and Markdown texts inside the selected folder. Subfolders are supported. Right-click an item to rename it, move it to another folder, reveal it in Finder, or **Move to Trash…**. Confirming moves the file or entire folder (including everything inside) to macOS Trash, where it can be restored. Open texts are saved before their windows close; a save or Trash failure leaves the item in place.

The archive starts in `~/Library/Application Support/Zen Writer/Archive`. It contains ordinary `.md` files and folders, with no account or database. Click **Local files** to open that folder in Finder. The sidebar’s **…** menu shows the full folder path and lets you copy it. It can also import Markdown files (copies; originals stay in place), reveal the archive in Finder, select another archive folder, or refresh the list. Choosing a different folder does not move your existing files. The selected archive and sidebar visibility persist across launches.

Selecting a text opens it in the app’s themed document strip, backed by native macOS documents. Existing documents stay open, preserving edits and undo history; use **⌘S** to save immediately. Renaming or moving an open text uses macOS document handling. Close texts inside a folder before moving or renaming that folder. Existing files are never silently replaced. Files created elsewhere appear after returning to the app or choosing **Refresh archive**. **⌘N** creates an unsaved document; **⌘S** lets you choose its location, which can be outside the archive. Creating a text from the sidebar saves it directly inside the selected archive folder.

## Optional article export and publishing

**Export** opens **Export & Publish** for title, filename, publication date, excerpt, and a preview. **Apply metadata** adds frontmatter to the document. **Export Markdown…** saves the article anywhere using the standard Save dialog.

You can optionally choose a **Quick export folder**. **Save to folder** then writes `<filename>.md` there, with confirmation before replacing an existing file. Concurrent changes are detected before replacement. No website folder is selected by default. **Clear** disconnects the shortcut.

Local export remains available with no account and no network. Cloud features stay off until you configure them.

A matching first Markdown heading becomes the article title, avoiding a duplicate heading in the body. Existing frontmatter fields are preserved. Export currently handles text; media attachments remain separate files.

## Book / Manuscript

**Export & Publish** includes a **Book** tab for saving a dedicated book edition of the current text. The standalone essay or blog file stays unchanged. Set the book title, subtitle, and author once, then confirm the chapter title, order, status (`Outline`, `Drafting`, `Refining`, or `Book Ready`), and an optional revision note. **Save Book Version** writes a clean chapter Markdown file and a timestamped snapshot so you can browse how that chapter evolved.

Book data lives in the active archive as ordinary files:

- `Book/book.json` — title, author, chapter order, status, and version history
- `Book/chapters/` — the latest book edition of each chapter
- `Book/versions/` — timestamped Markdown snapshots of every saved book version

The writing sidebar hides this managed `Book` folder so manuscript snapshots stay separate from everyday drafts. Open **Book / Manuscript** from the toolbar, the **…** menu, the Archive sidebar, or the **Archive** menu to see total word count, estimated pages (~250 words/page), chapter progress, a revision timeline, drag-or-button chapter reordering, and a compiled preview in the active writing font and theme.

**Export Book** can save a compiled Markdown manuscript or a self-contained HTML book reader with a title page, table of contents, chapter breaks, and print-to-PDF styling. Book titles, authors, and chapter lists are yours to fill in; nothing is hardcoded.

## Optional connections, backup, and publishing

**Connections & Backup** is available from the toolbar, the document menu, and the Archive menu. GitHub and X credentials are stored in macOS Keychain, never in `UserDefaults` or plain files. Repository names, branches, folders, and other non-secret settings are yours to fill in.

- **Private GitHub backup.** Configure `owner/repo`, branch, and an optional base path, then **Test connection**. **Back up Archive Now** syncs the active archive’s folders and Markdown files through the GitHub REST API, including the `Book/` manifest and saved book-version files. Unchanged files are skipped by Git blob SHA. If a remote file changed independently, the backup stops instead of overwriting it. **Auto-back up on save** is optional. The sheet shows the last backup time, file count, and errors if you are offline or unauthenticated.
- **Website (GitHub).** The Export & Publish sheet can commit a Markdown file to a repository you choose, or open a pull request. Set `owner/repo`, branch, directory, YAML or JSON-header frontmatter, and review the exact path and generated Markdown before publishing. Existing file SHAs are checked before updates. Successful publishes show a link to the commit or pull request.
- **X.** Stealth Check is on by default and highlights configurable phrases such as `this book`, `chapter`, and `manuscript`. **Copy Rich Text for X Articles** places HTML, RTF, and Markdown on the pasteboard, and **Open X Articles Composer** opens `https://x.com/compose/articles`, because X does not offer a public API for long-form Articles. A companion post or thread can be published with the X API after confirmation, using OAuth 1.0a or an OAuth 2.0 user token. Each post shows a 280-character count.

The app remains offline-first. Users who never open Connections & Backup keep a local writing tool with no required network access.

Automated tests cover archive folders, renaming and moves, imports, duplicate protection, article parsing, Unicode, path validation, local export, replacement, concurrent changes, symbolic links, frontmatter generation, GitHub SHA backup planning, stealth-check detection, Markdown-to-X-Article HTML conversion, 280-character thread validation, OAuth 1.0a signatures, mocked Keychain/HTTP flows, book manifest persistence, chapter book versions, reordering, word and page counts, compiled Markdown assembly, and standalone HTML book generation. Test exports use temporary folders with no website structure.

## Build on it

Fork it, make it your own, or send a pull request. Bug reports and focused improvements are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the development workflow.

[Watch the 19-second demo](https://www.jonasasihlen.com/demos/zen-writer-19s.mp4) or [download a release](https://github.com/nimblegeek/zen-writer/releases).

## License

Zen Writer's original source code is available under the [MIT License](LICENSE). You can use, modify, and redistribute it, including commercially, while keeping the copyright and license notice.

Bundled Work Sans and Noto Serif fonts remain under their own SIL Open Font License 1.1; the license files and upstream revisions are in [Resources/Fonts](Resources/Fonts). Menlo comes from macOS; Circular is not bundled.

## Design references

- Native document lifecycle: [Apple DocumentGroup](https://developer.apple.com/documentation/swiftui/documentgroup)
- Bundled fonts: [Work Sans](https://github.com/weiweihuanghuang/Work-Sans), [Noto Serif](https://github.com/notofonts/latin-greek-cyrillic). Source details and licenses are in `Resources/Fonts`.
- Palette values: [Gruvbox](https://github.com/morhetz/gruvbox/blob/master/colors/gruvbox.vim), [Tokyo Night](https://github.com/folke/tokyonight.nvim/tree/main/lua/tokyonight/colors)
