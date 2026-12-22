nonisolated enum TripVideoRole: String, Codable, Sendable {
    case single
    case rear
    case front
    case combined

    var title: String {
        switch self {
        case .single: "Video"
        case .rear: "Rear only"
        case .front: "Front only"
        case .combined: "Combined"
        }
    }
}
