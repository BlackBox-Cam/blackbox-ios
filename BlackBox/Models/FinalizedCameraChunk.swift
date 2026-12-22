import Foundation

nonisolated struct FinalizedCameraChunk: Sendable {
    let url: URL
    let role: TripVideoRole
    let firstFrame: Date?
    let lastFrameEnd: Date?
}
