import SwiftUI

/// "Plan a trip": opens the planner when no plan is armed and no trip is running.
struct HomePlanLink: View {
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Spacing.s14) {
                Image(systemName: Icon.route.systemName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 40, height: 40)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan a trip").textStyle(.bodyStrong).foregroundStyle(Palette.ink)
                    Text("Pick a start and end. BlackBox starts and stops for you.")
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: Icon.chevronRight.systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Spacing.s14)
            .padding(.horizontal, Spacing.s16)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
            .contentShape(.rect(cornerRadius: Radius.xl))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// An armed or saved plan: "Trip armed" starts and stops by itself; "Trip planned" waits for Start now.
struct HomeArmedTripCard: View {
    let plan: PlannedTrip
    let isSaving: Bool
    let onStart: () -> Void
    let onEdit: () -> Void
    let onCancel: () -> Void

    private var isAutomatic: Bool { plan.automatic == true }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            HStack {
                HomeStatusChip(
                    text: isAutomatic ? "Trip armed" : "Trip planned",
                    foreground: Palette.accent,
                    background: Palette.accentSoft
                )
                Spacer()
                if let route = plan.route {
                    Text("\(DisplayFormatting.distance(route.distanceMetres)) planned")
                        .textStyle(.numericLabel)
                        .foregroundStyle(Palette.inkMuted)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(plan.start.name) → \(plan.end.name)")
                    .textStyle(.button)
                    .foregroundStyle(Palette.ink)
                Text(isAutomatic
                     ? "Starts when you get near \(plan.start.name) and stops when you arrive. If the app is in the background, it records the trip without video."
                     : "Starts when you tap Start now. It won’t start or stop by itself.")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Start now takes 1.4 shares of the row, Edit and Cancel one each, as the design weights them.
            ProportionalRow(weights: [1.4, 1, 1], spacing: Spacing.s8) {
                cardButton("Start now", isPrimary: true, action: onStart)
                cardButton("Edit", action: onEdit)
                cardButton("Cancel", action: onCancel)
                    .accessibilityLabel("Cancel plan")
            }
            .disabled(isSaving)
        }
        .padding(.vertical, Spacing.s14)
        .padding(.horizontal, Spacing.s16)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.xl)
                .strokeBorder(Palette.accent, lineWidth: 2)
                .allowsHitTesting(false)
        }
    }

    private func cardButton(_ title: LocalizedStringKey, isPrimary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .textStyle(.bodyStrong, weight: isPrimary ? .bold : .semibold)
                .foregroundStyle(isPrimary ? Palette.onAccent : Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: Metrics.touch)
                .background(isPrimary ? Palette.accent : Palette.surfaceControl, in: .rect(cornerRadius: Radius.md))
                .contentShape(.rect(cornerRadius: Radius.md))
        }
        .buttonStyle(.plain)
    }
}

/// A trip-only recording in progress: its timer, live figures, and a way back to it.
struct HomeRunningTripCard: View {
    let tracking: TrackingTripController
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s14) {
            HStack {
                HomeStatusChip(
                    text: "TRIP \(tracking.formattedDuration)",
                    foreground: Palette.record,
                    background: Palette.recordSoft,
                    isBold: true
                )
                Spacer()
                Text("No camera or mic")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Trip in progress")
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)
                Text("Recording your route, speed and distance. Finish this trip before you start a video recording.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: Spacing.s8) {
                TripFigureTile(label: "Speed", value: tracking.speedValue ?? "—", unit: tracking.speedUnitLabel)
                TripFigureTile(label: "Driven", metres: tracking.drivenMetres)
                if let left = tracking.remainingMetres {
                    TripFigureTile(label: "Left", metres: left)
                }
            }

            Button("Open trip", action: onOpen)
                .buttonStyle(.blackBox(.primary, compact: true))
        }
        .padding(.top, 18)
        .padding(.horizontal, Spacing.s20)
        .padding(.bottom, Spacing.s20)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xxl))
    }
}

/// Lays its children out in one row, widths in proportion to `weights`, all at the tallest height.
private struct ProportionalRow: Layout {
    let weights: [CGFloat]
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let widths = columnWidths(total: width, count: subviews.count)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, columnWidths(total: bounds.width, count: subviews.count)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func columnWidths(total: CGFloat, count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        let shares = (0..<count).map { $0 < weights.count ? weights[$0] : 1 }
        let available = max(0, total - spacing * CGFloat(count - 1))
        let sum = shares.reduce(0, +)
        return shares.map { available * $0 / sum }
    }
}

/// A small status capsule with a leading dot: "Trip armed", "TRIP 00:18:42".
private struct HomeStatusChip: View {
    let text: String
    let foreground: Color
    let background: Color
    var isBold = true

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(foreground)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(text)
                .textStyle(.label, weight: isBold ? .bold : .semibold)
                .monospacedDigit()
        }
        .foregroundStyle(foreground)
        .padding(.vertical, Spacing.s6)
        .padding(.horizontal, 11)
        .background(background, in: .capsule)
    }
}

/// One live figure on the running-trip card: "Speed 58 km/h" on `surface`.
private struct TripFigureTile: View {
    let label: String
    let value: String
    let unit: String?

    init(label: String, value: String, unit: String?) {
        self.label = label
        self.value = value
        self.unit = unit
    }

    /// A distance, split into number and unit; "—" while unmeasured.
    init(label: String, metres: Double?) {
        self.label = label
        if let metres {
            let parts = DisplayFormatting.distanceParts(metres)
            value = parts.value
            unit = parts.unit
        } else {
            value = "—"
            unit = nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .textStyle(.tabLabel, weight: .medium)
                .foregroundStyle(Palette.inkMuted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.custom(FontName.numericSemiBold, size: 19, relativeTo: .headline).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                if let unit {
                    Text(unit)
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.s10)
        .padding(.horizontal, Spacing.s12)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }
}
