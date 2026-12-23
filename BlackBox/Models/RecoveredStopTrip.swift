import Foundation

nonisolated struct RecoveredStopTrip: Sendable {
    let session: Session
    let plan: PlannedTrip
    let visits: [TripStopVisit]
    let chunks: [VideoChunk]
    let batches: [TripTraceBatch]
    var addedStops: [TripAddedStop] = []
}
