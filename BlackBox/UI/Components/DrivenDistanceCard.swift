import SwiftUI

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

    private var badge: String? { Self.badge(for: session) }

    /// "Partial coverage" or "Too few GPS points"; also shown on the full route screen.
    static func badge(for session: Session) -> String? {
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
