import Foundation

struct ThermalWarningState: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable {
        case thermalElevated
        case thermalCritical
        case systemPressure
    }

    let id: UUID
    let kind: Kind
    let startedAt: Date
    let thermalState: ProcessInfo.ThermalState?

    init(
        id: UUID = UUID(),
        kind: Kind,
        startedAt: Date = .now,
        thermalState: ProcessInfo.ThermalState? = nil
    ) {
        self.id = id
        self.kind = kind
        self.startedAt = startedAt
        self.thermalState = thermalState
    }

    var title: String {
        switch kind {
        case .thermalElevated:
            "Phone is warm"
        case .thermalCritical:
            "Phone is overheating"
        case .systemPressure:
            "Camera unavailable"
        }
    }

    var message: String {
        switch kind {
        case .thermalElevated:
            "Recording at lower quality until it cools down."
        case .thermalCritical:
            "Recording continues at lower quality. Pull over and end the drive soon to protect your phone and footage."
        case .systemPressure:
            "The phone is under strain. Cool it down or move it out of direct sunlight before you continue."
        }
    }
}
