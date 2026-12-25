import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct GitHubRepository: Equatable, Sendable {
    public var owner: String
    public var name: String
    public var branch: String
    public var basePath: String

    public init(owner: String, name: String, branch: String = "main", basePath: String = "") {
        self.owner = owner.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.branch = branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "main" : branch.trimmingCharacters(in: .whitespacesAndNewlines)
        self.basePath = GitHubRepository.normalizedPath(basePath)
    }

    public init(ownerRepo: String, branch: String = "main", basePath: String = "") throws {
        let parts = ownerRepo.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 2 else { throw CloudError.invalid("Use owner/repo for the GitHub repository.") }
        self.init(owner: parts[0], name: parts[1], branch: branch, basePath: basePath)
        try validate()
    }

    public var ownerRepo: String { "\(owner)/\(name)" }

    public func validate() throws {
        guard owner.range(of: "^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$", options: .regularExpression) != nil else {
            throw CloudError.invalid("Enter a valid GitHub owner name.")
        }
        guard name.range(of: "^[A-Za-z0-9._-]{1,100}$", options: .regularExpression) != nil else {
            throw CloudError.invalid("Enter a valid GitHub repository name.")
        }
        guard branch.range(of: "^[A-Za-z0-9._/-]{1,200}$", options: .regularExpression) != nil, !branch.contains("..") else {
            throw CloudError.invalid("Enter a valid Git branch name.")
        }
        if !basePath.isEmpty {
            guard !basePath.contains(".."), !basePath.hasPrefix("/"), basePath.rangeOfCharacter(from: CharacterSet(charactersIn: ":\0\n\r")) == nil else {
                throw CloudError.invalid("Use a relative folder path without parent directory segments.")
            }
        }
    }

    public func remotePath(for relativePath: String) -> String {
        let clean = GitHubRepository.normalizedPath(relativePath)
        if basePath.isEmpty { return clean }
        if clean.isEmpty { return basePath }
        return basePath + "/" + clean
    }

    public static func normalizedPath(_ path: String) -> String {
        path.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .replacingOccurrences(of: "//", with: "/")
    }
}

public struct GitHubRemoteFile: Equatable, Sendable {
    public var path: String
    public var sha: String
    public var size: Int?

    public init(path: String, sha: String, size: Int? = nil) {
        self.path = path
        self.sha = sha
        self.size = size
    }
}

public struct GitHubContentFile: Equatable, Sendable {
    public var path: String
    public var sha: String
    public var content: String
    public var htmlURL: URL?

    public init(path: String, sha: String, content: String, htmlURL: URL? = nil) {
        self.path = path
        self.sha = sha
        self.content = content
        self.htmlURL = htmlURL
    }
}

public struct GitHubCommitResult: Equatable, Sendable {
    public var path: String
    public var sha: String
    public var commitSHA: String
    public var commitURL: URL?
    public var contentURL: URL?

    public init(path: String, sha: String, commitSHA: String, commitURL: URL?, contentURL: URL?) {
        self.path = path
        self.sha = sha
        self.commitSHA = commitSHA
        self.commitURL = commitURL
        self.contentURL = contentURL
    }
}

public struct GitHubPullRequestResult: Equatable, Sendable {
    public var number: Int
    public var url: URL
    public var branch: String

    public init(number: Int, url: URL, branch: String) {
        self.number = number
        self.url = url
        self.branch = branch
    }
}

public struct GitHubRepoInfo: Equatable, Sendable {
    public var fullName: String
    public var isPrivate: Bool
    public var defaultBranch: String
    public var htmlURL: URL?

    public init(fullName: String, isPrivate: Bool, defaultBranch: String, htmlURL: URL?) {
        self.fullName = fullName
        self.isPrivate = isPrivate
        self.defaultBranch = defaultBranch
        self.htmlURL = htmlURL
    }
}

public struct GitHubClient: Sendable {
    public var http: any HTTPPerforming
    public var token: String
    public var apiBase: URL

