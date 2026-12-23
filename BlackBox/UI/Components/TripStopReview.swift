import SwiftUI

struct TripStopReview: View {
    let stops: [PlannedTrip.Stop]
    let visits: [TripStopVisit]
    let tripEnd: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            Text("Planned stops")
                .textStyle(.bodyStrong)
                .accessibilityAddTraits(.isHeader)
            ForEach(stops) { stop in
                VStack(alignment: .leading, spacing: Spacing.s4) {
                    Text(stop.endpoint.name)
                        .textStyle(.bodyStrong)
                    if let visit = visits.first(where: { $0.id == stop.id }) {
                        let arrivalLabel = visit.arrivalSource == .manual ? "Checked in" : "Arrived"
                        Text("\(arrivalLabel) \(visit.arrivalTime.formatted(date: .omitted, time: .shortened))")
                        if let departure = visit.departure {
                            let departureLabel = visit.departureSource == .manual ? "Resumed manually" : "Departed"
                            Text("\(departureLabel) \(departure.formatted(date: .omitted, time: .shortened))")
                        } else if let end = visit.endedAt ?? tripEnd {
                            Text("Trip ended \(end.formatted(date: .omitted, time: .shortened))")
                        }
                        if let end = visit.dwellEnd ?? tripEnd {
                            Text(Duration.seconds(max(0, end.timeIntervalSince(visit.arrivalTime))),
                                 format: .time(pattern: .hourMinuteSecond))
                                .accessibilityLabel("Time at stop")
                        }
                    } else {
                        Text("Unvisited")
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}
