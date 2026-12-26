import SwiftUI
import ZenCore

struct ConnectionsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var backup: BackupCoordinator
    @EnvironmentObject private var archive: ArchiveModel
    let theme: WriterTheme

    @AppStorage(CloudPreferences.backupOwnerRepo) private var backupOwnerRepo = ""
    @AppStorage(CloudPreferences.backupBranch) private var backupBranch = "main"
    @AppStorage(CloudPreferences.backupBasePath) private var backupBasePath = ""
    @AppStorage(CloudPreferences.autoBackup) private var autoBackup = false
    @AppStorage(CloudPreferences.websiteOwnerRepo) private var websiteOwnerRepo = ""
    @AppStorage(CloudPreferences.websiteBranch) private var websiteBranch = "main"
    @AppStorage(CloudPreferences.websiteDirectory) private var websiteDirectory = ""
    @AppStorage(CloudPreferences.websiteFormat) private var websiteFormat = FrontmatterFormat.yaml.rawValue
    @AppStorage(CloudPreferences.websiteMode) private var websiteMode = WebsitePublishMode.commit.rawValue
    @AppStorage(CloudPreferences.xAuthMethod) private var xAuthMethod = XAuthMethod.oauth1.rawValue
    @AppStorage(CloudPreferences.xUsername) private var xUsername = ""
    @AppStorage(CloudPreferences.stealthEnabled) private var stealthEnabled = true
    @AppStorage(CloudPreferences.stealthPhrases) private var stealthPhrases = StealthCheck.defaultPhrases.joined(separator: ", ")

    @State private var githubToken = ""
    @State private var xAPIKey = ""
    @State private var xAPISecret = ""
    @State private var xAccessToken = ""
    @State private var xAccessTokenSecret = ""
    @State private var xOAuth2 = ""
    @State private var connectionMessage: String?
    @State private var connectionError: String?
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Connections & Backup").font(.system(size: 25, weight: .medium, design: .serif))
                    Text("Optional cloud features. Writing stays local until you enable them.")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(theme.muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("GITHUB TOKEN") {
                        SecureField("Personal access token", text: $githubToken)
                        Text("Stored in macOS Keychain. Used for private archive backup and website publishing. Never written to UserDefaults or files.")
                            .font(.caption).foregroundStyle(Color(theme.muted))
                        HStack {
                            Button("Save token") { saveGitHubToken() }
                            Button("Remove token") { githubToken = ""; saveGitHubToken() }
                            Spacer()
                            Text(CredentialVault.hasGitHubToken(store: CloudPreferences.credentials) ? "Token saved" : "No token saved")
                                .font(.caption).foregroundStyle(Color(theme.muted))
                        }
                    }
                    section("PRIVATE ARCHIVE BACKUP") {
                        TextField("owner/repo", text: $backupOwnerRepo)
                        TextField("Branch", text: $backupBranch)
                        TextField("Optional base path", text: $backupBasePath, prompt: Text("archive"))
                        Toggle("Auto-back up on save", isOn: $autoBackup)
                        HStack {
                            Button("Test connection") { testBackup() }.disabled(testing)
                            Button("Back up Archive Now") { Task { await backup.backupNow(archiveRoot: archive.root) } }
                                .buttonStyle(.borderedProminent).disabled(backup.isBackingUp)
                        }
                        statusLine
                    }
                    section("WEBSITE TARGET") {
                        TextField("owner/repo", text: $websiteOwnerRepo)
                        TextField("Branch", text: $websiteBranch)
                        TextField("Directory", text: $websiteDirectory, prompt: Text("essays"))
                        Picker("Frontmatter", selection: $websiteFormat) {
                            ForEach(FrontmatterFormat.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        Picker("Publish mode", selection: $websiteMode) {
                            ForEach(WebsitePublishMode.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                    }
                    section("X CREDENTIALS") {
                        Picker("Auth", selection: $xAuthMethod) {
                            ForEach(XAuthMethod.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        TextField("Optional username", text: $xUsername, prompt: Text("yourhandle"))
                        if xAuthMethod == XAuthMethod.oauth1.rawValue {
                            SecureField("API key", text: $xAPIKey)
                            SecureField("API secret", text: $xAPISecret)
                            SecureField("Access token", text: $xAccessToken)
                            SecureField("Access token secret", text: $xAccessTokenSecret)
                        } else {
                            SecureField("OAuth 2.0 user access token", text: $xOAuth2)
                        }
                        Button("Save X credentials") { saveXCredentials() }
                        Text(CredentialVault.hasXCredentials(store: CloudPreferences.credentials) ? "X credentials saved in Keychain." : "No X credentials saved.")
                            .font(.caption).foregroundStyle(Color(theme.muted))
                    }
                    section("STEALTH CHECK") {
                        Toggle("Scan for unpublished-book phrases before posting", isOn: $stealthEnabled)
                        TextField("Phrases, comma-separated", text: $stealthPhrases)
                    }
                    if let connectionError { Text(connectionError).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                    if let connectionMessage { Text(connectionMessage).font(.caption).foregroundStyle(Color(theme.accent)) }
                    if let error = backup.error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                    if let message = backup.message { Text(message).font(.caption).foregroundStyle(Color(theme.accent)) }
                }
                .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .textFieldStyle(.roundedBorder)
        .padding(28).frame(width: 640, height: 720)
        .background(Color(theme.surface)).foregroundStyle(Color(theme.foreground))
        .tint(Color(theme.accent)).preferredColorScheme(theme.scheme)
        .onAppear { loadSecrets() }
    }

    private var statusLine: some View {
        VStack(alignment: .leading, spacing: 4) {
            if backup.isBackingUp { Text("Backing up archive…").font(.caption) }
            if let date = backup.lastBackupAt {
                Text("Last backup \(date.formatted(date: .abbreviated, time: .shortened)) · \(backup.lastBackupCount) files · \(backup.lastBackupUploaded) uploaded")
                    .font(.caption).foregroundStyle(Color(theme.muted))
            } else {
                Text("No backup has completed yet.").font(.caption).foregroundStyle(Color(theme.muted))
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.6).foregroundStyle(Color(theme.muted))
            content()
        }
    }

    private func loadSecrets() {
        githubToken = (try? CredentialVault.load(.githubToken, store: CloudPreferences.credentials)) ?? ""
        xAPIKey = (try? CredentialVault.load(.xAPIKey, store: CloudPreferences.credentials)) ?? ""
        xAPISecret = (try? CredentialVault.load(.xAPISecret, store: CloudPreferences.credentials)) ?? ""
        xAccessToken = (try? CredentialVault.load(.xAccessToken, store: CloudPreferences.credentials)) ?? ""
        xAccessTokenSecret = (try? CredentialVault.load(.xAccessTokenSecret, store: CloudPreferences.credentials)) ?? ""
        xOAuth2 = (try? CredentialVault.load(.xOAuth2AccessToken, store: CloudPreferences.credentials)) ?? ""
        backup.refreshStatus()
    }

    private func saveGitHubToken() {
        do {
            try CredentialVault.save(githubToken, key: .githubToken, store: CloudPreferences.credentials)
            connectionError = nil
            connectionMessage = githubToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "GitHub token removed from Keychain." : "GitHub token saved in Keychain."
        } catch { connectionError = error.localizedDescription }
    }

    private func saveXCredentials() {
        do {
            try CredentialVault.save(xAPIKey, key: .xAPIKey, store: CloudPreferences.credentials)
            try CredentialVault.save(xAPISecret, key: .xAPISecret, store: CloudPreferences.credentials)
            try CredentialVault.save(xAccessToken, key: .xAccessToken, store: CloudPreferences.credentials)
            try CredentialVault.save(xAccessTokenSecret, key: .xAccessTokenSecret, store: CloudPreferences.credentials)
            try CredentialVault.save(xOAuth2, key: .xOAuth2AccessToken, store: CloudPreferences.credentials)
            connectionError = nil
            connectionMessage = "X credentials saved in Keychain."
        } catch { connectionError = error.localizedDescription }
    }

    private func testBackup() {
        testing = true
        connectionError = nil
        connectionMessage = nil
        Task {
            defer { testing = false }
            do {
                saveGitHubToken()
                let repository = try CloudPreferences.backupRepository()
                let info = try await CloudPreferences.githubClient().testConnection(repository: repository)
                connectionMessage = "Connected to \(info.fullName) (\(info.isPrivate ? "private" : "public"), default branch \(info.defaultBranch))."
            } catch {
                connectionError = error.localizedDescription
            }
        }
    }
}
