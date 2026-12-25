import Foundation

public enum CloudError: LocalizedError, Equatable, Sendable {
    case invalid(String)
    case offline
    case unauthenticated
    case forbidden(String)
    case notFound(String)
    case conflict(String)
    case http(Int, String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message), .forbidden(let message), .notFound(let message), .conflict(let message):
            return message
        case .offline:
            return "You appear to be offline. Connect to the internet and try again."
        case .unauthenticated:
            return "Authentication failed. Check the saved credentials and try again."
        case .http(let status, let message):
            return message.isEmpty ? "The server returned HTTP \(status)." : message
        }
    }
}
