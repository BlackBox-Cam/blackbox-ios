import SwiftUI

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
