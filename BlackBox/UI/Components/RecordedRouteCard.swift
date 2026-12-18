import MapKit
import SwiftUI

struct RecordedRouteCard: View {
    let session: Session
    let viewModel: RecordedRouteViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            Text("Recorded route")
                .textStyle(.bodyStrong)
                .accessibilityAddTraits(.isHeader)

            switch viewModel.route {
            case .idle, .loading:
                ProgressView("Loading route…")
            case .loaded(.some(let route)):
                RecordedRouteMap(route: route, plannedRoute: viewModel.plannedRoute, formatSpeed: viewModel.formattedSpeed)
            case .loaded(.none):
                Text("No recorded route available.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                if let plan = viewModel.plannedRoute { PlannedRoutePreview(route: plan) }
            case .failed(let message):
                Text(message)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.s16)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
        .task(id: session.id) {
            await viewModel.load(session)
        }
    }
}
