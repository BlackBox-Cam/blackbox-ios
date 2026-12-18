import Foundation

enum RecordingDestination: Hashable {
    case activeSession
    case trackingTrip
    case sessionDetail(sessionId: String)
    case sessionSummary(sessionId: String)
    case videoPlayer(sessionId: String)
    /// `mergeSummary` is set when the clip was just merged.
    case clipPlayer(clipId: String, mergeSummary: MergedClipSummary?)
}

enum RecordingSheet: Identifiable {
    case trim(sessionId: String)
    case trimClip(clipId: String)
    case shareConfirmation(ShareConfirmationItem)

    var id: String {
        "\(self)"
    }
}
