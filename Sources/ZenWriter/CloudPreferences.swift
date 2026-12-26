import Foundation
import ZenCore

enum CloudPreferences {
    static let backupOwnerRepo = "githubBackupOwnerRepo"
    static let backupBranch = "githubBackupBranch"
    static let backupBasePath = "githubBackupBasePath"
    static let autoBackup = "githubAutoBackupOnSave"
    static let lastBackupAt = "githubLastBackupAt"
    static let lastBackupCount = "githubLastBackupCount"
    static let lastBackupUploaded = "githubLastBackupUploaded"

    static let websiteOwnerRepo = "websiteOwnerRepo"
    static let websiteBranch = "websiteBranch"
    static let websiteDirectory = "websiteDirectory"
    static let websiteFormat = "websiteFrontmatterFormat"
    static let websiteMode = "websitePublishMode"

    static let stealthEnabled = "xStealthCheckEnabled"
    static let stealthPhrases = "xStealthCheckPhrases"
    static let xAuthMethod = "xAuthMethod"
    static let xUsername = "xUsername"

    static var credentials: CredentialStoring { KeychainStore() }

    static func backupRepository() throws -> GitHubRepository {
        let ownerRepo = UserDefaults.standard.string(forKey: backupOwnerRepo) ?? ""
        let branch = UserDefaults.standard.string(forKey: backupBranch) ?? "main"
        let basePath = UserDefaults.standard.string(forKey: backupBasePath) ?? ""
        return try GitHubRepository(ownerRepo: ownerRepo, branch: branch, basePath: basePath)
    }

    static func websiteTarget() throws -> WebsitePublishTarget {
        let ownerRepo = UserDefaults.standard.string(forKey: websiteOwnerRepo) ?? ""
        let branch = UserDefaults.standard.string(forKey: websiteBranch) ?? "main"
        let directory = UserDefaults.standard.string(forKey: websiteDirectory) ?? ""
        let format = FrontmatterFormat(rawValue: UserDefaults.standard.string(forKey: websiteFormat) ?? "") ?? .yaml
        let mode = WebsitePublishMode(rawValue: UserDefaults.standard.string(forKey: websiteMode) ?? "") ?? .commit
        let repository = try GitHubRepository(ownerRepo: ownerRepo, branch: branch)
        return WebsitePublishTarget(repository: repository, directory: directory, format: format, mode: mode)
    }

    static func githubClient() throws -> GitHubClient {
        guard let token = try CredentialVault.load(.githubToken, store: credentials), !token.isEmpty else {
            throw CloudError.unauthenticated
        }
        return GitHubClient(token: token)
    }

    static func xClient() throws -> XClient {
        let method = XAuthMethod(rawValue: UserDefaults.standard.string(forKey: xAuthMethod) ?? "") ?? .oauth1
        switch method {
        case .oauth2:
            guard let token = try CredentialVault.load(.xOAuth2AccessToken, store: credentials), !token.isEmpty else {
                throw CloudError.unauthenticated
            }
            return XClient(oauth2AccessToken: token)
        case .oauth1:
            let credentials = OAuth1Credentials(
                consumerKey: (try? CredentialVault.load(.xAPIKey, store: credentials)) ?? "",
                consumerSecret: (try? CredentialVault.load(.xAPISecret, store: credentials)) ?? "",
                token: (try? CredentialVault.load(.xAccessToken, store: credentials)) ?? "",
                tokenSecret: (try? CredentialVault.load(.xAccessTokenSecret, store: credentials)) ?? ""
            )
            guard credentials.isComplete else { throw CloudError.unauthenticated }
            return XClient(oauth1: credentials)
        }
    }

    static var backupIndexURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zen Writer/backup-index.json")
    }

    static func loadBackupIndex() -> [String: String] {
        guard let data = try? Data(contentsOf: backupIndexURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return object
    }

    static func saveBackupIndex(_ snapshot: [String: String]) {
        try? FileManager.default.createDirectory(at: backupIndexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: backupIndexURL, options: .atomic)
        }
    }

    static func recordBackup(_ result: BackupResult) {
        UserDefaults.standard.set(result.finishedAt.timeIntervalSince1970, forKey: lastBackupAt)
        UserDefaults.standard.set(result.fileCount, forKey: lastBackupCount)
        UserDefaults.standard.set(result.uploaded, forKey: lastBackupUploaded)
        saveBackupIndex(result.snapshot)
    }
}

extension Notification.Name {
    static let zenWriterDocumentSaved = Notification.Name("zenWriterDocumentSaved")
    static let zenWriterOpenConnections = Notification.Name("zenWriterOpenConnections")
    static let zenWriterOpenBook = Notification.Name("zenWriterOpenBook")
}
