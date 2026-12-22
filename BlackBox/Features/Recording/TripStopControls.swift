import SwiftUI

struct TripStopControls: View {
    let tracker: TripStopTracker

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: Spacing.s6) {
                if let visit = tracker.activeVisit, let stop = tracker.activeStop {
                    let end = visit.dwellEnd ?? context.date
                    let duration = max(0, end.timeIntervalSince(visit.arrival.timestamp))
                    Text(stop.endpoint.name)
                        .textStyle(.bodyStrong)
                    Text(Duration.seconds(duration), format: .time(pattern: .hourMinuteSecond))
                        .monospacedDigit()
                        .accessibilityLabel("Time at stop")
                    Button("Resume trip") { Task { await tracker.resume() } }
                        .buttonStyle(.blackBox(.secondary))
                } else if let stop = tracker.nextStop {
                    Text("Next stop · \(stop.endpoint.name)")
                        .textStyle(.bodyStrong)
                    let nearby = tracker.availableStops(at: context.date)
                    if !nearby.isEmpty {
                        Menu("I’ve arrived") {
                            ForEach(nearby) { stop in
                                Button(stop.endpoint.name) {
                                    Task { await tracker.arrive(id: stop.id) }
                                }
                            }
                        }
                        .frame(minHeight: Metrics.touch)
                    }
                }
                if tracker.saveFailed {
                    Text("Couldn’t save the stop visit.")
                        .textStyle(.caption)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Spacing.s12)
            .padding(.vertical, Spacing.s6)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        }
    }
}
