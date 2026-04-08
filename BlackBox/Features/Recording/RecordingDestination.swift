import Foundation

enum RecordingDestination: Hashable {
    case activeSession
    case sessionDetail(sessionId: String)
    case sessionSummary(sessionId: String)
    case videoPlayer(sessionId: String)
}

enum RecordingSheet: Identifiable {
    case trim(sessionId: String)
    case merge(sessionId: String)
    case shareConfirmation(ShareConfirmationItem)

    var id: String {
        "\(self)"
    }
}
