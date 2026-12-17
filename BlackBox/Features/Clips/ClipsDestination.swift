import Foundation

enum ClipsDestination: Hashable {
    /// `mergeSummary` is set when the clip was just merged.
    case videoPlayer(clipId: String, mergeSummary: MergedClipSummary? = nil)
}

enum ClipsSheet: Identifiable {
    case trim(clipId: String)

    var id: String {
        "\(self)"
    }
}
