import SwiftUI

/// The width of a card that sits beside the camera inset ("Front camera stopped", "At stop 1").
let recordingHUDCardWidth: CGFloat = 300

/// "Front camera stopped": the other camera is still recording and the gap shows in review.
struct CameraStoppedCard: View {
    let stoppedRole: TripVideoRole
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s10) {
            Image(systemName: Icon.cameraOff.systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.warning)
                .frame(width: 32, height: 32)
                .background(Palette.warningSoft, in: .circle)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(stoppedRole == .front ? "Front camera stopped" : "Rear camera stopped")
                    .textStyle(.body, weight: .bold)
                    .foregroundStyle(Palette.onHud)
                Text("\(stoppedRole == .front ? "Rear" : "Front") is still recording. The gap will show when you review this drive.")
                    .textStyle(.label)
                    .foregroundStyle(Palette.onHudMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDismiss) {
                Image(systemName: Icon.close.systemName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.onHudMuted)
                    .frame(width: 36, height: 36)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.vertical, Spacing.s12)
        .padding(.leading, Spacing.s14)
        .padding(.trailing, Spacing.s8)
        .frame(width: recordingHUDCardWidth)
        .background(Palette.hud, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
    }
}

/// A planned stop over footage. At a stop: the stop's number, "At stop 1 · still recording",
/// its name, the time spent there and Resume trip, ringed in `accent`. Near an unvisited stop:
/// the same card with I've arrived.
struct RecordingStopCard: View {
    let tracker: TripStopTracker

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let visit = tracker.activeVisit, let stop = tracker.activeStop {
                let end = visit.dwellEnd ?? context.date
                card(
                    stop: stop,
                    caption: "At stop \(number(of: stop)) · still recording",
                    timer: max(0, end.timeIntervalSince(visit.arrivalTime)),
                    isAtStop: true,
                    actionTitle: "Resume trip",
                    action: { Task { await tracker.resume() } }
                )
            } else if let stop = tracker.availableStops(at: context.date).first {
                card(
                    stop: stop,
                    caption: "Near stop \(number(of: stop))",
                    timer: nil,
                    isAtStop: false,
                    actionTitle: "I’ve arrived",
                    action: { Task { await tracker.arrive(id: stop.id) } }
                )
            } else if tracker.saveFailed {
                Text("Couldn’t save the stop visit.")
                    .textStyle(.label, weight: .semibold)
                    .foregroundStyle(Palette.onHud)
                    .padding(.vertical, Spacing.s8)
                    .padding(.horizontal, Spacing.s12)
                    .background(Palette.hud, in: .capsule)
            }
        }
    }

    private func number(of stop: PlannedTrip.Stop) -> Int {
        (tracker.stops.firstIndex { $0.id == stop.id } ?? 0) + 1
    }

    private func card(
        stop: PlannedTrip.Stop,
        caption: String,
        timer: TimeInterval?,
        isAtStop: Bool,
        actionTitle: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: Spacing.s10) {
            HStack(spacing: Spacing.s10) {
                Text("\(number(of: stop))")
                    .font(.custom(FontName.numericSemiBold, size: 14, relativeTo: .subheadline))
                    .fontWeight(.bold)
                    .foregroundStyle(isAtStop ? Palette.onAccent : Palette.accent)
                    .frame(width: 32, height: 32)
                    .background(isAtStop ? Palette.accent : Palette.accentSoft, in: .circle)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(caption)
                        .textStyle(.label)
                        .foregroundStyle(Palette.onHudMuted)
                    Text(stop.endpoint.name)
                        .textStyle(.bodyStrong, weight: .bold)
                        .foregroundStyle(Palette.onHud)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let timer {
                    Text(Duration.seconds(timer), format: .time(pattern: timer >= 3600 ? .hourMinuteSecond : .minuteSecond))
                        .font(.custom(FontName.numericSemiBold, size: 22, relativeTo: .title2).monospacedDigit())
                        .foregroundStyle(Palette.onHud)
                        .accessibilityLabel("Time at stop")
                }
            }

            Button(action: action) {
                Text(actionTitle)
                    .textStyle(.body, weight: .bold)
                    .foregroundStyle(Palette.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Palette.accent, in: .rect(cornerRadius: 12))
                    .contentShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .frame(minHeight: Metrics.touch)
        }
        .padding(.vertical, Spacing.s12)
        .padding(.horizontal, Spacing.s14)
        .frame(width: recordingHUDCardWidth)
        .background(Palette.hud, in: .rect(cornerRadius: 18))
        .overlay {
            if isAtStop {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Palette.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isAtStop ? "At stop" : "Near a planned stop")
    }
}

/// "Mark moment": a 48pt `hud` capsule with the moment flag, above the zoom control.
struct MarkMomentButton: View {
    let isMarking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s8) {
                Image(systemName: Icon.moment.systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityHidden(true)
                Text("Mark moment")
                    .textStyle(.body, weight: .bold)
            }
            .foregroundStyle(Palette.onHud)
            .padding(.leading, Spacing.s14)
            .padding(.trailing, 18)
            .frame(height: 48)
            .background(Palette.hud, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(isMarking)
        .accessibilityLabel("Mark this moment")
    }
}

/// The top-centre pill: "Moment marked · 08:36:51" in `accent` after a mark, otherwise the
/// both-cameras hint on `surfaceRaised`.
struct MomentMarkedPill: View {
    let markedAt: Date

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: Icon.moment.systemName)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            Text("Moment marked · \(Text(DisplayFormatting.timeWithSeconds(markedAt)).font(.custom(FontName.numericSemiBold, size: 13, relativeTo: .footnote)))")
        }
        .textStyle(.caption, weight: .semibold)
        .foregroundStyle(Palette.onAccent)
        .padding(.horizontal, Spacing.s12)
        .padding(.vertical, Spacing.s8)
        .background(Palette.accent, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

struct BothCamerasHintPill: View {
    var body: some View {
        Label("Both cameras · tap the small view to swap", systemImage: Icon.swapViews.systemName)
            .textStyle(.label, weight: .medium)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Spacing.s12)
            .padding(.vertical, Spacing.s8)
            .background(Palette.surfaceRaised, in: .capsule)
            .accessibilityHidden(true)
    }
}
