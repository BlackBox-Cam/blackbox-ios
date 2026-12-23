import SwiftUI

/// The cards Summary and Drive Detail share, Phase 1 and Phase 2 merged. Video: the route,
/// distance driven, Duration / Average / Top speed, Location points and File size (Phase 1's
/// recording details), notices, and the speed chart last. Trip Only follows the Trip saved
/// design: route with capture pins, Captures, Stops, then the stats.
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
    /// Trip Only: captures pinned on the route map, and the chosen one.
    var captures: [TripAttachment] = []
    var selectedCaptureID: UUID?
    /// Trip Only: the Captures card, shown under the route as on the Trip saved design.
    var capturesCard: AnyView?
    /// Off on Trip saved, which puts Share trip with the page's buttons. Video drives show it in
    /// the cards, as a secondary button above the speed chart.
    var showsTripExport = true

    private var exportMetrics: TripExportRequest.Metrics {
        Self.exportMetrics(route: route, duration: duration, distance: distance, averageSpeed: averageSpeed, topSpeed: topSpeed)
    }

    static func exportMetrics(
        route: RecordedRouteViewModel, duration: String, distance: String, averageSpeed: String, topSpeed: String
    ) -> TripExportRequest.Metrics {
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
        if session.recordingMode == .noMedia {
            tripCards
        } else {
            videoCards
        }
    }

    /// Trip saved: the route with capture pins, Captures, Stops, then Distance, Duration and
    /// Top speed; Average and location points sit below as smaller details.
    private var tripCards: some View {
        let metrics = exportMetrics
        return VStack(spacing: Spacing.s12) {
            RecordedRouteCard(
                session: session, viewModel: route, distance: distance, showsRoute: $showsRoute,
                captures: captures, selectedCaptureID: selectedCaptureID
            )

            if let capturesCard {
                capturesCard
            }

            if !route.reviewStops.isEmpty {
                TripStopReview(
                    plan: route.plan, stops: route.reviewStops, addedStops: route.addedStops,
                    visits: route.stopVisits, tripStart: session.startTime, tripEnd: session.endTime
                )
            }

            HStack(spacing: Spacing.s10) {
                SessionSummaryMetricCard(title: "Distance", value: distance, size: .regular)
                SessionSummaryMetricCard(title: "Duration", value: duration, size: .regular)
                SessionSummaryMetricCard(title: "Top speed", value: metrics.topSpeed, size: .regular)
            }

            HStack(spacing: Spacing.s10) {
                SessionSummaryMetricCard(title: "Average", value: metrics.averageSpeed, size: .regular)
                SessionSummaryMetricCard(title: "Location points", value: locationPoints, size: .regular)
            }

            DriveReviewNotices(session: session, plan: route.plan)

            if showsTripExport, session.endTime != nil, case .loaded(let recorded) = route.route {
                TripExportMenu(session: session, metrics: metrics, route: recorded)
            }

            if let speedChartData {
                SpeedChartCard(data: speedChartData)
            }
        }
    }

    private var videoCards: some View {
        VStack(spacing: Spacing.s12) {
            RecordedRouteCard(
                session: session, viewModel: route, distance: distance, showsRoute: $showsRoute,
                bookmarks: bookmarks, onBookmark: onBookmark,
                onPlayFromPlace: onPlayFromPlace, playViewTitle: playViewTitle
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

            if !route.reviewStops.isEmpty {
                TripStopReview(
                    plan: route.plan, stops: route.reviewStops, addedStops: route.addedStops,
                    visits: route.stopVisits, tripStart: session.startTime, tripEnd: session.endTime
                )
            }

            DriveReviewNotices(session: session, plan: route.plan)

            if showsTripExport, session.endTime != nil, case .loaded(let recorded) = route.route {
                TripExportMenu(session: session, metrics: exportMetrics, route: recorded, isPrimary: false)
            }

            if let speedChartData {
                SpeedChartCard(data: speedChartData)
            }
        }
    }
}
