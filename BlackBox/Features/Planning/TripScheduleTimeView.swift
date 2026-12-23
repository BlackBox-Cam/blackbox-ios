import SwiftUI

/// "Schedule start": a day (Today, Tomorrow, the day after, or Other…), a time, where the trip
/// starts from, and what happens at that time. Schedule for 07:30 confirms it.
struct TripScheduleTimeView: View {
    let startName: String
    let recordsVideo: Bool
    let onConfirm: (Date, TimeZone) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var choosesOtherDay = false
    private let timeZone: TimeZone

    private enum Day: Hashable {
        case offset(Int)
        case other
    }

    init(existing: TripSchedule?, startName: String, recordsVideo: Bool, onConfirm: @escaping (Date, TimeZone) -> Void) {
        let defaultDate = Self.wholeMinute(Date.now.addingTimeInterval(15 * 60))
        _date = State(initialValue: existing.flatMap { $0.scheduledAt > .now ? $0.scheduledAt : nil } ?? defaultDate)
        timeZone = existing?.displayTimeZone ?? .current
        self.startName = startName
        self.recordsVideo = recordsVideo
        self.onConfirm = onConfirm
    }

    /// `date` with its seconds dropped. Every time zone offset in use is a whole number of
    /// minutes, so this is the start of the minute wherever the trip is.
    static func wholeMinute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return calendar
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s12) {
                HStack {
                    Text("Schedule start")
                        .font(.custom(FontName.sansBold, size: 22, relativeTo: .title2))
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: Icon.close.systemName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: Metrics.touch, height: Metrics.touch)
                            .background(Palette.surfaceControl, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                ChoiceSegmentedControl(
                    accessibilityLabel: "Day",
                    options: [Day.offset(0), .offset(1), .offset(2), .other],
                    selection: daySelection,
                    title: dayTitle
                )

                if choosesOtherDay {
                    DatePicker("Day", selection: $date, in: Date.now..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.timeZone, timeZone)
                        .tint(Palette.accent)
                }

                DatePicker("Start time", selection: $date, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.timeZone, timeZone)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .clipped()

                Text("\(date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.wide).day().month(.wide))) · \(zoneName)")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)

                HStack(spacing: Spacing.s12) {
                    Image(systemName: Icon.gps.systemName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Starts from \(startName)")
                            .textStyle(.body, weight: .semibold)
                            .foregroundStyle(Palette.ink)
                        Text("The start of this plan")
                            .textStyle(.label)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                .padding(.horizontal, Spacing.s14)
                .padding(.vertical, Spacing.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: Spacing.s6) {
                    note(Icon.gps, "At \(time), BlackBox checks you’re near \(startName), then starts recording.")
                    note(Icon.history, "If you aren’t there yet, it waits and starts when you arrive.")
                    if recordsVideo {
                        note(Icon.cameraOff, "If your phone is locked then, it records the trip without video.")
                    }
                    note(Icon.info, "You’ll get a reminder 10 minutes before. iOS can start the trip a few minutes late.")
                }

                // The pickers keep the seconds of when the sheet opened; a trip set for 07:30
                // should start at 07:30:00, not 07:30:52.
                Button("Schedule for \(time)") { onConfirm(Self.wholeMinute(date), timeZone) }
                    .buttonStyle(.blackBox(.primary))
                    .disabled(date.timeIntervalSinceNow <= 0)
                    .padding(.top, Spacing.s4)
                if date.timeIntervalSinceNow <= 0 {
                    Text("Choose a time later than now.")
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s20)
            .padding(.bottom, Spacing.s16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.surface)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.xxl)
        .presentationBackground(Palette.surface)
    }

    private func note(_ icon: Icon, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s8) {
            Image(systemName: icon.systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textStyle(.caption)
        .foregroundStyle(Palette.inkMuted)
    }

    private var time: String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
    }

    private var zoneName: String {
        timeZone.localizedName(for: .shortGeneric, locale: .current) ?? timeZone.identifier
    }

    /// Picking a day keeps the chosen time of day.
    private var daySelection: Binding<Day> {
        Binding(
            get: {
                if choosesOtherDay { return .other }
                let today = calendar.startOfDay(for: .now)
                let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
                return (0...2).contains(days) ? .offset(days) : .other
            },
            set: { day in
                switch day {
                case .other:
                    choosesOtherDay = true
                case .offset(let days):
                    choosesOtherDay = false
                    let today = calendar.startOfDay(for: .now)
                    let time = calendar.dateComponents([.hour, .minute], from: date)
                    if let target = calendar.date(byAdding: .day, value: days, to: today),
                       let moved = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: target) {
                        date = moved
                    }
                }
            }
        )
    }

    private func dayTitle(_ day: Day) -> String {
        switch day {
        case .offset(0): "Today"
        case .offset(1): "Tomorrow"
        case .offset(let days):
            calendar.date(byAdding: .day, value: days, to: .now)?
                .formatted(Date.FormatStyle(timeZone: timeZone).weekday(.abbreviated).day()) ?? "Later"
        case .other: "Other…"
        }
    }
}
