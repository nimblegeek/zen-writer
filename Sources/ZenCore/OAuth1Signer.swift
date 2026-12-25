import Foundation
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif

public struct OAuth1Credentials: Equatable, Sendable {
    public var consumerKey: String
    public var consumerSecret: String
    public var token: String
    public var tokenSecret: String

    public init(consumerKey: String, consumerSecret: String, token: String, tokenSecret: String) {
        self.consumerKey = consumerKey
        self.consumerSecret = consumerSecret
        self.token = token
        self.tokenSecret = tokenSecret
    }

    public var isComplete: Bool {
        [consumerKey, consumerSecret, token, tokenSecret].allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

public enum OAuth1Signer {
    public static func percentEncode(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    public static func signingKey(consumerSecret: String, tokenSecret: String) -> String {
        percentEncode(consumerSecret) + "&" + percentEncode(tokenSecret)
    }

    public static func parameterString(_ parameters: [String: String]) -> String {
        parameters.keys.sorted().map { key in
            percentEncode(key) + "=" + percentEncode(parameters[key] ?? "")
        }.joined(separator: "&")
    }

    public static func signatureBaseString(method: String, url: URL, parameters: [String: String]) -> String {
        let normalized = normalizedURL(url)
        return [method.uppercased(), percentEncode(normalized), percentEncode(parameterString(parameters))].joined(separator: "&")
    }

    public static func signature(method: String, url: URL, parameters: [String: String], credentials: OAuth1Credentials) -> String {
        let base = signatureBaseString(method: method, url: url, parameters: parameters)
        let key = signingKey(consumerSecret: credentials.consumerSecret, tokenSecret: credentials.tokenSecret)
        return hmacSHA1Base64(message: base, key: key)
    }

    public static func authorizationHeader(
        method: String,
        url: URL,
        credentials: OAuth1Credentials,
        extraParameters: [String: String] = [:],
        nonce: String = UUID().uuidString.replacingOccurrences(of: "-", with: ""),
        timestamp: String = String(Int(Date().timeIntervalSince1970))
    ) -> String {
        var parameters = extraParameters
        parameters["oauth_consumer_key"] = credentials.consumerKey
        parameters["oauth_nonce"] = nonce
        parameters["oauth_signature_method"] = "HMAC-SHA1"
        parameters["oauth_timestamp"] = timestamp
        parameters["oauth_token"] = credentials.token
        parameters["oauth_version"] = "1.0"
        if let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            for item in query { parameters[item.name] = item.value ?? "" }
        }
        let signature = signature(method: method, url: url, parameters: parameters, credentials: credentials)
        parameters["oauth_signature"] = signature
        let header = parameters.keys.filter { $0.hasPrefix("oauth_") }.sorted().map { key in
            percentEncode(key) + "=\"" + percentEncode(parameters[key] ?? "") + "\""
        }.joined(separator: ", ")
        return "OAuth " + header
    }

    public static func hmacSHA1Base64(message: String, key: String) -> String {
        let keyData = Data(key.utf8)
        let messageData = Data(message.utf8)
        #if canImport(CryptoKit) || canImport(Crypto)
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: messageData, using: SymmetricKey(data: keyData))
        return Data(mac).base64EncodedString()
        #else
        return Data(HMACSHA1.authenticationCode(message: [UInt8](messageData), key: [UInt8](keyData))).base64EncodedString()
        #endif
    }

    static func normalizedURL(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        components.query = nil
        components.fragment = nil
        let scheme = (components.scheme ?? "https").lowercased()
        let host = (components.host ?? "").lowercased()
        var path = components.path
        if path.isEmpty { path = "/" }
        let port = components.port
        let defaultPort = (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
        if let port, !defaultPort { return "\(scheme)://\(host):\(port)\(path)" }
        return "\(scheme)://\(host)\(path)"
    }
}

#if !canImport(CryptoKit) && !canImport(Crypto)
private enum HMACSHA1 {
    static func authenticationCode(message: [UInt8], key: [UInt8]) -> [UInt8] {
        var key = key
        if key.count > 64 { key = [UInt8](GitBlob.sha1(Data(key))) }
        if key.count < 64 { key += Array(repeating: 0, count: 64 - key.count) }
        let outer = key.map { $0 ^ 0x5c }
        let inner = key.map { $0 ^ 0x36 }
        let innerHash = GitBlob.sha1(Data(inner + message))
        return [UInt8](GitBlob.sha1(Data(outer) + innerHash))
    }
}
#endif
