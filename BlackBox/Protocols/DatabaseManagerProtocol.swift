import Foundation

protocol DatabaseManagerProtocol: Sendable {
    func saveSession(_ session: Session) async throws
    func fetchSession(id: String) async throws -> Session?
    func fetchAllSessions() async throws -> [Session]
    func deleteSession(id: String) async throws
    func fetchMostRecentSession() async throws -> Session?

    func saveLocationPoint(_ point: LocationPoint) async throws
    func fetchLocationPoints(sessionId: String) async throws -> [LocationPoint]

    func saveTraceBatch(_ batch: TripTraceBatch) async throws
    func fetchTraceBatches(sessionID: String) async throws -> [TripTraceBatch]
    func fetchTraceDistance(sessionID: String) async throws -> TripDistanceAccumulator

    func saveVideoChunk(_ chunk: VideoChunk) async throws
    func fetchVideoChunks(sessionId: String) async throws -> [VideoChunk]

    func saveEditedClip(_ clip: EditedClip) async throws
    func fetchEditedClip(id: String) async throws -> EditedClip?
    func fetchAllClips() async throws -> [EditedClip]
    func deleteClip(id: String) async throws
}
