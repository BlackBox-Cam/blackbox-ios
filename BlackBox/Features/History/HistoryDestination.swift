import Foundation

enum HistoryDestination: Hashable {
    case sessionDetail(sessionId: String)
    case videoPlayer(sessionId: String)
}

enum HistorySheet: Identifiable {
    case trim(sessionId: String)

    var id: String {
        "\(self)"
    }
}