    public init(http: any HTTPPerforming = URLSessionHTTPClient(), token: String, apiBase: URL = URL(string: "https://api.github.com")!) {
        self.http = http
        self.token = token
        self.apiBase = apiBase
    }

    public func testConnection(repository: GitHubRepository) async throws -> GitHubRepoInfo {
        try repository.validate()
        try requireToken()
        let (data, response) = try await send(method: "GET", path: "/repos/\(repository.owner)/\(repository.name)")
        if response.statusCode == 404 { throw CloudError.notFound("That repository was not found, or the token cannot access it.") }
        try HTTPStatus.throwIfNeeded(response, data: data)
        let object = HTTPJSON.object(from: data)
        return GitHubRepoInfo(
            fullName: object["full_name"] as? String ?? repository.ownerRepo,
            isPrivate: object["private"] as? Bool ?? false,
            defaultBranch: object["default_branch"] as? String ?? repository.branch,
            htmlURL: (object["html_url"] as? String).flatMap(URL.init(string:))
        )
    }

    public func listTree(repository: GitHubRepository) async throws -> [GitHubRemoteFile] {
        try repository.validate()
        try requireToken()
        let encodedBranch = encode(repository.branch)
        let (refData, refResponse) = try await send(method: "GET", path: "/repos/\(repository.owner)/\(repository.name)/git/ref/heads/\(encodedBranch)")
        if refResponse.statusCode == 404 || refResponse.statusCode == 409 { return [] }
        try HTTPStatus.throwIfNeeded(refResponse, data: refData)
        let ref = HTTPJSON.object(from: refData)
        guard let object = ref["object"] as? [String: Any], let commitSHA = object["sha"] as? String else {
            throw CloudError.invalid("GitHub did not return a branch commit.")
        }
        let (commitData, commitResponse) = try await send(method: "GET", path: "/repos/\(repository.owner)/\(repository.name)/git/commits/\(commitSHA)")
        try HTTPStatus.throwIfNeeded(commitResponse, data: commitData)
        let commit = HTTPJSON.object(from: commitData)
        guard let tree = commit["tree"] as? [String: Any], let treeSHA = tree["sha"] as? String else {
            throw CloudError.invalid("GitHub did not return a commit tree.")
        }
        let (treeData, treeResponse) = try await send(method: "GET", path: "/repos/\(repository.owner)/\(repository.name)/git/trees/\(treeSHA)?recursive=1")
        try HTTPStatus.throwIfNeeded(treeResponse, data: treeData)
        let treeObject = HTTPJSON.object(from: treeData)
        let entries = treeObject["tree"] as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard (entry["type"] as? String) == "blob", let path = entry["path"] as? String, let sha = entry["sha"] as? String else { return nil }
            return GitHubRemoteFile(path: path, sha: sha, size: entry["size"] as? Int)
        }
    }

    public func getFile(repository: GitHubRepository, path: String) async throws -> GitHubContentFile? {
        try repository.validate()
        try requireToken()
        let encoded = encodePath(path)
        let (data, response) = try await send(method: "GET", path: "/repos/\(repository.owner)/\(repository.name)/contents/\(encoded)?ref=\(encode(repository.branch))")
        if response.statusCode == 404 { return nil }
        try HTTPStatus.throwIfNeeded(response, data: data)
        let object = HTTPJSON.object(from: data)
        guard let sha = object["sha"] as? String else { throw CloudError.invalid("GitHub did not return a file SHA.") }
        let encodedContent = (object["content"] as? String ?? "").replacingOccurrences(of: "\n", with: "")
        let decoded = Data(base64Encoded: encodedContent).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return GitHubContentFile(
            path: object["path"] as? String ?? path,
            sha: sha,
            content: decoded,
            htmlURL: (object["html_url"] as? String).flatMap(URL.init(string:))
        )
    }

    public func putFile(repository: GitHubRepository, path: String, content: String, message: String, sha: String?, branch: String? = nil) async throws -> GitHubCommitResult {
        try repository.validate()
        try requireToken()
        var body: [String: Any] = [
            "message": message,
            "content": Data(content.utf8).base64EncodedString(),
            "branch": branch ?? repository.branch
        ]
        if let sha { body["sha"] = sha }
        let encoded = encodePath(path)
        let (data, response) = try await send(method: "PUT", path: "/repos/\(repository.owner)/\(repository.name)/contents/\(encoded)", body: body)
        if response.statusCode == 409 || response.statusCode == 422 {
            throw CloudError.conflict(HTTPJSON.message(from: data, fallback: "The remote file changed. Review it before publishing again."))
        }
        try HTTPStatus.throwIfNeeded(response, data: data)
        let object = HTTPJSON.object(from: data)
        let contentObject = object["content"] as? [String: Any] ?? [:]
        let commitObject = object["commit"] as? [String: Any] ?? [:]
        return GitHubCommitResult(
            path: contentObject["path"] as? String ?? path,
            sha: contentObject["sha"] as? String ?? "",
            commitSHA: commitObject["sha"] as? String ?? "",
            commitURL: (commitObject["html_url"] as? String).flatMap(URL.init(string:)),
            contentURL: (contentObject["html_url"] as? String).flatMap(URL.init(string:))
        )
    }

    public func createBranch(repository: GitHubRepository, name: String, from branch: String) async throws {
        try repository.validate()
        let sha = try await branchSHA(repository: repository, branch: branch)
        let body: [String: Any] = ["ref": "refs/heads/\(name)", "sha": sha]
        let (data, response) = try await send(method: "POST", path: "/repos/\(repository.owner)/\(repository.name)/git/refs", body: body)
        try HTTPStatus.throwIfNeeded(response, data: data)
    }

    public func createPullRequest(repository: GitHubRepository, title: String, head: String, base: String, body: String) async throws -> GitHubPullRequestResult {
        try repository.validate()
        let payload: [String: Any] = ["title": title, "head": head, "base": base, "body": body]
        let (data, response) = try await send(method: "POST", path: "/repos/\(repository.owner)/\(repository.name)/pulls", body: payload)
        try HTTPStatus.throwIfNeeded(response, data: data)
        let object = HTTPJSON.object(from: data)
        guard let number = object["number"] as? Int, let urlString = object["html_url"] as? String, let url = URL(string: urlString) else {
            throw CloudError.invalid("GitHub did not return a pull request URL.")
        }
        return GitHubPullRequestResult(number: number, url: url, branch: head)
    }

    public func branchSHA(repository: GitHubRepository, branch: String) async throws -> String {
        let (data, response) = try await send(method: "GET", path: "/repos/\(repository.owner)/\(repository.name)/git/ref/heads/\(encode(branch))")
        if response.statusCode == 404 || response.statusCode == 409 {
            throw CloudError.notFound("The branch \(branch) was not found. Create it on GitHub first, or publish the first file with a direct commit.")
        }
        try HTTPStatus.throwIfNeeded(response, data: data)
        let object = HTTPJSON.object(from: data)
        guard let ref = object["object"] as? [String: Any], let sha = ref["sha"] as? String else {
            throw CloudError.invalid("GitHub did not return a branch SHA.")
        }
        return sha
    }

    private func requireToken() throws {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CloudError.unauthenticated
        }
    }

    private func send(method: String, path: String, body: [String: Any]? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: path, relativeTo: apiBase)?.absoluteURL else {
            throw CloudError.invalid("Could not build the GitHub request URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ZenWriter", forHTTPHeaderField: "User-Agent")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let body {
            request.httpBody = try HTTPJSON.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await http.perform(request)
    }

    private func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private func encodePath(_ path: String) -> String {
        path.split(separator: "/").map { encode(String($0)) }.joined(separator: "/")
    }
}
