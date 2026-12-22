import SwiftUI

/// The cards Summary and Drive Detail share, Phase 1 and Phase 2 merged: the route, distance
/// driven, Duration / Average / Top speed, Location points and File size (Phase 1's recording
/// details), notices, and the speed chart last.
struct DriveReviewCards: View {
    let session: Session
    let route: RecordedRouteViewModel
    @Binding var showsRoute: Bool
    var bookmarks: [TripBookmark] = []
    var onBookmark: ((TripBookmark) -> Void)?
    let distance: String
    let duration: String
    let averageSpeed: String
    let topSpeed: String
    let locationPoints: String
    /// `nil` for a trip, which has no video file.
    let fileSize: String?
    let speedChartData: SpeedChartData?

    var body: some View {
        VStack(spacing: Spacing.s12) {
            RecordedRouteCard(
                session: session, viewModel: route, distance: distance, showsRoute: $showsRoute,
                bookmarks: bookmarks, onBookmark: onBookmark
            )

            DrivenDistanceCard(session: session, value: distance, plan: route.plan)

            HStack(spacing: Spacing.s10) {
                SessionSummaryMetricCard(title: "Duration", value: duration, size: .regular)
                SessionSummaryMetricCard(title: "Average", value: averageSpeed, size: .regular)
                SessionSummaryMetricCard(title: "Top speed", value: topSpeed, size: .regular)
            }

            HStack(spacing: Spacing.s10) {
                SessionSummaryMetricCard(title: "Location points", value: locationPoints, size: .regular)
                if let fileSize {
                    SessionSummaryMetricCard(title: "File size", value: fileSize, size: .regular)
                }
            }

            if let plan = route.plan, !plan.stops.isEmpty {
                TripStopReview(stops: plan.stops, visits: route.stopVisits, tripEnd: session.endTime)
            }

            DriveReviewNotices(session: session, plan: route.plan)

            if let speedChartData {
                SpeedChartCard(data: speedChartData)
            }
        }
    }
}
