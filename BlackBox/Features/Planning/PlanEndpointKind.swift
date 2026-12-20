/// Which end of a planned trip is being chosen.
enum PlanEndpointKind: String, Identifiable, Hashable {
    case start
    case end

    var id: Self { self }
    var label: String { self == .start ? "START" : "END" }
    var pickerTitle: String { self == .start ? "Choose start" : "Choose end" }
    var placeholder: String { self == .start ? "Where it starts" : "Where it ends" }
}
