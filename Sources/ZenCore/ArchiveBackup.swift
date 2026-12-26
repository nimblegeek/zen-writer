import Foundation

public struct LocalArchiveFile: Equatable, Sendable {
    public var relativePath: String
    public var data: Data
    public var blobSHA: String { GitBlob.sha(for: data) }

    public init(relativePath: String, data: Data) {
        self.relativePath = relativePath
        self.data = data
    }
}

public enum BackupAction: Equatable, Sendable {
    case skip(path: String, sha: String)
    case create(path: String, data: Data, sha: String)
    case update(path: String, data: Data, sha: String, remoteSHA: String)
    case conflict(path: String, localSHA: String, remoteSHA: String, lastKnownSHA: String?)
}

public struct BackupPlan: Equatable, Sendable {
    public var actions: [BackupAction]
    public var skipped: Int { actions.filter { if case .skip = $0 { return true }; return false }.count }
    public var uploads: [BackupAction] { actions.filter { if case .create = $0 { return true }; if case .update = $0 { return true }; return false } }
    public var conflicts: [BackupAction] { actions.filter { if case .conflict = $0 { return true }; return false } }
    public var hasConflicts: Bool { !conflicts.isEmpty }

    public init(actions: [BackupAction]) { self.actions = actions }
}

public enum BackupPlanner {
    public static func plan(localFiles: [LocalArchiveFile], remoteFiles: [GitHubRemoteFile], lastKnown: [String: String], basePath: String = "") -> BackupPlan {
        let remoteByPath = Dictionary(uniqueKeysWithValues: remoteFiles.map { ($0.path, $0) })
        let prefix = GitHubRepository.normalizedPath(basePath)
        var actions: [BackupAction] = []
        for file in localFiles.sorted(by: { $0.relativePath < $1.relativePath }) {
            let remotePath = prefix.isEmpty ? file.relativePath : prefix + "/" + file.relativePath
            let localSHA = file.blobSHA
            guard let remote = remoteByPath[remotePath] else {
                actions.append(.create(path: remotePath, data: file.data, sha: localSHA))
                continue
            }
            if remote.sha == localSHA {
                actions.append(.skip(path: remotePath, sha: localSHA))
                continue
            }
            let known = lastKnown[remotePath]
            if known == remote.sha {
                actions.append(.update(path: remotePath, data: file.data, sha: localSHA, remoteSHA: remote.sha))
            } else {
                actions.append(.conflict(path: remotePath, localSHA: localSHA, remoteSHA: remote.sha, lastKnownSHA: known))
            }
        }
        return BackupPlan(actions: actions)
    }
}

public struct BackupResult: Equatable, Sendable {
    public var uploaded: Int
    public var skipped: Int
    public var fileCount: Int
    public var snapshot: [String: String]
    public var finishedAt: Date

    public init(uploaded: Int, skipped: Int, fileCount: Int, snapshot: [String: String], finishedAt: Date = Date()) {
        self.uploaded = uploaded
        self.skipped = skipped
        self.fileCount = fileCount
        self.snapshot = snapshot
        self.finishedAt = finishedAt
    }
}

public struct ArchiveBackupService: Sendable {
    public var github: GitHubClient

    public init(github: GitHubClient) { self.github = github }

    public static func collectFiles(from store: ArchiveStore) throws -> [LocalArchiveFile] {
        var files: [LocalArchiveFile] = []
        func walk(_ items: [ArchiveItem], folderHasMarkdown: inout Bool) throws {
            var markdownHere = false
            for item in items {
                if let children = item.children {
                    var nested = false
                    try walk(children, folderHasMarkdown: &nested)
                    if !nested {
                        let relative = relativePath(item.url, root: store.root) + "/.gitkeep"
                        files.append(LocalArchiveFile(relativePath: relative, data: Data()))
                    }
                } else {
                    markdownHere = true
                    let data = try Data(contentsOf: item.url)
                    files.append(LocalArchiveFile(relativePath: relativePath(item.url, root: store.root), data: data))
                }
            }
            folderHasMarkdown = markdownHere || items.contains(where: { $0.isFolder })
        }
        var rootHasContent = false
        try walk(try store.contents(), folderHasMarkdown: &rootHasContent)
        files.append(contentsOf: try BookStore.collectBackupFiles(from: store))
        return files.sorted { $0.relativePath < $1.relativePath }
    }

    public func backup(store: ArchiveStore, repository: GitHubRepository, lastKnown: [String: String]) async throws -> BackupResult {
        try repository.validate()
        let local = try Self.collectFiles(from: store)
        let remote = try await github.listTree(repository: repository)
        let plan = BackupPlanner.plan(localFiles: local, remoteFiles: remote, lastKnown: lastKnown, basePath: repository.basePath)
        if plan.hasConflicts {
            let paths = plan.conflicts.compactMap { action -> String? in
                if case let .conflict(path, _, _, _) = action { return path }
                return nil
            }
            throw CloudError.conflict("Remote backup files changed independently: \(paths.joined(separator: ", ")). Nothing was overwritten.")
        }
        var snapshot = lastKnown
        var uploaded = 0
        for action in plan.actions {
            switch action {
            case .skip(let path, let sha):
                snapshot[path] = sha
            case .create(let path, let data, let sha):
                let content = String(data: data, encoding: .utf8) ?? ""
                _ = try await github.putFile(repository: repository, path: path, content: content, message: "Back up \(path)", sha: nil)
                snapshot[path] = sha
                uploaded += 1
            case .update(let path, let data, let sha, let remoteSHA):
                let content = String(data: data, encoding: .utf8) ?? ""
                _ = try await github.putFile(repository: repository, path: path, content: content, message: "Back up \(path)", sha: remoteSHA)
                snapshot[path] = sha
                uploaded += 1
            case .conflict:
                break
            }
        }
        return BackupResult(uploaded: uploaded, skipped: plan.skipped, fileCount: local.count, snapshot: snapshot)
    }

    private static func relativePath(_ url: URL, root: URL) -> String {
        String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
    }
}
