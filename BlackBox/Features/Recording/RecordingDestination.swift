import Foundation

enum RecordingDestination: Hashable {
    case activeSession(planID: String?, reason: TripStartReason, dualCamera: Bool)
    case trackingTrip(planID: String?)
    case plannedTrip
    case sessionDetail(sessionId: String)
    case sessionSummary(sessionId: String)
    /// `role` opens a both-cameras drive on that view.
    case videoPlayer(sessionId: String, bookmarkTime: Date?, role: TripVideoRole? = nil)
    /// `mergeSummary` is set when the clip was just merged.
    /// `justSaved` shows "Saved to Clips" after Keep a clip.
    case clipPlayer(clipId: String, mergeSummary: MergedClipSummary?, justSaved: Bool = false)
}

enum RecordingSheet: Identifiable {
    case trim(sessionId: String, role: TripVideoRole, bookmarkTime: Date?)
    case trimClip(clipId: String)
    case shareConfirmation(ShareConfirmationItem)

    var id: String {
        "\(self)"
    }
}
