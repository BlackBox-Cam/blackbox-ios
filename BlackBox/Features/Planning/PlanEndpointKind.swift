/// Which end of a planned trip is being chosen.
import Foundation

enum PlanEndpointKind: Identifiable, Hashable {
    case start
    case end
    case stop(UUID)

    var id: Self { self }
    var label: String { self == .start ? "START" : "END" }
    var pickerTitle: String {
        switch self {
        case .start: "Choose start"
        case .end: "Choose end"
        case .stop: "Choose stop"
        }
    }
    var placeholder: String { self == .start ? "Where it starts" : "Where it ends" }
}
