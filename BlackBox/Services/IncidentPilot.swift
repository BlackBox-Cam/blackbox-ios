import CoreLocation
import CoreMotion
import Foundation

@MainActor
final class IncidentPilot {
    static var isEnabled: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-BlackBoxIncidentPilot")
        #else
        false
        #endif
    }

    private let motion = CMMotionManager()
    private var sampler: Task<Void, Never>?
    private var detector = IncidentSignalDetector()
    private var clockAnchor: (date: Date, uptime: TimeInterval)?
    private let database: DatabaseManagerProtocol

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    isolated deinit {
        sampler?.cancel()
        motion.stopDeviceMotionUpdates()
    }

    func start(
        sessionID: String,
        location: @escaping @MainActor () -> CLLocation?,
        traceFix: @escaping @MainActor () -> TripTraceFix?
    ) -> Bool {
        guard Self.isEnabled, motion.isDeviceMotionAvailable else { return false }
        guard sampler == nil else { return true }
        clockAnchor = (.now, ProcessInfo.processInfo.systemUptime)
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates()
        sampler = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard !Task.isCancelled, let self else { return }
                await self.sample(sessionID: sessionID, location: location(), traceFix: traceFix())
            }
        }
        return true
    }

    func stop() {
        sampler?.cancel()
        sampler = nil
        motion.stopDeviceMotionUpdates()
        detector.resetContinuity()
        clockAnchor = nil
    }

    private func sample(sessionID: String, location: CLLocation?, traceFix: TripTraceFix?) async {
        guard let sample = motion.deviceMotion, let clockAnchor else { return }
        let uptime = ProcessInfo.processInfo.systemUptime
        let age = uptime - sample.timestamp
        guard (0...0.25).contains(age) else { return }
        let now = Date.now
        let acceleration = sample.userAcceleration
        let gravity = sample.gravity
        let rotation = sample.rotationRate
        let vertical = acceleration.x * gravity.x + acceleration.y * gravity.y + acceleration.z * gravity.z
        let squared = acceleration.x * acceleration.x + acceleration.y * acceleration.y + acceleration.z * acceleration.z
        let horizontal = sqrt(max(0, squared - vertical * vertical))
        let speed = location.flatMap { fix -> IncidentSignalDetector.Speed? in
            let age = now.timeIntervalSince(fix.timestamp)
            guard (0...1.5).contains(age), (0...30).contains(fix.horizontalAccuracy),
                  (0...2.5).contains(fix.speedAccuracy) else { return nil }
            return .init(metresPerSecond: fix.speed, uptime: clockAnchor.uptime + fix.timestamp.timeIntervalSince(clockAnchor.date))
        }
        let observation = IncidentSignalDetector.Sample(
            uptime: sample.timestamp, horizontalG: horizontal, verticalG: abs(vertical),
            rotationRate: hypot(hypot(rotation.x, rotation.y), rotation.z), speed: speed
        )
        guard let kind = detector.evaluate(observation), !Task.isCancelled else { return }
        let timestamp = clockAnchor.date.addingTimeInterval(sample.timestamp - clockAnchor.uptime)
        let placement = TripAttachmentStore.capturePlacement(at: timestamp, fixes: traceFix.map { [$0] } ?? [])
        let suggestion = TripIncidentSuggestion(
            id: UUID(), sessionID: sessionID, timestamp: timestamp, kind: kind,
            position: placement.map { .init(latitude: $0.latitude, longitude: $0.longitude) }
        )
        try? await database.saveIncidentSuggestion(suggestion)
    }
}
