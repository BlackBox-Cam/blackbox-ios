import Foundation

enum HistoryDestination: Hashable {
    case sessionDetail(sessionId: String)
    case videoPlayer(sessionId: String)
}

enum HistorySheet: Identifiable {
    var id: String {
        "\(self)"
    }
}

