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

/// "Distance driven": the measured distance, a coverage badge when GPS fell short, what the
/// figure is based on, and the plan it followed.
struct DrivenDistanceCard: View {
    let session: Session
    let value: String
    let plan: PlannedTrip?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            HStack(alignment: .top, spacing: Spacing.s10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Distance driven")
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                    Text(value)
                        .font(.custom(FontName.numericSemiBold, size: 28, relativeTo: .title).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                }
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .textStyle(.label)
                        .foregroundStyle(Palette.warning)
                        .padding(.vertical, 5)
                        .padding(.horizontal, Spacing.s10)
                        .background(Palette.warningSoft, in: .capsule)
                        .padding(.top, 2)
                }
            }

            if let note {
                Text(note)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let plan {
                Rectangle().fill(Palette.line).frame(height: 1)
                HStack(spacing: Spacing.s10) {
                    Image(systemName: Icon.route.systemName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.part2)
                        .accessibilityHidden(true)
                    if let route = plan.route {
                        Text("Planned \(Text(DisplayFormatting.distance(route.distanceMetres)).font(.custom(FontName.numericSemiBold, size: 13, relativeTo: .footnote)).foregroundStyle(Palette.ink)) · \(plan.start.name) → \(plan.end.name)")
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    } else {
                        Text("Planned · \(plan.start.name) → \(plan.end.name)")
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
            }
        }
        .padding(.vertical, Spacing.s14)
        .padding(.horizontal, Spacing.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var badge: String? {
        switch session.distanceCoverage {
        case .partial: "Partial coverage"
        case .unavailable: "Too few GPS points"
        default: nil
        }
    }

    private var note: String? {
        switch session.distanceCoverage {
        case .partial: "Some GPS gaps weren’t measured. The rest is measured from your GPS trace."
        case .unavailable: "There wasn’t enough GPS signal to measure this drive."
        case .available: "Measured from your GPS trace."
        case nil: nil
        }
    }
}

/// Things worth knowing about how a drive was recorded: frames saved without the overlay, and
/// a planned trip's automatic start and arrival stop.
struct DriveReviewNotices: View {
    let session: Session
    var plan: PlannedTrip?

    var body: some View {
        if session.videoOverlayIncomplete == true {
            HStack(alignment: .top, spacing: Spacing.s10) {
                Image(systemName: Icon.warning.systemName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.warning)
                    .accessibilityHidden(true)
                Text("\(Text("Some frames have no overlay.").fontWeight(.semibold).foregroundStyle(Palette.ink)) Parts of this video were saved without the time, speed and location. The footage is complete.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, Spacing.s14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: 16))
            .accessibilityElement(children: .combine)
        }

        if startedAutomatically || stoppedOnArrival {
            VStack(alignment: .leading, spacing: Spacing.s8) {
                if startedAutomatically {
                    event("Started automatically", time: session.startTime, place: plan.map { "near \($0.start.name)" }) {
                        Circle().fill(Palette.accent)
                    }
                }
                if stoppedOnArrival {
                    event("Stopped on arrival", time: session.endTime, place: plan.map { "at \($0.end.name)" }) {
                        RoundedRectangle(cornerRadius: 3).fill(Palette.ink)
                    }
                }
            }
            .padding(.vertical, Spacing.s12)
            .padding(.horizontal, Spacing.s14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: 16))
        }
    }

    private var startedAutomatically: Bool { session.startReason == .automatic }
    private var stoppedOnArrival: Bool { session.stopReason == .arrival }

    /// "Started automatically 07:42 near Osu"
    private func event<Marker: View>(_ title: String, time: Date?, place: String?, @ViewBuilder marker: () -> Marker) -> some View {
        let detail = [time.map { DisplayFormatting.timeOfDay($0) }, place].compactMap { $0 }.joined(separator: " ")
        return HStack(spacing: Spacing.s10) {
            marker()
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text("\(Text(title).fontWeight(.semibold).foregroundStyle(Palette.ink)) \(detail)")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}
