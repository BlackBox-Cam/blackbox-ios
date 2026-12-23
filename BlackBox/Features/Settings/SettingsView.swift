import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @State private var showsLocationServices = false
    @State private var viewModel: SettingsViewModel
    @AppStorage("recordingResolution") private var recordingResolution = RecordingQualityPreset.compact.rawValue
    @AppStorage("speedUnit") private var speedUnit = SpeedUnit.kilometersPerHour.rawValue
    @AppStorage("blackbox.defaultCameraPosition") private var defaultCamera = CameraSelection.back.rawValue
    @AppStorage(AppSettings.videoLocationKey) private var showsLocationOnVideo = true
    @AppStorage("recordAudio") private var recordAudio = true
    @AppStorage(AppSettings.markMomentKey) private var showsMarkMoment = true
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("storageCapGB") private var storageCapGB = 20
    @AppStorage("autoCleanup") private var autoCleanup = true
    @AppStorage("cleanupPolicy") private var cleanupPolicy = CleanupPolicy.deleteLargestEditedClipsFirst.rawValue
    @AppStorage("appearance") private var appearance = AppTheme.defaultAppearance

    let onReviewKeptClips: (() -> Void)?

    init(viewModel: SettingsViewModel, onReviewKeptClips: (() -> Void)? = nil) {
        _viewModel = State(wrappedValue: viewModel)
        self.onReviewKeptClips = onReviewKeptClips
    }

    private var availableStorageCaps: [Int] {
        guard let maximum = viewModel.recordingCapacity?.maximumCapGB, maximum > 0 else {
            return [storageCapGB]
        }
        let presets = StorageCapOption.allCases.map(\.rawValue).filter { $0 <= maximum }
        return Array(Set(presets + [min(storageCapGB, maximum)])).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s8) {
                ScreenHeader(title: "Settings")
                    .padding(.bottom, Spacing.s4)

                if let thermalWarningState = viewModel.activeThermalWarningState {
                    ThermalWarningBanner(
                        warningState: thermalWarningState,
                        addsOuterHorizontalPadding: false,
                        onDismiss: viewModel.dismissThermalWarning
                    )
                }

                SettingsGroup(title: "Recording") {
                    SettingsRow(
                        label: "Video quality",
                        detail: qualityDetail,
                        stacksControl: true
                    ) {
                        ChoiceSegmentedControl(
                            accessibilityLabel: "Video quality",
                            options: RecordingQualityPreset.allCases.map(\.rawValue),
                            selection: $recordingResolution,
                            title: { title(forPresetRawValue: $0) }
                        )
                    }

                    SettingsRow(
                        label: "Start with camera",
                        detail: DualCameraDevices.isSupported
                            ? "Both cameras works on this iPhone. Choose it on Home."
                            : "Both cameras doesn’t work on this iPhone"
                    ) {
                        SettingsMenuValue(
                            accessibilityLabel: "Start with camera",
                            options: CameraSelection.allCases.map(\.rawValue),
                            selection: $defaultCamera,
                            title: { CameraSelection(rawValue: $0)?.title ?? $0 }
                        )
                    }

                    SettingsRow(label: "Record audio") {
                        Toggle("Record audio", isOn: $recordAudio)
                            .toggleStyle(.blackBox)
                            .labelsHidden()
                    }

                    SettingsRow(
                        label: "Mark moment while driving",
                        detail: "Shows the Mark moment button during video recording"
                    ) {
                        Toggle("Mark moment while driving", isOn: $showsMarkMoment)
                            .toggleStyle(.blackBox)
                            .labelsHidden()
                    }

                    SettingsRow(
                        label: "Suggested moments",
                        detail: "Hard braking or a bump. Testing: not in release builds yet"
                    ) {
                        StatusChip(text: "Testing", tone: .warning, showsDot: false)
                    }
                }

                SettingsGroup(title: "Location and trips") {
                    SettingsRow(
                        label: "Location on video",
                        detail: "Place names and coordinates in the picture of new videos"
                    ) {
                        Toggle("Location on video", isOn: $showsLocationOnVideo)
                            .toggleStyle(.blackBox)
                            .labelsHidden()
                    }

                    SettingsRow(label: "Location access", detail: "Needed for speed, distance and routes") {
                        Button("Manage") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(.blackBox(.pill))
                        .accessibilityLabel("Manage location access")
                    }

                    SettingsRow(label: "Map and route services", detail: "What’s sent for maps, routes and place names") {
                        Button("Details") { showsLocationServices = true }
                            .buttonStyle(.blackBox(.pill))
                            .accessibilityLabel("Map and route service details")
                    }

                    SettingsRow(label: "Location history", detail: "Saved GPS points and routes stay on this phone") {
                        Image(systemName: "lock")
                            .foregroundStyle(Palette.accent)
                            .accessibilityHidden(true)
                    }
                }

                SettingsGroup(title: "Display") {
                    SettingsRow(label: "Speed unit") {
                        ChoiceSegmentedControl(
                            accessibilityLabel: "Speed unit",
                            options: SpeedUnit.allCases.map(\.rawValue),
                            selection: $speedUnit,
                            density: .compact,
                            title: { SpeedUnit(rawValue: $0)?.title ?? $0 }
                        )
                    }

                    AppearanceSettingsRow(selection: $appearance)
                }

                SettingsGroup(title: "Storage") {
                    StorageUsageBlock(
                        breakdown: viewModel.storageBreakdown,
                        capGB: storageCapGB,
                        onReviewKeptClips: onReviewKeptClips
                    )

                    if let capacity = viewModel.recordingCapacity {
                        SettingsRow(label: "Available on device", detail: "BlackBox keeps 5 GB free") {
                            Text(DisplayFormatting.fileSize(capacity.availableBytes))
                                .textStyle(.body)
                                .foregroundStyle(Palette.inkMuted)
                        }
                        if !capacity.hasRecordingSpace {
                            NoticeBanner(
                                icon: .storage,
                                title: "Recording unavailable",
                                message: RecordingStorageCapacity.unavailableMessage,
                                tone: .critical
                            )
                        }
                    }

                    SettingsRow(label: "Storage limit") {
                        SettingsMenuValue(
                            accessibilityLabel: "Storage limit",
                            options: availableStorageCaps,
                            selection: $storageCapGB,
                            title: { StorageCapOption(rawValue: $0)?.title ?? "\($0) GB" }
                        )
                        .disabled((viewModel.recordingCapacity?.maximumCapGB ?? 0) == 0)
                    }

                    SettingsRow(label: "Free up space automatically") {
                        Toggle("Free up space automatically", isOn: $autoCleanup)
                            .toggleStyle(.blackBox)
                            .labelsHidden()
                    }

                    SettingsRow(label: "When full, delete") {
                        SettingsMenuValue(
                            accessibilityLabel: "When full, delete",
                            options: CleanupPolicy.allCases.map(\.rawValue),
                            selection: $cleanupPolicy,
                            title: { CleanupPolicy(rawValue: $0)?.title ?? $0 }
                        )
                    }
                    .disabled(!autoCleanup)
                    .opacity(autoCleanup ? 1 : 0.5)
                }

                Menu {
                    ForEach(DriveAgeCutoff.allCases) { cutoff in
                        Button(cutoff.title) {
                            Task { await viewModel.prepareDeletion(olderThan: cutoff) }
                        }
                    }
                } label: {
                    if viewModel.isDeletingOldDrives {
                        ProgressView()
                            .tint(Palette.record)
                            .accessibilityLabel("Deleting drives")
                    } else {
                        Text("Delete drives older than…")
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.blackBox(.destructive))
                .disabled(viewModel.isDeletingOldDrives)
                .padding(.top, Spacing.s8)
                .accessibilityHint("Choose an age, then confirm")
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .screenBackground()
        .task(id: viewModel.libraryRevision) {
            await viewModel.loadStorage()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await viewModel.loadStorage() } }
        }
        .alert("Map and route services", isPresented: $showsLocationServices) {
            Button("Done", role: .cancel) {}
        } message: {
            Text("Apple provides maps, place search, and place names. If you request a planned route preview, BlackBox sends the start and destination coordinates to the routing service.")
        }
        .alert(
            oldDrivesAlertTitle,
            isPresented: oldDrivesAlertIsPresented,
            presenting: viewModel.pendingOldDrivesDeletion
        ) { deletion in
            if deletion.sessionIDs.isEmpty {
                Button("OK", role: .cancel) {
                    viewModel.cancelOldDrivesDeletion()
                }
            } else {
                Button("Delete", role: .destructive) {
                    Task { await viewModel.confirmOldDrivesDeletion(deletion) }
                }
                Button("Cancel", role: .cancel) {
                    viewModel.cancelOldDrivesDeletion()
                }
            }
        } message: { deletion in
            Text(oldDrivesAlertMessage(for: deletion))
        }
        .alert("Couldn't delete every drive", isPresented: deletionErrorIsPresented) {
            Button("OK", role: .cancel) {
                viewModel.dismissDeletionError()
            }
        } message: {
            Text(viewModel.deletionErrorMessage ?? "")
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct AppearanceSettingsRow: View {
    @Binding var selection: String

    private let options = ["dark", "light", "system"]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            SettingsRow(label: "Appearance") {
                segments
            }
            SettingsRow(label: "Appearance", stacksControl: true) {
                segments
            }
            SettingsRow(label: "Appearance", stacksControl: true) {
                SettingsMenuValue(
                    accessibilityLabel: "Appearance",
                    options: options,
                    selection: $selection,
                    title: title
                )
            }
        }
    }

    private var segments: some View {
        ChoiceSegmentedControl(
            accessibilityLabel: "Appearance",
            options: options,
            selection: $selection,
            density: .compact,
            title: title
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    private func title(for option: String) -> String {
        switch option {
        case "dark": "Dark"
        case "light": "Light"
        default: "System"
        }
    }
}

#Preview {
    NavigationStack {
        SettingsView(viewModel: try! DependencyContainer().makeSettingsViewModel())
    }
}

