import Foundation

protocol DatabaseManagerProtocol: Sendable {
    func saveSession(_ session: Session) async throws
    func fetchSession(id: String) async throws -> Session?
    func fetchAllSessions() async throws -> [Session]
    func deleteSession(id: String) async throws
    func beginTripDeletion(id: String) async throws
    func pendingTripDeletions() async throws -> [String]
    func writeTripThumbnail(_ data: Data, sessionID: String, to url: URL) async throws
    func fetchTripVideoOutputs(sessionID: String) async throws -> [TripVideoOutput]
    func reserveTripVideoOutput(sessionID: String, role: TripVideoRole, sessionsDirectory: URL) async throws -> TripVideoOutput?
    func prepareTripVideoOutput(_ attempt: TripVideoOutput, spans: [TripVideoOutput.RecordedSpan]) async throws
    func publishTripVideoOutput(_ attempt: TripVideoOutput, sessionsDirectory: URL) async throws
    func interruptTripVideoOutput(_ attempt: TripVideoOutput, sessionsDirectory: URL) async throws
    func recoverTripVideoOutputs(sessionsDirectory: URL) async throws
    func fetchMostRecentSession() async throws -> Session?

    func activateTripSchedule(sessionID: String, at date: Date) async throws -> String?
    func markTripScheduleMissed(_ schedule: TripSchedule, conflict: Bool) async throws -> Bool
    func recordScheduleOutside(_ outside: Bool, for schedule: TripSchedule) async throws
    func tripWasActive(at date: Date) async throws -> Bool
    func pendingScheduleEvents() async throws -> [TripScheduleEvent]
    func acknowledgeScheduleEvent(_ event: TripScheduleEvent) async throws
    func fetchTripSchedules() async throws -> [TripSchedule]
    func confirmTripSchedule(
        plan: PlannedTrip, at date: Date, timeZone: TimeZone, replacing: TripSchedule?
    ) async throws -> TripSchedule?
    func cancelTripSchedule(_ schedule: TripSchedule) async throws -> Bool
    func fetchTripTemplates() async throws -> [TripTemplate]
    func saveTripTemplate(_ template: TripTemplate, replacing: Bool) async throws -> Bool
    func deleteTripTemplate(id: String) async throws
    func armPlan(_ plan: PlannedTrip) async throws
    func replaceArmedPlan(id: String, with plan: PlannedTrip) async throws -> Bool
    func fetchArmedPlan() async throws -> PlannedTrip?
    func fetchPlan(sessionID: String) async throws -> PlannedTrip?
    func cancelPlan(id: String) async throws -> Bool
    func claimPlan(id: String, session: Session) async throws -> Bool
    func discardUnstartedSession(id: String) async throws

    func saveLocationPoint(_ point: LocationPoint) async throws
    func fetchLocationPoints(sessionId: String) async throws -> [LocationPoint]

    func saveTraceBatch(_ batch: TripTraceBatch) async throws
    func fetchTraceBatches(sessionID: String) async throws -> [TripTraceBatch]
    func fetchTraceDistance(sessionID: String) async throws -> TripDistanceAccumulator

    func saveVideoChunk(_ chunk: VideoChunk) async throws
    func fetchVideoChunks(sessionId: String) async throws -> [VideoChunk]
    func fetchVideoChunks(sessionId: String, role: TripVideoRole?) async throws -> [VideoChunk]

    func reserveAttachment(_ attachment: TripAttachment, directory: URL) async throws
    func stampAttachment(_ attachment: TripAttachment, at date: Date, placement: TripAttachment.Placement?) async throws
    func transitionAttachment(_ attachment: TripAttachment, from: TripAttachment.State, to: TripAttachment.State) async throws
    func fetchAttachments(sessionID: String?) async throws -> [TripAttachment]
    func placeAttachment(_ attachment: TripAttachment, placement: TripAttachment.Placement) async throws
    func discardAttachment(_ attachment: TripAttachment, file: URL) async throws

    func saveBookmark(_ bookmark: TripBookmark) async throws
    func saveStopVisit(_ visit: TripStopVisit, sessionID: String) async throws
    func fetchStopVisits(sessionID: String) async throws -> [TripStopVisit]
    /// Saves a stop added during the trip and, for Stop here, its visit, together. Does nothing
    /// once the trip has ended.
    func saveAddedStop(_ stop: TripAddedStop, visit: TripStopVisit?, sessionID: String) async throws
    func fetchAddedStops(sessionID: String) async throws -> [TripAddedStop]
    func saveIncidentSuggestion(_ suggestion: TripIncidentSuggestion) async throws
    func fetchIncidentSuggestions(sessionID: String) async throws -> [TripIncidentSuggestion]
    func resolveIncidentSuggestion(_ suggestion: TripIncidentSuggestion, keep: Bool) async throws
    func fetchBookmarks(sessionID: String) async throws -> [TripBookmark]
    func deleteBookmark(_ bookmark: TripBookmark) async throws
    func setClipProtection(id: String, protected: Bool) async throws

    func reserveBookmarkClip(id: String, sessionID: String) async throws
    func publishBookmarkClip(_ clip: EditedClip, sessionID: String, staged: URL, final: URL) async throws
    func reconcileBookmarkClip(id: String, staged: URL, final: URL) async throws
    func pendingBookmarkClipIDs() async throws -> [String]
    func autoDeleteClip(id: String, file: URL, thumbnail: URL) async throws

    func saveEditedClip(_ clip: EditedClip) async throws
    func fetchEditedClip(id: String) async throws -> EditedClip?
    func fetchAllClips() async throws -> [EditedClip]
    func deleteClip(id: String) async throws
}
