import Foundation
import SwiftUI
import ZenCore

@MainActor
final class BackupCoordinator: ObservableObject {
    @Published var isBackingUp = false
    @Published var message: String?
    @Published var error: String?
    @Published var lastBackupAt: Date?
    @Published var lastBackupCount = 0
    @Published var lastBackupUploaded = 0
    private var pending: Task<Void, Never>?

    init() { refreshStatus() }

    func refreshStatus() {
        let stamp = UserDefaults.standard.double(forKey: CloudPreferences.lastBackupAt)
        lastBackupAt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        lastBackupCount = UserDefaults.standard.integer(forKey: CloudPreferences.lastBackupCount)
        lastBackupUploaded = UserDefaults.standard.integer(forKey: CloudPreferences.lastBackupUploaded)
    }

    func backupNow(archiveRoot: URL) async {
        guard !isBackingUp else { return }
        isBackingUp = true
        error = nil
        message = nil
        defer { isBackingUp = false }
        do {
            let store = try ArchiveStore(root: archiveRoot)
            let repository = try CloudPreferences.backupRepository()
            let github = try CloudPreferences.githubClient()
            let result = try await ArchiveBackupService(github: github).backup(
                store: store,
                repository: repository,
                lastKnown: CloudPreferences.loadBackupIndex()
            )
            CloudPreferences.recordBackup(result)
            refreshStatus()
            if result.uploaded == 0 {
                message = "Archive already matches the private backup. \(result.fileCount) files checked."
            } else {
                message = "Backed up \(result.uploaded) changed \(result.uploaded == 1 ? "file" : "files"). \(result.skipped) unchanged."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func scheduleAutoBackup(archiveRoot: URL) {
        guard UserDefaults.standard.bool(forKey: CloudPreferences.autoBackup) else { return }
        pending?.cancel()
        pending = Task { [archiveRoot] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            await backupNow(archiveRoot: archiveRoot)
        }
    }
}
