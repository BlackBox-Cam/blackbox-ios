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
    var onShare: ((ShareConfirmationItem) -> Void)?
    var onPlayFromPlace: ((Date) -> Void)?
    var playViewTitle: String?

    private var exportMetrics: TripExportRequest.Metrics {
        let hasSpeed: Bool
        if case .loaded(let recorded) = route.route {
            hasSpeed = recorded?.fixes.contains { fix in
                fix.speedKmh.map { $0.isFinite && $0 >= 0 } ?? false
            } ?? false
        } else {
            hasSpeed = false
        }
        return TripExportRequest.Metrics(
            duration: duration, distance: distance, averageSpeed: averageSpeed,
            topSpeed: topSpeed, hasSpeed: hasSpeed
        )
    }

    var body: some View {
        let metrics = exportMetrics
        VStack(spacing: Spacing.s12) {
            RecordedRouteCard(
                session: session, viewModel: route, distance: distance, showsRoute: $showsRoute,
                bookmarks: bookmarks, onBookmark: onBookmark,
                onPlayFromPlace: onPlayFromPlace, playViewTitle: playViewTitle
            )

            DrivenDistanceCard(session: session, value: distance, plan: route.plan)

            HStack(spacing: Spacing.s10) {
                SessionSummaryMetricCard(title: "Duration", value: duration, size: .regular)
                SessionSummaryMetricCard(title: "Average", value: session.recordingMode == .noMedia ? metrics.averageSpeed : averageSpeed, size: .regular)
                SessionSummaryMetricCard(title: "Top speed", value: session.recordingMode == .noMedia ? metrics.topSpeed : topSpeed, size: .regular)
            }

            HStack(spacing: Spacing.s10) {
                SessionSummaryMetricCard(title: "Location points", value: locationPoints, size: .regular)
                if let fileSize {
                    SessionSummaryMetricCard(title: "File size", value: fileSize, size: .regular)
                }
            }

            if let plan = route.plan, !plan.stops.isEmpty {
                TripStopReview(plan: plan, visits: route.stopVisits, tripStart: session.startTime, tripEnd: session.endTime)
            }

            DriveReviewNotices(session: session, plan: route.plan)

            if session.recordingMode == .noMedia, session.endTime != nil,
               let onShare, case .loaded(let recorded) = route.route {
                TripExportMenu(session: session, metrics: metrics, hasRoute: recorded != nil, onShare: onShare)
            }

            if let speedChartData {
                SpeedChartCard(data: speedChartData)
            }
        }
    }
}
