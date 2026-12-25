import Foundation

public enum WebsitePublishMode: String, CaseIterable, Sendable, Identifiable {
    case commit
    case pullRequest

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .commit: "Commit directly"
        case .pullRequest: "Open Pull Request"
        }
    }
}

public struct WebsitePublishTarget: Equatable, Sendable {
    public var repository: GitHubRepository
    public var directory: String
    public var format: FrontmatterFormat
    public var mode: WebsitePublishMode

    public init(repository: GitHubRepository, directory: String, format: FrontmatterFormat = .yaml, mode: WebsitePublishMode = .commit) {
        self.repository = repository
        self.directory = GitHubRepository.normalizedPath(directory)
        self.format = format
        self.mode = mode
    }

    public func filePath(slug: String) -> String {
        let filename = slug + ".md"
        let nested = directory.isEmpty ? filename : directory + "/" + filename
        return repository.remotePath(for: nested)
    }
}

public struct WebsitePublishPreview: Equatable, Sendable {
    public var path: String
    public var markdown: String
    public var existingSHA: String?
    public var existingMarkdown: String?
    public var isUpdate: Bool { existingSHA != nil }
    public var isUnchanged: Bool { existingMarkdown == markdown }

    public init(path: String, markdown: String, existingSHA: String?, existingMarkdown: String?) {
        self.path = path
        self.markdown = markdown
        self.existingSHA = existingSHA
        self.existingMarkdown = existingMarkdown
    }
}

public struct WebsitePublishResult: Equatable, Sendable {
    public var path: String
    public var commitURL: URL?
    public var pullRequestURL: URL?
    public var unchanged: Bool

    public init(path: String, commitURL: URL?, pullRequestURL: URL?, unchanged: Bool) {
        self.path = path
        self.commitURL = commitURL
        self.pullRequestURL = pullRequestURL
        self.unchanged = unchanged
    }

    public var primaryURL: URL? { pullRequestURL ?? commitURL }
}

public struct WebsitePublisher: Sendable {
    public var github: GitHubClient

    public init(github: GitHubClient) { self.github = github }

    public static func markdown(article: Article, slug: String, format: FrontmatterFormat) throws -> String {
        try article.validate(slug: slug)
        return article.preparedForExport.markdown(format: format)
    }

    public func preview(article: Article, slug: String, target: WebsitePublishTarget) async throws -> WebsitePublishPreview {
        try target.repository.validate()
        let markdown = try Self.markdown(article: article, slug: slug, format: target.format)
        let path = target.filePath(slug: slug)
        let existing = try await github.getFile(repository: target.repository, path: path)
        return WebsitePublishPreview(path: path, markdown: markdown, existingSHA: existing?.sha, existingMarkdown: existing?.content)
    }

    public func publish(article: Article, slug: String, target: WebsitePublishTarget, expectedSHA: String?) async throws -> WebsitePublishResult {
        try target.repository.validate()
        let markdown = try Self.markdown(article: article, slug: slug, format: target.format)
        let path = target.filePath(slug: slug)
        let existing = try await github.getFile(repository: target.repository, path: path)
        if existing?.sha != expectedSHA {
            throw CloudError.conflict("The website file changed since you reviewed it. Check the current version before publishing again.")
        }
        if existing?.content == markdown {
            return WebsitePublishResult(path: path, commitURL: existing?.htmlURL, pullRequestURL: nil, unchanged: true)
        }
        let message = existing == nil ? "Publish \(path)" : "Update \(path)"
        switch target.mode {
        case .commit:
            let commit = try await github.putFile(repository: target.repository, path: path, content: markdown, message: message, sha: existing?.sha)
            return WebsitePublishResult(path: path, commitURL: commit.commitURL ?? commit.contentURL, pullRequestURL: nil, unchanged: false)
        case .pullRequest:
            let branch = "zen-writer/\(slug)-\(Int(Date().timeIntervalSince1970))"
            try await github.createBranch(repository: target.repository, name: branch, from: target.repository.branch)
            var branchRepo = target.repository
            branchRepo.branch = branch
            let commit = try await github.putFile(repository: branchRepo, path: path, content: markdown, message: message, sha: existing?.sha, branch: branch)
            let pr = try await github.createPullRequest(
                repository: target.repository,
                title: article.title,
                head: branch,
                base: target.repository.branch,
                body: "Publish `\(path)` from Zen Writer.\n\nCommit: \(commit.commitSHA)"
            )
            return WebsitePublishResult(path: path, commitURL: commit.commitURL, pullRequestURL: pr.url, unchanged: false)
        }
    }
}
