import SwiftUI

/// The trip screen's itinerary card for a planned trip with stops. Driving: the next stop, how
/// far it is and what comes after. Near a stop: "I've arrived" (within 1 km) and Skip stop. At a
/// stop: how long you've stopped, with Resume trip and Skip next. After the last stop: where the
/// trip ends and how far is left.
struct TripStopControls: View {
    let tracker: TripStopTracker
    /// nil on a trip without a plan, which has no end to head for.
    let end: PlannedTrip.Endpoint?
    let stopsAutomatically: Bool
    let remainingMetres: Double?

    /// Within this distance of the next stop the card offers the check-in.
    private static let arrivalOfferMetres: Double = 2_000
    private static let checkInMetres: Double = 1_000

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: Spacing.s10) {
                if let visit = tracker.activeVisit, let stop = tracker.activeStop {
                    atStop(stop, visit: visit, now: context.date)
                } else if let stop = tracker.nextStop {
                    heading(to: stop, now: context.date)
                } else if let end {
                    headingToEnd(end)
                }
                if tracker.saveFailed {
                    Text("Couldn’t save the stop. BlackBox will try again.")
                        .textStyle(.label)
                        .foregroundStyle(Palette.warning)
                }
            }
            .padding(.horizontal, Spacing.s14)
            .padding(.vertical, Spacing.s12)
            .background(Palette.hud, in: .rect(cornerRadius: Radius.lg))
            .overlay {
                if tracker.activeVisit != nil {
                    RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(Palette.accent, lineWidth: 2)
                }
            }
        }
    }

    // MARK: States

    private func atStop(_ stop: PlannedTrip.Stop, visit: TripStopVisit, now: Date) -> some View {
        let number = index(of: stop) + 1
        let stopped = max(0, (visit.dwellEnd ?? now).timeIntervalSince(visit.arrivalTime))
        return VStack(alignment: .leading, spacing: Spacing.s10) {
            header(
                badge: badge(number: number, fill: Palette.accent, text: Palette.onAccent),
                kicker: "At stop \(number) · stopped for",
                place: stop.endpoint.name,
                metric: Duration.seconds(stopped).formatted(.time(pattern: stopped >= 3600 ? .hourMinuteSecond : .minuteSecond)),
                unit: nil
            )
            Text("Arrived \(DisplayFormatting.timeOfDay(visit.arrivalTime)). GPS keeps tracking. Leaving? Tap Resume, or just drive: BlackBox notes when you’ve left.")
                .textStyle(.label)
                .foregroundStyle(Palette.onHudMuted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.s8) {
                hudButton("Resume trip", primary: true) { Task { await tracker.resume() } }
                if tracker.nextStop != nil {
                    hudButton("Skip next", primary: false) { Task { await tracker.skipNextStop() } }
                        .disabled(!tracker.canSkip)
                }
            }
        }
    }

    private func heading(to stop: PlannedTrip.Stop, now: Date) -> some View {
        let number = index(of: stop) + 1
        let distance = tracker.distanceToNextStop
        let canCheckIn = tracker.availableStops(at: now).contains { $0.id == stop.id }
        let isNear = distance.map { $0 <= Self.arrivalOfferMetres } ?? false
        let parts = distance.map(DisplayFormatting.distanceParts)
        var kicker = "Next stop · \(number) of \(tracker.stops.count)"
        if isNear, let distance, distance <= Self.checkInMetres {
            kicker = "Stop \(number) of \(tracker.stops.count) · \(DisplayFormatting.distance(distance)) away"
        }
        return VStack(alignment: .leading, spacing: Spacing.s10) {
            header(
                badge: badge(number: number, fill: Palette.part2, text: Palette.surface),
                kicker: kicker,
                place: stop.endpoint.name,
                metric: parts?.value,
                unit: parts?.unit
            )
            if isNear {
                HStack(spacing: Spacing.s8) {
                    hudButton("I’ve arrived", primary: true) { Task { await tracker.arrive(id: stop.id) } }
                        .disabled(!canCheckIn)
                        .opacity(canCheckIn ? 1 : 0.45)
                    hudButton("Skip stop", primary: false) { Task { await tracker.skipNextStop() } }
                        .disabled(!tracker.canSkip)
                }
                if !canCheckIn {
                    Text(distance.map { $0 <= Self.checkInMetres } == true
                        ? "Waiting for a steady GPS fix to check in."
                        : "You can check in when you’re within 1 km of the stop.")
                        .textStyle(.label)
                        .foregroundStyle(Palette.onHudMuted)
                }
            } else {
                Text(thenLine(after: stop))
                    .textStyle(.label)
                    .foregroundStyle(Palette.onHudMuted)
                    .lineLimit(2)
            }
        }
    }

    private func headingToEnd(_ end: PlannedTrip.Endpoint) -> some View {
        let parts = remainingMetres.map(DisplayFormatting.distanceParts)
        return header(
            badge: AnyView(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Palette.onHud)
                    .frame(width: 36, height: 36)
                    .overlay {
                        Image(systemName: Icon.destination.systemName)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Palette.hud)
                    }
            ),
            kicker: stopsAutomatically ? "Last leg · stops on arrival" : "Last leg · you stop this trip",
            place: end.name,
            metric: parts?.value,
            unit: parts.map { "\($0.unit) left" }
        )
    }

    // MARK: Pieces

    private func header(badge: AnyView, kicker: String, place: String, metric: String?, unit: String?) -> some View {
        HStack(spacing: Spacing.s12) {
            badge
            VStack(alignment: .leading, spacing: 1) {
                Text(kicker)
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.onHudMuted)
                    .lineLimit(1)
                Text(place)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.onHud)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let metric {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s4) {
                    Text(metric)
                        .font(.custom(FontName.numericSemiBold, size: 22, relativeTo: .title2).monospacedDigit())
                        .foregroundStyle(Palette.onHud)
                    if let unit {
                        Text(unit)
                            .textStyle(.caption, weight: .medium)
                            .foregroundStyle(Palette.onHudMuted)
                    }
                }
                .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func badge(number: Int, fill: Color, text: Color) -> AnyView {
        AnyView(
            Text("\(number)")
                .font(.custom(FontName.numericSemiBold, size: 15, relativeTo: .body))
                .foregroundStyle(text)
                .frame(width: 36, height: 36)
                .background(fill, in: .circle)
        )
    }

    private func hudButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .textStyle(.button)
                .foregroundStyle(primary ? Palette.onAccent : Palette.onHud)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(primary ? Palette.accent : Palette.onHud.opacity(0.14), in: .rect(cornerRadius: 14))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func index(of stop: PlannedTrip.Stop) -> Int {
        tracker.stops.firstIndex { $0.id == stop.id } ?? 0
    }

    /// "Then Accra Mall, then East Legon · stops on arrival".
    private func thenLine(after stop: PlannedTrip.Stop) -> String {
        let later = tracker.stops.drop { $0.id != stop.id }.dropFirst()
            .filter { tracker.visit(for: $0) == nil }
            .map(\.endpoint.name)
        guard let end else {
            return later.isEmpty ? "Your last stop · you stop the trip" : "Then \(later.joined(separator: ", then "))"
        }
        let names = (later + [end.name]).joined(separator: ", then ")
        return "Then \(names) · \(stopsAutomatically ? "stops on arrival" : "you stop the trip")"
    }
}
