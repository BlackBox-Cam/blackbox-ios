import MapKit
import SwiftUI

/// The drive's route on Summary and Drive details: a 190pt map with a "View route" pill that
/// opens the full route, or a short explanation when GPS was too weak to draw one.
struct RecordedRouteCard: View {
    let session: Session
    let viewModel: RecordedRouteViewModel
    /// Distance driven, for the full route's bottom sheet.
    let distance: String
    /// Lets a button outside the card (a trip's "View route") open the full route too.
    var showsRoute: Binding<Bool>?
    var bookmarks: [TripBookmark] = []
    var onBookmark: ((TripBookmark) -> Void)?
    @State private var pendingBookmark: TripBookmark?

    @State private var showsRouteLocally = false

    private var isShowingRoute: Binding<Bool> {
        showsRoute ?? $showsRouteLocally
    }

    var body: some View {
        ZStack {
            Palette.surfaceRaised

            switch viewModel.route {
            case .idle, .loading:
                ProgressView("Loading route…")
                    .foregroundStyle(Palette.inkMuted)
            case .loaded(.some(let route)):
                RecordedRoutePreview(route: route, plannedRoute: viewModel.plannedRoute)
                    .onTapGesture { isShowingRoute.wrappedValue = true }
                    .overlay(alignment: .topTrailing) {
                        Button("View route", systemImage: Icon.route.systemName) {
                            isShowingRoute.wrappedValue = true
                        }
                        .textStyle(.caption, weight: .semibold)
                        .foregroundStyle(Palette.ink)
                        .padding(.vertical, Spacing.s8)
                        .padding(.horizontal, Spacing.s12)
                        .background(Palette.surfaceRaised, in: .capsule)
                        .buttonStyle(.plain)
                        .frame(minHeight: Metrics.touch)
                        .padding(.trailing, Spacing.s10)
                        .padding(.top, Spacing.s4)
                    }
                    .fullScreenCover(isPresented: isShowingRoute, onDismiss: openPendingBookmark) {
                        RouteMapScreen(
                            session: session,
                            route: route,
                            plan: viewModel.plan,
                            distance: distance,
                            formatSpeed: viewModel.formattedSpeed,
                            onClose: { isShowingRoute.wrappedValue = false },
                            bookmarks: bookmarks, onBookmark: { bookmark in
                                pendingBookmark = bookmark
                                isShowingRoute.wrappedValue = false
                            }
                        )
                    }
            case .loaded(.none):
                noMap
            case .failed(let message):
                Text(message)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .padding(Spacing.s16)
            }
        }
        .frame(height: 190)
        .clipShape(.rect(cornerRadius: Radius.xl))
        .task(id: session.id) {
            await viewModel.load(session)
        }
    }

    private func openPendingBookmark() {
        guard let pendingBookmark else { return }
        self.pendingBookmark = nil
        onBookmark?(pendingBookmark)
    }

    private var noMap: some View {
        VStack(spacing: Spacing.s8) {
            Image(systemName: Icon.gpsOff.systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
                .frame(width: 44, height: 44)
                .background(Palette.surfaceControl, in: .circle)
                .accessibilityHidden(true)
            Text("Not enough GPS points for a map")
                .textStyle(.bodyStrong)
                .foregroundStyle(Palette.ink)
            Text(session.recordingMode == .video
                 ? "GPS was weak for most of this drive. Your video and times are saved."
                 : "GPS was weak for most of this trip. Its times are saved.")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
                .lineSpacing(2)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 30)
        .accessibilityElement(children: .combine)
    }
}
