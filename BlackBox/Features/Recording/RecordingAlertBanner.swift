import SwiftUI

/// Alerts that can wait, shown under the HUD pills: storage running out, or the phone being
/// warm enough that quality was lowered. One banner at a time; storage takes priority.
/// The driver can dismiss a warning; it stays away until that condition ends and comes back.
struct RecordingAlertBanner: View {
    /// Which banner is showing, so a dismissal can be remembered for just that warning.
    enum Kind: Equatable {
        case storageLow
        case storageFull
        case warm
    }

    let storageWarningState: StorageWarningState
    let isThermallyThrottled: Bool
    /// The quality being recorded now, for the time-left estimate.
    let recordingPreset: RecordingQualityPreset
    /// The banner the driver dismissed, if any.
    let dismissedKind: Kind?
    let onDismiss: (Kind) -> Void

    static func kind(storageWarningState: StorageWarningState, isThermallyThrottled: Bool) -> Kind? {
        switch storageWarningState {
        case .warning: .storageLow
        case .critical: .storageFull
        case .ok: isThermallyThrottled ? .warm : nil
        }
    }

    var body: some View {
        let kind = Self.kind(storageWarningState: storageWarningState, isThermallyThrottled: isThermallyThrottled)

        if let kind, kind != dismissedKind {
            switch storageWarningState {
            case .warning(let remainingBytes):
                NoticeBanner(
                    icon: .storage,
                    title: "Storage almost full",
                    // "420 MB left · about 1 h 40 min"
                    message: "\(DisplayFormatting.fileSize(remainingBytes)) left · about "
                        + DisplayFormatting.recordingDuration(bytes: remainingBytes, preset: recordingPreset),
                    surface: .overFootage,
                    onDismiss: { onDismiss(kind) }
                )
            case .critical(let remainingBytes):
                // Recording has stopped, so this one can't be dismissed.
                NoticeBanner(
                    icon: .storage,
                    title: "Recording paused",
                    message: "Storage is full (\(DisplayFormatting.fileSize(remainingBytes)) left)",
                    tone: .critical,
                    surface: .overFootage
                )
            case .ok:
                NoticeBanner(
                    icon: .thermometer,
                    title: "Phone is warm",
                    message: "Recording at lower quality until it cools down",
                    surface: .overFootage,
                    onDismiss: { onDismiss(kind) }
                )
            }
        }
    }
}
