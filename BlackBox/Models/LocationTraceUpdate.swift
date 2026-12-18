import CoreLocation

nonisolated struct LocationTraceUpdate: Sendable {
    let sequence: Int
    let locations: [CLLocation]
}
