import SwiftUI

/// Alerts that can wait, shown directly under the HUD pills: storage running out, or the phone
/// being warm enough that quality was lowered. One banner at a time; storage takes priority.
struct RecordingAlertBanner: View {
    let storageWarningState: StorageWarningState
    let isThermallyThrottled: Bool
    /// The quality being recorded now, for the time-left estimate.
    let recordingPreset: RecordingQualityPreset

    var body: some View {
        switch storageWarningState {
        case .warning(let remainingBytes):
            NoticeBanner(
                icon: .storage,
                title: "Storage almost full",
                // "420 MB left · about 1 h 40 min"
                message: "\(DisplayFormatting.fileSize(remainingBytes)) left · about "
                    + DisplayFormatting.recordingDuration(bytes: remainingBytes, preset: recordingPreset),
                surface: .overFootage
            )
        case .critical(let remainingBytes):
            NoticeBanner(
                icon: .storage,
                title: "Recording paused",
                message: "Storage is full (\(DisplayFormatting.fileSize(remainingBytes)) left)",
                tone: .critical,
                surface: .overFootage
            )
        case .ok:
            if isThermallyThrottled {
                NoticeBanner(
                    icon: .thermometer,
                    title: "Phone is warm",
                    message: "Recording at lower quality until it cools down",
                    surface: .overFootage
                )
            }
        }
    }
}