private extension SettingsView {
    /// "Delete 12 drives?", or "No drives older than 1 month" when there's nothing to delete.
    var oldDrivesAlertTitle: String {
        guard let deletion = viewModel.pendingOldDrivesDeletion else { return "" }
        let count = deletion.sessionIDs.count
        guard count > 0 else { return "No drives older than \(deletion.cutoff.title)" }
        return "Delete \(count.formatted(.number)) \(count == 1 ? "drive" : "drives")?"
    }

    func oldDrivesAlertMessage(for deletion: OldDrivesDeletion) -> String {
        guard !deletion.sessionIDs.isEmpty else {
            return "Nothing was deleted."
        }
        return "Drives older than \(deletion.cutoff.title) · \(DisplayFormatting.fileSize(deletion.totalBytes)). "
            + "Saved clips are kept. This can't be undone."
    }

    var oldDrivesAlertIsPresented: Binding<Bool> {
        Binding(
            get: { viewModel.pendingOldDrivesDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.cancelOldDrivesDeletion()
                }
            }
        )
    }

    var deletionErrorIsPresented: Binding<Bool> {
        Binding(
            get: { viewModel.deletionErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissDeletionError()
                }
            }
        )
    }

    /// "1080p · 30 fps", explaining the chosen quality in the row's second line.
    var qualityDetail: String {
        let preset = RecordingQualityPreset(rawValue: recordingResolution) ?? .compact
        return DisplayFormatting.qualitySummary(preset)
    }

    func title(forPresetRawValue rawValue: String) -> String {
        switch RecordingQualityPreset(rawValue: rawValue) {
        case .high:
            return "High"
        case .standard:
            return "Standard"
        case .compact, nil:
            return "Compact"
        }
    }
}

