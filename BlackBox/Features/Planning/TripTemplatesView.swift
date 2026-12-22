import SwiftUI

struct TripTemplatesView: View {
    let viewModel: PlannedTripViewModel
    let onUse: (TripTemplate) -> Void
    let onEdit: (TripTemplate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pendingDeletion: TripTemplate?

    var body: some View {
        NavigationStack {
            List {
                if let error = viewModel.templateError {
                    Text(error)
                    Button("Retry") { Task { await viewModel.loadTemplates() } }
                } else if viewModel.templates.isEmpty {
                    Text("No saved templates")
                        .foregroundStyle(.secondary)
                }
                ForEach(viewModel.templates) { template in
                    Button {
                        onUse(template)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(template.name)
                                .font(.headline)
                            Text("\(template.plan.start.name) to \(template.plan.end.name)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: Metrics.touch, alignment: .leading)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { pendingDeletion = template }
                        Button("Edit") { edit(template) }
                    }
                    .contextMenu {
                        Button("Edit or rename", systemImage: "pencil") { edit(template) }
                        Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = template }
                    }
                }
            }
            .navigationTitle("Trip templates")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await viewModel.loadTemplates() }
            .confirmationDialog("Delete this template?", isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ), presenting: pendingDeletion) { template in
                Button("Delete template", role: .destructive) {
                    Task { await viewModel.deleteTemplate(template) }
                }
            }
        }
    }

    private func edit(_ template: TripTemplate) {
        onEdit(template)
        dismiss()
    }
}
