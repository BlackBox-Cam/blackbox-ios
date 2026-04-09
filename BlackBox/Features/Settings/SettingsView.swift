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
    @AppStorage("appearance") private var appearance = "dark"

    init(viewModel: SettingsViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        Form {
            if let thermalWarningState = viewModel.activeThermalWarningState {
                Section {
                    thermalWarningBanner(thermalWarningState)
                }
            }

            Section("Recording") {
                Picker("Resolution", selection: $recordingResolution) {
                    ForEach(RecordingQualityPreset.allCases, id: \.rawValue) { preset in
                        Text(title(for: preset)).tag(preset.rawValue)
                    }
                }

                Picker("Speed Unit", selection: $speedUnit) {
                    ForEach(SpeedUnit.allCases, id: \.rawValue) { unit in
                        Text(unit.title).tag(unit.rawValue)
                    }
                }

                Picker("Default Camera", selection: $defaultCamera) {
                    ForEach(CameraSelection.allCases, id: \.rawValue) { camera in
                        Text(camera.title).tag(camera.rawValue)
                    }
                }

                Toggle("Record Audio", isOn: $recordAudio)
            }

            Section("Storage") {
                Picker("Storage Cap", selection: $storageCapGB) {
                    ForEach(StorageCapOption.allCases, id: \.rawValue) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }

                Toggle("Auto Cleanup", isOn: $autoCleanup)

                Picker("Cleanup Policy", selection: $cleanupPolicy) {
                    ForEach(CleanupPolicy.allCases, id: \.rawValue) { policy in
                        Text(policy.title).tag(policy.rawValue)
                    }
                }
                .disabled(!autoCleanup)
            }

            Section("Appearance") {
                Toggle("Light Mode", isOn: isLightModeBinding)
            }
        }
        .navigationTitle("Settings")
    }
}

#Preview {
    NavigationStack {
        SettingsView(viewModel: SettingsViewModel(thermalMonitor: ThermalMonitor()))
    }
}

private extension SettingsView {
    func thermalWarningBanner(_ warningState: ThermalWarningState) -> some View {
        HStack(alignment: .top) {
            HStack(alignment: .top) {
                Image(systemName: "thermometer.sun.fill")
                    .foregroundStyle(AppTheme.warningColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading) {
                    Text(warningState.title)
                        .font(.headline)

                    Text(warningState.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button("Dismiss", systemImage: "xmark") {
                viewModel.dismissThermalWarning()
            }
            .labelStyle(.iconOnly)
            .accessibilityLabel("Dismiss thermal warning")
        }
    }

    var isLightModeBinding: Binding<Bool> {
        Binding(
            get: {
                appearance == "light"
            },
            set: { isLightMode in
                appearance = isLightMode ? "light" : "dark"
            }
        )
    }

    func title(for preset: RecordingQualityPreset) -> String {
        switch preset {
        case .high:
            return "High (1080p / 30 fps)"
        case .standard:
            return "Standard (720p / 30 fps)"
        case .compact:
            return "Compact (720p / 24 fps)"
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
            return "Back"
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
            return "No Cap"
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
            return "Delete Oldest Sessions First"
        case .deleteLargestEditedClipsFirst:
            return "Delete Largest Edited Clips First"
        case .deleteOldestEditedClipsFirst:
            return "Delete Oldest Edited Clips First"
        }
    }
}
