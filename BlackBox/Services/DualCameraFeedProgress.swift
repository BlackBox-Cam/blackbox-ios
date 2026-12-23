/// Measures stalls from accepted frames using a monotonic clock.
nonisolated struct DualCameraFeedProgress {
    private var firstFrame: ContinuousClock.Instant?
    private var lastFrames: [TripVideoRole: ContinuousClock.Instant] = [:]

    mutating func acceptFrame(from role: TripVideoRole, at now: ContinuousClock.Instant) -> TripVideoRole? {
        guard role == .rear || role == .front else { return nil }
        let first = firstFrame ?? now
        firstFrame = first
        lastFrames[role] = now

        let other: TripVideoRole = role == .rear ? .front : .rear
        let last = lastFrames[other] ?? first
        return last.duration(to: now) > .seconds(2) ? other : nil
    }
}
