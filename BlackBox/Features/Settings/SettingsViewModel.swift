import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel: ThermalWarningPresenting {
    /// Space used, split into drives and clips; `nil` until loaded or if it can't be read.
    private(set) var recordingCapacity: RecordingStorageCapacity?
    private(set) var storageBreakdown: StorageBreakdown?
    /// The drives a chosen age would delete, awaiting confirmation. Empty `sessionIDs` means
    /// there was nothing that old.
    private(set) var pendingOldDrivesDeletion: OldDrivesDeletion?
    private(set) var isDeletingOldDrives = false
    private(set) var deletionErrorMessage: String?

    private let thermalMonitor: ThermalMonitorProtocol
    private let storageService: StorageServiceProtocol
    private let database: DatabaseManagerProtocol
    private let sessionLibraryRefreshController: SessionLibraryRefreshController
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    init(
        thermalMonitor: ThermalMonitorProtocol,
        storageService: StorageServiceProtocol,
        database: DatabaseManagerProtocol,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        self.thermalMonitor = thermalMonitor
        self.storageService = storageService
        self.database = database
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    var thermalWarningMonitor: ThermalMonitorProtocol {
        thermalMonitor
    }

    /// Changes whenever a drive or clip is saved or deleted, so the block can reload.
    var libraryRevision: String {
        "\(sessionLibraryRefreshController.revision)-\(clipsLibraryRefreshController.revision)"
    }

    func loadStorage() async {
        async let breakdown = try? storageService.storageBreakdown()
        let capacity = try? await storageService.recordingStorageCapacity()
        let usage = await breakdown
        guard !Task.isCancelled else { return }
        recordingCapacity = capacity
        storageBreakdown = usage
    }

    /// Finds finished drives that started before the cutoff, for the confirmation.
    /// A drive still recording is never included.
    func prepareDeletion(olderThan cutoff: DriveAgeCutoff) async {
        do {
            let cutoffDate = cutoff.cutoffDate(from: .now)
            let oldDrives = try await database.fetchAllSessions().filter {
                $0.endTime != nil && $0.status == "completed" && $0.startTime < cutoffDate
            }
            pendingOldDrivesDeletion = OldDrivesDeletion(
                cutoff: cutoff,
                sessionIDs: oldDrives.map(\.id),
                totalBytes: oldDrives.reduce(0) { $0 + $1.totalFileSizeBytes }
            )
        } catch {
            deletionErrorMessage = error.localizedDescription
        }
    }

    func cancelOldDrivesDeletion() {
        pendingOldDrivesDeletion = nil
    }

    /// Deletes the confirmed drives and their files. Clips made from them are kept.
    /// Takes the deletion itself: the alert clears `pendingOldDrivesDeletion` as it closes.
    func confirmOldDrivesDeletion(_ deletion: OldDrivesDeletion) async {
        guard !isDeletingOldDrives else { return }
        pendingOldDrivesDeletion = nil
        isDeletingOldDrives = true
        defer { isDeletingOldDrives = false }

        do {
            for sessionId in deletion.sessionIDs {
                try await storageService.deleteSessionData(sessionId: sessionId)
                try await database.deleteSession(id: sessionId)
            }
        } catch {
            deletionErrorMessage = error.localizedDescription
        }

        // Refresh History and Home even after a partial failure.
        sessionLibraryRefreshController.invalidate()
        await loadStorage()
    }

    func dismissDeletionError() {
        deletionErrorMessage = nil
    }
}
