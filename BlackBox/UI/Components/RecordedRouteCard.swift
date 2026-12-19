import MapKit
import SwiftUI

struct RecordedRouteCard: View {
    @State private var showsRoute = false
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
                RecordedRoutePreview(route: route, plannedRoute: viewModel.plannedRoute)
                    .frame(height: 156)
                    .clipShape(.rect(cornerRadius: Radius.md))
                Button("View route", systemImage: Icon.route.systemName) { showsRoute = true }
                    .buttonStyle(.blackBox(.secondary))
                    .sheet(isPresented: $showsRoute) {
                        NavigationStack {
                            ScrollView {
                                RecordedRouteMap(route: route, plannedRoute: viewModel.plannedRoute, formatSpeed: viewModel.formattedSpeed)
                                    .padding(Spacing.s20)
                            }
                            .screenBackground()
                            .navigationTitle("Route")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showsRoute = false }
                                }
                            }
                        }
                    }
            case .loaded(.none):
                NoticeBanner(
                    icon: .gpsOff,
                    title: "Not enough GPS points for a map",
                    message: "Your saved drive details are still available."
                )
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
