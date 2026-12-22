import SwiftUI

struct TripSchedulesView: View {
    let viewModel: PlannedTripViewModel
    let onStart: (PlannedTrip) -> Void
    let onEdit: (TripSchedule) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pendingCancellation: TripSchedule?

    var body: some View {
        NavigationStack {
            List {
                if let error = viewModel.scheduleError {
                    Text(error)
                    Button("Retry") { Task { await viewModel.loadSchedules() } }
                } else if viewModel.schedules.isEmpty {
                    Text("No scheduled trips").foregroundStyle(.secondary)
                }
                ForEach(viewModel.schedules) { schedule in
                    VStack(alignment: .leading, spacing: Spacing.s4) {
                        Text(schedule.plan.start.name).font(.headline)
                        Text("\(schedule.displayTime) · \(schedule.timeZoneID)")
                        Text(schedule.plan.requestedMode == .video ? "Video" : "Trip only")
                        Text(schedule.status.title).foregroundStyle(.secondary)
                        if let actualStart = schedule.actualStart {
                            Text("Actual start \(actualStart.formatted(date: .abbreviated, time: .shortened))")
                        }
                        if schedule.status.isEditable {
                            Button("Start now") {
                                dismiss()
                                onStart(schedule.plan)
                            }
                            .buttonStyle(.borderless)
                            .frame(minHeight: Metrics.touch)
                            .disabled(!viewModel.canStartScheduledTrip)
                            Button("Edit schedule") {
                                onEdit(schedule)
                                dismiss()
                            }
                            .buttonStyle(.borderless)
                            .frame(minHeight: Metrics.touch)
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        if schedule.status.isEditable {
                            Button("Cancel schedule", role: .destructive) { pendingCancellation = schedule }
                        }
                    }
                    .contextMenu {
                        if schedule.status.isEditable {
                            Button("Cancel schedule", role: .destructive) { pendingCancellation = schedule }
                        }
                    }
                }
            }
            .navigationTitle("Scheduled trips")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                while !Task.isCancelled {
                    await viewModel.loadSchedules()
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                }
            }
            .confirmationDialog("Cancel this schedule?", isPresented: Binding(
                get: { pendingCancellation != nil },
                set: { if !$0 { pendingCancellation = nil } }
            ), presenting: pendingCancellation) { schedule in
                Button("Cancel schedule", role: .destructive) {
                    Task { await viewModel.cancelSchedule(schedule) }
                }
            }
        }
    }
}
