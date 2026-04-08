import Foundation

enum RecordingDestination: Hashable {
    case activeSession
    case sessionSummary(sessionId: String)
    case videoPlayer(sessionId: String)
}

enum RecordingSheet: Identifiable {
    case trim(sessionId: String)
    case merge(sessionId: String)
    case shareConfirmation(fileURL: URL, fileSize: Int64)

    var id: String {
        "\(self)"
    }
}
