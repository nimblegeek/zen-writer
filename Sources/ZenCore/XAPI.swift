import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum XAuthMethod: String, CaseIterable, Sendable, Identifiable {
    case oauth1
    case oauth2

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .oauth1: "OAuth 1.0a"
        case .oauth2: "OAuth 2.0 token"
        }
    }
}

public struct XPublishedPost: Equatable, Sendable {
    public var id: String
    public var text: String
    public var url: URL

    public init(id: String, text: String, url: URL) {
        self.id = id
        self.text = text
        self.url = url
    }
}

public struct XClient: Sendable {
    public var http: any HTTPPerforming
    public var apiBase: URL
    public var oauth1: OAuth1Credentials?
    public var oauth2AccessToken: String?

    public init(
        http: any HTTPPerforming = URLSessionHTTPClient(),
        apiBase: URL = URL(string: "https://api.x.com")!,
        oauth1: OAuth1Credentials? = nil,
        oauth2AccessToken: String? = nil
    ) {
        self.http = http
        self.apiBase = apiBase
        self.oauth1 = oauth1
        self.oauth2AccessToken = oauth2AccessToken
    }

    public func publish(posts: [String], username: String? = nil) async throws -> [XPublishedPost] {
        try XText.validate(posts)
        var published: [XPublishedPost] = []
        var replyTo: String?
        for post in posts {
            let created = try await createTweet(text: post.trimmingCharacters(in: .whitespacesAndNewlines), replyTo: replyTo)
            published.append(created)
            replyTo = created.id
        }
        if let username, !username.isEmpty {
            return published.map { post in
                var copy = post
                copy.url = URL(string: "https://x.com/\(username)/status/\(post.id)") ?? post.url
                return copy
            }
        }
        return published
    }

    public func createTweet(text: String, replyTo: String?) async throws -> XPublishedPost {
        guard let url = URL(string: "/2/tweets", relativeTo: apiBase)?.absoluteURL else {
            throw CloudError.invalid("Could not build the X request URL.")
        }
        var payload: [String: Any] = ["text": text]
        if let replyTo { payload["reply"] = ["in_reply_to_tweet_id": replyTo] }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try HTTPJSON.encode(payload)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ZenWriter", forHTTPHeaderField: "User-Agent")
        try authorize(&request)
        let (data, response) = try await http.perform(request)
        try HTTPStatus.throwIfNeeded(response, data: data, authenticatedMessage: "X rejected the request. Check the saved credentials and app permissions.")
        let object = HTTPJSON.object(from: data)
        let tweet = object["data"] as? [String: Any] ?? object
        guard let id = tweet["id"] as? String else {
            throw CloudError.invalid("X did not return a post ID.")
        }
        let posted = tweet["text"] as? String ?? text
        let link = URL(string: "https://x.com/i/web/status/\(id)")!
        return XPublishedPost(id: id, text: posted, url: link)
    }

    private func authorize(_ request: inout URLRequest) throws {
        if let token = oauth2AccessToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            return
        }
        guard let oauth1, oauth1.isComplete, let url = request.url, let method = request.httpMethod else {
            throw CloudError.unauthenticated
        }
        request.setValue(OAuth1Signer.authorizationHeader(method: method, url: url, credentials: oauth1), forHTTPHeaderField: "Authorization")
    }
}
