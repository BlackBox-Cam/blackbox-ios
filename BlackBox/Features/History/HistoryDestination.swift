import Foundation

enum HistoryDestination: Hashable {
    case sessionDetail(sessionId: String)
    /// `role` opens a both-cameras drive on that view.
    case videoPlayer(sessionId: String, bookmarkTime: Date?, role: TripVideoRole? = nil)
    /// `mergeSummary` is set when the clip was just merged.
    case clipPlayer(clipId: String, mergeSummary: MergedClipSummary?)
}

enum HistorySheet: Identifiable {
    case trim(sessionId: String, role: TripVideoRole, bookmarkTime: Date?)
    case trimClip(clipId: String)

    var id: String {
        "\(self)"
    }
}
