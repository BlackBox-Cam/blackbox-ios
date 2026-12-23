import SwiftUI

/// "Plan a trip": opens the planner when no plan is armed and no trip is running.
struct HomePlanLink: View {
    /// "Plan another trip" once a trip is armed or scheduled.
    var isAnother = false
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
                    Text(isAnother ? "Plan another trip" : "Plan a trip").textStyle(.bodyStrong).foregroundStyle(Palette.ink)
                    Text("Start, stops and end, or a saved route")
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
                     ? "Starts as you drive off from \(plan.start.name) and stops when you arrive. If the app is in the background, it records the trip without video."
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

/// The next scheduled trip on Home: Scheduled, Checking your location (it's time, waiting for a
/// fix at the saved start) or Missed start. A 2pt ring in the state's colour marks it.
struct HomeScheduledTripCard: View {
    enum Phase: Equatable {
        case waiting
        case checking
        case missed(TripSchedule.Status)
    }

    let schedule: TripSchedule
    let now: Date
    let canStart: Bool
    let onStart: () -> Void
    let onEdit: () -> Void
    let onCancel: () -> Void

    static func phase(of schedule: TripSchedule, at now: Date) -> Phase {
        switch schedule.status {
        case .waitingForArrival, .conflict: .missed(schedule.status)
        case .starting: .checking
        case .scheduled, .started: now.timeIntervalSince(schedule.scheduledAt) >= 0 ? .checking : .waiting
        }
    }

    private var phase: Phase { Self.phase(of: schedule, at: now) }
    private var isWaiting: Bool { phase == .waiting }
    private var ring: Color { isWaiting ? Palette.accent : Palette.warning }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            HStack(spacing: Spacing.s8) {
                InfoChip(text: chipText, icon: .calendar, tone: isWaiting ? .positive : .warning)
                Spacer(minLength: 0)
                Text(Self.when(schedule, now: now))
                    .textStyle(.numericLabel)
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(Self.title(for: schedule.plan))
                    .font(.custom(FontName.sansBold, size: 16, relativeTo: .callout))
                    .foregroundStyle(Palette.ink)
                Text(message)
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ProportionalRow(weights: [1.4, 1, 1], spacing: Spacing.s8) {
                cardButton("Start now", isPrimary: true, action: onStart)
                    .disabled(!canStart)
                cardButton(isMissed ? "Reschedule" : "Edit", action: onEdit)
                cardButton("Cancel", action: onCancel)
                    .accessibilityLabel("Cancel scheduled trip")
            }
        }
        .padding(.vertical, Spacing.s14)
        .padding(.horizontal, Spacing.s16)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.xl)
                .strokeBorder(ring, lineWidth: 2)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scheduled trip")
    }

    private var isMissed: Bool {
        if case .missed = phase { return true }
        return false
    }

    private var chipText: String {
        switch phase {
        case .waiting: "Scheduled"
        case .checking: "Checking your location"
        case .missed: "Missed start"
        }
    }

    private var time: String {
        schedule.scheduledAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: schedule.displayTimeZone))
    }

    private var message: String {
        switch phase {
        case .waiting:
            let start = "Starts at \(time) if you’re still near your saved start."
            return schedule.plan.requestedMode == .video
                ? start + " If your phone is locked then, it records the trip without video."
                : start
        case .checking:
            return "It’s time. BlackBox starts recording once it confirms you’re near your saved start. Nothing is recording yet."
        case .missed(.conflict):
            return "Another trip was active at \(time), so nothing new was recorded. Start now once it ends, or pick a new time."
        case .missed:
            return "Nothing was recorded yet. BlackBox starts once it confirms you’re near your saved start. Start now, or pick a new time."
        }
    }

    /// "Osu → 2 stops → East Legon", or "Osu → East Legon" without stops.
    static func title(for plan: PlannedTrip) -> String {
        switch plan.stops.count {
        case 0: "\(plan.start.name) → \(plan.end.name)"
        case 1: "\(plan.start.name) → 1 stop → \(plan.end.name)"
        default: "\(plan.start.name) → \(plan.stops.count) stops → \(plan.end.name)"
        }
    }

    /// "Tomorrow 07:30 GMT", in the time zone the schedule was made in.
    static func when(_ schedule: TripSchedule, now: Date) -> String {
        let zone = schedule.displayTimeZone
        var calendar = Calendar.current
        calendar.timeZone = zone
        let time = schedule.scheduledAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
        let day: String
        if calendar.isDate(schedule.scheduledAt, inSameDayAs: now) {
            day = String(localized: "Today")
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
                  calendar.isDate(schedule.scheduledAt, inSameDayAs: tomorrow) {
            day = String(localized: "Tomorrow")
        } else {
            day = schedule.scheduledAt.formatted(
                Date.FormatStyle(timeZone: zone).weekday(.abbreviated).day().month(.abbreviated)
            )
        }
        let abbreviation = zone.abbreviation(for: schedule.scheduledAt) ?? zone.identifier
        return "\(day) \(time) \(abbreviation)"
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
