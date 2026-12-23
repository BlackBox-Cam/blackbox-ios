internal import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class AppSettings {
    private(set) var recordingResolution: String = RecordingQualityPreset.compact.rawValue
    private(set) var speedUnit: String = "kmh"
    private(set) var defaultCamera: String = CameraSelection.back.rawValue
    static let videoLocationKey = "showsLocationOnVideo"
    /// Shows Mark moment on the video recording screen; on unless turned off in Settings.
    static let markMomentKey = "showsMarkMoment"

    var showsLocationOnVideo: Bool { defaults.object(forKey: Self.videoLocationKey) as? Bool ?? true }

    private(set) var recordAudio: Bool = true
    private(set) var storageCapGB: Int = 20
    private(set) var autoCleanup: Bool = true
    private(set) var cleanupPolicy: String = CleanupPolicy.deleteLargestEditedClipsFirst.rawValue
    private(set) var appearance: String = AppTheme.defaultAppearance
    private(set) var revision: Int = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observerTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reloadFromDefaults()
        observerTask = Task { [weak self] in
            guard let self else { return }
            for await _ in NotificationCenter.default.notifications(named: UserDefaults.didChangeNotification) {
                self.reloadFromDefaults()
            }
        }
    }

    var recordingPreset: RecordingQualityPreset {
        RecordingQualityPreset(rawValue: recordingResolution) ?? .compact
    }

    var usesMph: Bool {
        speedUnit == "mph"
    }

    var speedUnitLabel: String {
        usesMph ? "mph" : "km/h"
    }

    func formatSpeed(_ speedKmh: Double, includeAverageSuffix: Bool = false) -> String {
        let displaySpeed = usesMph ? speedKmh * 0.621371 : speedKmh
        let formattedValue = displaySpeed.formatted(
            .number
                .precision(.fractionLength(0))
                .rounded(rule: .toNearestOrAwayFromZero)
        )

        if includeAverageSuffix {
            return "\(formattedValue) \(speedUnitLabel) avg"
        }

        return "\(formattedValue) \(speedUnitLabel)"
    }

    /// The speed number alone, in the driver's unit ("41"), for layouts that set the unit apart.
    func formatSpeedValue(_ speedKmh: Double) -> String {
        let displaySpeed = usesMph ? speedKmh * 0.621371 : speedKmh
        return displaySpeed.formatted(
            .number
                .precision(.fractionLength(0))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
    }

    var defaultCameraPosition: AVCaptureDevice.Position {
        switch defaultCamera {
        case CameraSelection.front.rawValue:
            return .front
        case CameraSelection.back.rawValue:
            return .back
        default:
            return .back
        }
    }

    /// Saves the single camera a video drive starts with (Settings' "Start with camera" and
    /// Home's Rear/Front choice). Applied at once, so a drive started right after uses it.
    func setDefaultCamera(_ selection: CameraSelection) {
        defaults.set(selection.rawValue, forKey: "blackbox.defaultCameraPosition")
        reloadFromDefaults()
    }

    deinit {
        observerTask?.cancel()
    }

    private func reloadFromDefaults() {
        let previousSnapshot = snapshot

        recordingResolution = defaults.string(forKey: "recordingResolution") ?? RecordingQualityPreset.compact.rawValue
        speedUnit = defaults.string(forKey: "speedUnit") ?? "kmh"
        defaultCamera = defaults.string(forKey: "blackbox.defaultCameraPosition") ?? CameraSelection.back.rawValue
        recordAudio = defaults.object(forKey: "recordAudio") as? Bool ?? true
        storageCapGB = defaults.object(forKey: "storageCapGB") as? Int ?? 20
        autoCleanup = defaults.object(forKey: "autoCleanup") as? Bool ?? true
        cleanupPolicy = defaults.string(forKey: "cleanupPolicy") ?? CleanupPolicy.deleteLargestEditedClipsFirst.rawValue
        appearance = defaults.string(forKey: "appearance") ?? AppTheme.defaultAppearance

        if snapshot != previousSnapshot {
            revision += 1
        }
    }

    private var snapshot: Snapshot {
        Snapshot(
            recordingResolution: recordingResolution,
            speedUnit: speedUnit,
            defaultCamera: defaultCamera,
            recordAudio: recordAudio,
            storageCapGB: storageCapGB,
            autoCleanup: autoCleanup,
            cleanupPolicy: cleanupPolicy,
            appearance: appearance
        )
    }
}

private extension AppSettings {
    struct Snapshot: Equatable {
        let recordingResolution: String
        let speedUnit: String
        let defaultCamera: String
        let recordAudio: Bool
        let storageCapGB: Int
        let autoCleanup: Bool
        let cleanupPolicy: String
        let appearance: String
    }
}
