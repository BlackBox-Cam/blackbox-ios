import SwiftUI

struct TripScheduleTimeView: View {
    let onConfirm: (Date, TimeZone) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    private let timeZone: TimeZone

    init(existing: TripSchedule?, onConfirm: @escaping (Date, TimeZone) -> Void) {
        let defaultDate = Date.now.addingTimeInterval(15 * 60)
        _date = State(initialValue: existing.flatMap { $0.scheduledAt > .now ? $0.scheduledAt : nil } ?? defaultDate)
        timeZone = existing?.displayTimeZone ?? .current
        self.onConfirm = onConfirm
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Start time", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .environment(\.timeZone, timeZone)
                LabeledContent("Time zone", value: timeZone.identifier)
            }
            .navigationTitle("Schedule start")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") { onConfirm(date, timeZone) }
                        .disabled(date <= .now)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
