import SwiftUI

struct SettingsView: View {
    @State private var viewModel: SettingsViewModel
    @AppStorage("recordingResolution") private var recordingResolution = RecordingQualityPreset.compact.rawValue
    @AppStorage("speedUnit") private var speedUnit = SpeedUnit.kilometersPerHour.rawValue
    @AppStorage("blackbox.defaultCameraPosition") private var defaultCamera = CameraSelection.back.rawValue
    @AppStorage("recordAudio") private var recordAudio = true
    @AppStorage("storageCapGB") private var storageCapGB = 20
    @AppStorage("autoCleanup") private var autoCleanup = true
    @AppStorage("cleanupPolicy") private var cleanupPolicy = CleanupPolicy.deleteLargestEditedClipsFirst.rawValue
    @AppStorage("appearance") private var appearance = AppTheme.defaultAppearance

    init(viewModel: SettingsViewModel) {
        _viewModel = State(wrappedValue: viewModel)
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

                    SettingsRow(label: "Start with camera") {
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

                    SettingsRow(label: "Appearance") {
                        ChoiceSegmentedControl(
                            accessibilityLabel: "Appearance",
                            options: ["dark", "light", "system"],
                            selection: $appearance,
                            density: .compact,
                            title: { Self.appearanceTitle(for: $0) }
                        )
                    }
                }

                SettingsGroup(title: "Storage") {
                    StorageUsageBlock(
                        breakdown: viewModel.storageBreakdown,
                        capGB: storageCapGB
                    )

                    SettingsRow(label: "Storage limit") {
                        SettingsMenuValue(
                            accessibilityLabel: "Storage limit",
                            options: StorageCapOption.allCases.map(\.rawValue),
                            selection: $storageCapGB,
                            title: { StorageCapOption(rawValue: $0)?.title ?? "\($0) GB" }
                        )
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
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .screenBackground()
        .task(id: viewModel.libraryRevision) {
            await viewModel.loadStorage()
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

#Preview {
    NavigationStack {
        SettingsView(viewModel: try! DependencyContainer().makeSettingsViewModel())
    }
}

private extension SettingsView {
    static func appearanceTitle(for appearance: String) -> String {
        switch appearance {
        case "light": "Light"
        case "dark": "Dark"
        default: "System"
        }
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
