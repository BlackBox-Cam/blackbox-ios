import SwiftUI

struct DriveReviewHeader: View {
    let session: Session
    var isSummary = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            StatusChip(text: session.recordingMode == .video ? "Video drive" : "Trip only")
            ScreenHeader(
                title: title,
                subtitle: DisplayFormatting.driveTimeRange(start: session.startTime, end: session.endTime)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: String {
        if isSummary { return session.recordingMode == .video ? "Drive saved" : "Trip saved" }
        return session.recordingMode == .video ? "Drive details" : "Trip details"
    }
}

struct DrivenDistanceCard: View {
    let session: Session
    let value: String
    let plan: PlannedTrip?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            Text("Distance driven").textStyle(.bodyStrong).foregroundStyle(Palette.inkMuted)
            Text(value).textStyle(.statLarge).foregroundStyle(Palette.ink)
            switch session.distanceCoverage {
            case .partial:
                Text("Partial coverage · GPS gaps are excluded.")
                    .textStyle(.caption).foregroundStyle(Palette.warning)
            case .unavailable:
                Text("There weren’t enough GPS points to measure this drive.")
                    .textStyle(.caption).foregroundStyle(Palette.inkMuted)
            case .available:
                Text("Measured from your GPS trace.")
                    .textStyle(.caption).foregroundStyle(Palette.inkMuted)
            case nil:
                EmptyView()
            }
            if let plan {
                Divider().overlay(Palette.line)
                Label {
                    VStack(alignment: .leading, spacing: Spacing.s4) {
                        if let route = plan.route {
                            Text("Planned \(DisplayFormatting.distance(route.distanceMetres))")
                                .textStyle(.bodyStrong)
                        }
                        Text("\(plan.start.name) → \(plan.end.name)")
                            .textStyle(.caption)
                    }
                } icon: {
                    Image(systemName: Icon.route.systemName)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Palette.inkMuted)
            }
        }
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

struct DriveReviewNotices: View {
    let session: Session

    var body: some View {
        if session.videoOverlayIncomplete == true {
            NoticeBanner(
                icon: .warning,
                title: "Some frames have no overlay",
                message: "Parts of the footage were saved without the recording overlay."
            )
        }

        if session.startReason == .automatic, let stopReason = session.stopReason, stopReason == .arrival {
            VStack(alignment: .leading, spacing: Spacing.s10) {
                transition("Started automatically", time: session.startTime, icon: .play)
                transition("Stopped on arrival", time: session.endTime, icon: .check)
            }
            .cardStyle()
        } else if session.startReason == .automatic {
            transition("Started automatically", time: session.startTime, icon: .play)
                .cardStyle()
        } else if session.stopReason == .arrival {
            transition("Stopped on arrival", time: session.endTime, icon: .check)
                .cardStyle()
        }
    }

    private func transition(_ title: String, time: Date?, icon: Icon) -> some View {
        LabeledContent {
            if let time { Text(DisplayFormatting.timeOfDay(time)).textStyle(.numericLabel) }
        } label: {
            Label(title, systemImage: icon.systemName).textStyle(.bodyStrong)
        }
        .foregroundStyle(Palette.ink)
    }
}
