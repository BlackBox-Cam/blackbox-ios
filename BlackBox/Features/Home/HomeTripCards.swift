import SwiftUI

struct HomePlanLink: View {
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Spacing.s14) {
                Image(systemName: Icon.route.systemName)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 40, height: 40)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.sm))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.s4) {
                    Text("Plan a trip").textStyle(.bodyStrong).foregroundStyle(Palette.ink)
                    Text("Pick a start and end. BlackBox can start and stop for you.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: Icon.chevronRight.systemName)
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .cardStyle()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct HomeArmedTripCard: View {
    let plan: PlannedTrip
    let isSaving: Bool
    let onStart: () -> Void
    let onEdit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            HStack {
                Text(plan.automatic == true ? "Trip armed" : "Trip ready")
                    .textStyle(.label)
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, Spacing.s10)
                    .padding(.vertical, Spacing.s6)
                    .background(Palette.accentSoft, in: .capsule)
                Spacer()
                if let route = plan.route {
                    Text("\(DisplayFormatting.distance(route.distanceMetres)) planned")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
            }

            VStack(alignment: .leading, spacing: Spacing.s4) {
                Text("\(plan.start.name) → \(plan.end.name)")
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                Text(plan.automatic == true
                     ? "BlackBox will look for your start and arrival."
                     : "Start this trip when you’re ready.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s8) { actions }
                VStack(spacing: Spacing.s8) { actions }
            }
            .disabled(isSaving)
        }
        .cardStyle()
        .overlay {
            RoundedRectangle(cornerRadius: Radius.xl)
                .strokeBorder(Palette.accent, lineWidth: 2)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Start now", action: onStart).buttonStyle(.blackBox(.primary))
        Button("Edit", action: onEdit).buttonStyle(.blackBox(.secondary))
        Button("Cancel", role: .destructive, action: onCancel).buttonStyle(.blackBox(.secondary))
    }
}

struct HomeRunningTripCard: View {
    let tracking: TrackingTripController
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s14) {
            HStack {
                Text("TRIP \(tracking.formattedDuration)")
                    .textStyle(.label)
                    .foregroundStyle(Palette.record)
                    .padding(.horizontal, Spacing.s10)
                    .padding(.vertical, Spacing.s6)
                    .background(Palette.recordSoft, in: .capsule)
                Spacer()
                Text("No camera or mic").textStyle(.caption).foregroundStyle(Palette.inkMuted)
            }
            Text("Trip in progress").textStyle(.headline).foregroundStyle(Palette.ink)
            HStack(spacing: Spacing.s8) {
                SessionSummaryMetricCard(title: "Speed", value: tracking.formattedSpeed)
                SessionSummaryMetricCard(title: "Driven", value: tracking.formattedDistance)
            }
            Button("Open trip", action: onOpen).buttonStyle(.blackBox(.primary))
        }
        .cardStyle(.hero)
    }
}
