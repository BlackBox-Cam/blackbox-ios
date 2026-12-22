import Foundation

enum RecordingDestination: Hashable {
    case activeSession(planID: String?, reason: TripStartReason, dualCamera: Bool)
    case trackingTrip(planID: String?)
    case plannedTrip
    case sessionDetail(sessionId: String)
    case sessionSummary(sessionId: String)
    case videoPlayer(sessionId: String, bookmarkTime: Date?)
    /// `mergeSummary` is set when the clip was just merged.
    case clipPlayer(clipId: String, mergeSummary: MergedClipSummary?)
}

enum RecordingSheet: Identifiable {
    case trim(sessionId: String, role: TripVideoRole, bookmarkTime: Date?)
    case trimClip(clipId: String)
    case shareConfirmation(ShareConfirmationItem)

    var id: String {
        "\(self)"
    }
}
