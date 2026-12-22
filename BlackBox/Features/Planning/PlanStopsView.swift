import SwiftUI

struct PlanStopsView: View {
    let viewModel: PlannedTripViewModel
    let onChoose: (PlanEndpointKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s6) {
            ForEach(Array(viewModel.stops.enumerated()), id: \.element.id) { index, stop in
                HStack {
                    Button("Stop \(index + 1) · \(stop.endpoint.name)") {
                        onChoose(.stop(stop.id))
                    }
                    .frame(maxWidth: .infinity, minHeight: Metrics.touch, alignment: .leading)

                    Menu("Actions for stop \(index + 1)", systemImage: "ellipsis.circle") {
                        Button("Move earlier", systemImage: "arrow.up") {
                            viewModel.moveStop(id: stop.id, by: -1)
                        }
                        .disabled(index == 0)
                        Button("Move later", systemImage: "arrow.down") {
                            viewModel.moveStop(id: stop.id, by: 1)
                        }
                        .disabled(index == viewModel.stops.count - 1)
                        Button("Remove stop", systemImage: "trash", role: .destructive) {
                            viewModel.stops.removeAll { $0.id == stop.id }
                        }
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: Metrics.touch, minHeight: Metrics.touch)
                }
            }

            Button("Add stop", systemImage: "plus") {
                onChoose(.stop(UUID()))
            }
            .frame(minHeight: Metrics.touch)
            .disabled(viewModel.stops.count >= PlannedTrip.maximumStops)
        }
        .foregroundStyle(Palette.ink)
    }
}
