import Foundation

/// Provisional pilot thresholds. A candidate is a prompt for review.
nonisolated struct IncidentSignalDetector {
    struct Speed: Sendable {
        let metresPerSecond: Double
        let uptime: TimeInterval
    }

    struct Sample: Sendable {
        let uptime: TimeInterval
        let horizontalG: Double
        let verticalG: Double
        let rotationRate: Double
        let speed: Speed?
    }

    private var previousSample: TimeInterval?
    private var previousSpeed: Speed?
    private var lastHorizontalImpulse: TimeInterval?
    private var lastMountMovement: TimeInterval?
    private var lastCandidate: TimeInterval?

    mutating func evaluate(_ sample: Sample) -> TripIncidentSuggestion.Kind? {
        guard sample.uptime.isFinite, sample.horizontalG.isFinite, sample.verticalG.isFinite,
              sample.rotationRate.isFinite, previousSample.map({ sample.uptime > $0 }) ?? true else { return nil }
        if let previousSample, sample.uptime - previousSample > 0.5 {
            previousSpeed = nil
            lastHorizontalImpulse = nil
            lastMountMovement = sample.uptime
        }
        previousSample = sample.uptime
        if sample.rotationRate >= 1.25 {
            lastMountMovement = sample.uptime
            previousSpeed = nil
            lastHorizontalImpulse = nil
            return nil
        }
        guard lastMountMovement.map({ sample.uptime - $0 >= 2 }) ?? true else { return nil }
        if sample.horizontalG >= 0.32 { lastHorizontalImpulse = sample.uptime }

        guard let speed = sample.speed, (0...75).contains(speed.metresPerSecond),
              (-0.25...1.5).contains(sample.uptime - speed.uptime) else { return nil }
        let priorSpeed = previousSpeed
        if previousSpeed.map({ speed.uptime > $0.uptime }) ?? true { previousSpeed = speed }
        guard lastCandidate.map({ sample.uptime - $0 >= 12 }) ?? true else { return nil }

        let candidate: TripIncidentSuggestion.Kind
        if speed.metresPerSecond >= 4, sample.horizontalG >= 1.2, sample.horizontalG >= sample.verticalG {
            candidate = .impact
        } else if let priorSpeed, priorSpeed.metresPerSecond >= 8,
                  (0.4...2).contains(speed.uptime - priorSpeed.uptime),
                  (priorSpeed.metresPerSecond - speed.metresPerSecond) / (speed.uptime - priorSpeed.uptime) >= 4,
                  lastHorizontalImpulse.map({ sample.uptime - $0 <= 1.5 }) == true {
            candidate = .hardBraking
        } else {
            return nil
        }
        lastCandidate = sample.uptime
        return candidate
    }

    mutating func resetContinuity() {
        previousSample = nil
        previousSpeed = nil
        lastHorizontalImpulse = nil
        lastMountMovement = nil
    }
}