private enum SpeedUnit: String, CaseIterable {
    case kilometersPerHour = "kmh"
    case milesPerHour = "mph"

    var title: String {
        switch self {
        case .kilometersPerHour:
            return "km/h"
        case .milesPerHour:
            return "mph"
        }
    }
}

enum CameraSelection: String, CaseIterable {
    case back
    case front

    var title: String {
        switch self {
        case .back:
            return "Rear"
        case .front:
            return "Front"
        }
    }
}

private enum StorageCapOption: Int, CaseIterable {
    case noCap = 0
    case fiveGB = 5
    case tenGB = 10
    case twentyGB = 20
    case thirtyGB = 30
    case fortyGB = 40
    case fiftyGB = 50

    var title: String {
        switch self {
        case .noCap:
            return "No limit"
        case .fiveGB:
            return "5 GB"
        case .tenGB:
            return "10 GB"
        case .twentyGB:
            return "20 GB"
        case .thirtyGB:
            return "30 GB"
        case .fortyGB:
            return "40 GB"
        case .fiftyGB:
            return "50 GB"
        }
    }
}

enum CleanupPolicy: String, CaseIterable {
    case off
    case deleteOldestSessionsFirst
    case deleteLargestEditedClipsFirst
    case deleteOldestEditedClipsFirst

    var title: String {
        switch self {
        case .off:
            return "Off"
        case .deleteOldestSessionsFirst:
            return "Oldest drives first"
        case .deleteLargestEditedClipsFirst:
            return "Largest edited clips first"
        case .deleteOldestEditedClipsFirst:
            return "Oldest edited clips first"
        }
    }
}
