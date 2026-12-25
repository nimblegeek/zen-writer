import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol HTTPPerforming: Sendable {
    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPClient: HTTPPerforming, Sendable {
    public let session: URLSession

    public init(session: URLSession = .shared) { self.session = session }

    public func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CloudError.invalid("The server returned an unexpected response.")
            }
            return (data, http)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed:
                throw CloudError.offline
            default:
                throw error
            }
        }
    }
}

public enum HTTPJSON {
    public static func object(from data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    public static func array(from data: Data) -> [[String: Any]] {
        (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
    }

    public static func message(from data: Data, fallback: String) -> String {
        let object = object(from: data)
        if let message = object["message"] as? String, !message.isEmpty { return message }
        if let detail = object["detail"] as? String, !detail.isEmpty { return detail }
        if let title = object["title"] as? String, !title.isEmpty { return title }
        if let errors = object["errors"] as? [[String: Any]], let first = errors.first {
            if let message = first["message"] as? String, !message.isEmpty { return message }
        }
        if let text = String(data: data, encoding: .utf8), !text.isEmpty, text.count < 400 { return text }
        return fallback
    }

    public static func encode(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}

public enum HTTPStatus {
    public static func throwIfNeeded(_ response: HTTPURLResponse, data: Data, authenticatedMessage: String = "Authentication failed. Check the saved credentials and try again.") throws {
        switch response.statusCode {
        case 200..<300:
            return
        case 401:
            throw CloudError.unauthenticated
        case 403:
            throw CloudError.forbidden(HTTPJSON.message(from: data, fallback: authenticatedMessage))
        case 404:
            throw CloudError.notFound(HTTPJSON.message(from: data, fallback: "The requested resource was not found."))
        case 409, 422:
            throw CloudError.conflict(HTTPJSON.message(from: data, fallback: "The remote copy changed. Review it before trying again."))
        default:
            throw CloudError.http(response.statusCode, HTTPJSON.message(from: data, fallback: "The server returned HTTP \(response.statusCode)."))
        }
    }
}
