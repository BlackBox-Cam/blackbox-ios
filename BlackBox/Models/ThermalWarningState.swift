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
            "Phone Temperature Elevated"
        case .thermalCritical:
            "Phone is Overheating"
        case .systemPressure:
            "Camera Under System Pressure"
        }
    }

    var message: String {
        switch kind {
        case .thermalElevated:
            "Recording quality has been reduced to help the phone cool down."
        case .thermalCritical:
            "Recording quality has been reduced. Consider ending the session or repositioning the phone out of direct sunlight."
        case .systemPressure:
            "The camera became unavailable because of system pressure. Consider cooling or repositioning the phone before continuing."
        }
    }
}
