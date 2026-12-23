import SwiftUI

/// "Saved routes": each route with its stops in order, how it records and whether it starts by
/// itself, and Use. More opens Rename, Edit stops and Delete for that route.
struct TripTemplatesView: View {
    let viewModel: PlannedTripViewModel
    let onUse: (TripTemplate) -> Void
    let onEdit: (TripTemplate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var expandedID: String?
    @State private var pendingDeletion: TripTemplate?
    @State private var renaming: TripTemplate?
    @State private var newName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s12) {
                HStack(alignment: .top, spacing: Spacing.s10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Saved routes")
                            .textStyle(.title)
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("Fill in a plan in one tap. You still arm or start it.")
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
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

                if let error = viewModel.templateError {
                    NoticeBanner(icon: .warning, title: error, message: "Try again in a moment.", tone: .critical)
                    Button("Try again") { Task { await viewModel.loadTemplates() } }
                        .buttonStyle(.blackBox(.secondary, compact: true))
                }

                if viewModel.templates.isEmpty && viewModel.templateError == nil {
                    Text("No saved routes yet. Preview a plan, then choose Save as a route.")
                        .textStyle(.body)
                        .foregroundStyle(Palette.inkMuted)
                        .padding(Spacing.s16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                } else if !viewModel.templates.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(viewModel.templates.enumerated()), id: \.element.id) { index, template in
                            if index > 0 {
                                Rectangle().fill(Palette.line).frame(height: 1)
                            }
                            row(template)
                        }
                    }
                    .padding(.vertical, 2)
                    .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                }

                HStack(alignment: .top, spacing: Spacing.s10) {
                    Image(systemName: Icon.info.systemName)
                        .accessibilityHidden(true)
                    Text("Changing a saved route only affects future trips. Drives you’ve already recorded keep their plan.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
                .padding(.horizontal, Spacing.s14)
                .padding(.vertical, 11)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))

                Button { dismiss() } label: {
                    Label("New route", systemImage: "plus")
                }
                .buttonStyle(.blackBox(.secondary))
                .padding(.top, Spacing.s4)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s20)
            .padding(.bottom, Spacing.s16)
        }
        .background(Palette.surface)
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.surface)
        .task { await viewModel.loadTemplates() }
        .confirmationDialog("Delete this route?", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), titleVisibility: .visible, presenting: pendingDeletion) { template in
            Button("Delete \(template.name)", role: .destructive) {
                Task { await viewModel.deleteTemplate(template) }
            }
        } message: { _ in
            Text("Drives you’ve already recorded keep their plan.")
        }
        .alert("Rename route", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        ), presenting: renaming) { template in
            TextField("Name", text: $newName)
            Button("Save") {
                Task { _ = await viewModel.renameTemplate(template, to: newName) }
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ template: TripTemplate) -> some View {
        let isExpanded = expandedID == template.id
        return VStack(spacing: 0) {
            HStack(spacing: Spacing.s10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.name)
                        .textStyle(.headline)
                        .foregroundStyle(Palette.ink)
                    Text(template.plan.routeLine)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        InfoChip(text: template.plan.requestedMode == .video ? "Video" : "Trip only")
                        if template.plan.automatic ?? true {
                            InfoChip(text: "Starts & stops by itself", tone: .positive)
                        } else {
                            InfoChip(text: "Manual start")
                        }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                Button {
                    onUse(template)
                    dismiss()
                } label: {
                    Text("Use")
                        .textStyle(.caption, weight: .bold)
                        .foregroundStyle(Palette.onAccent)
                        .padding(.horizontal, Spacing.s14)
                        .frame(height: 36)
                        .background(Palette.accent, in: .capsule)
                        .frame(minHeight: Metrics.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Use \(template.name)")

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { expandedID = isExpanded ? nil : template.id }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 40, height: 40)
                        .background(isExpanded ? Palette.surfaceControl : .clear, in: .circle)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More for \(template.name)")
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            }
            .padding(.leading, Spacing.s16)
            .padding(.trailing, Spacing.s6)
            .padding(.vertical, Spacing.s12)

            if isExpanded {
                HStack(spacing: Spacing.s8) {
                    smallButton("Rename", icon: "pencil") {
                        newName = template.name
                        renaming = template
                    }
                    smallButton("Edit stops", icon: nil) {
                        onEdit(template)
                        dismiss()
                    }
                    smallButton("Delete", icon: Icon.trash.systemName, destructive: true) {
                        pendingDeletion = template
                    }
                }
                .padding(.horizontal, Spacing.s16)
                .padding(.bottom, Spacing.s12)
            }
        }
    }

    private func smallButton(_ title: String, icon: String?, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.s6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
            }
            .textStyle(.caption, weight: .semibold)
            .foregroundStyle(destructive ? Palette.record : Palette.ink)
            .frame(maxWidth: .infinity, minHeight: Metrics.touch)
            .background(destructive ? Palette.recordSoft : Palette.surfaceControl, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

extension PlannedTrip {
    /// "Osu → Danquah Circle → Accra Mall → East Legon", or "Osu → 3 stops → East Legon" when
    /// the names wouldn't fit.
    var routeLine: String {
        let names = [start.name] + stops.map(\.endpoint.name) + [end.name]
        if stops.count <= 2 { return names.joined(separator: " → ") }
        return "\(start.name) → \(stops.count) stops → \(end.name)"
    }
}

/// "Save this route": a name, what's saved with it, and that scheduled times aren't.
struct SaveRouteSheet: View {
    let plan: PlannedTrip?
    let isEditing: Bool
    @Binding var name: String
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            HStack {
                Text(isEditing ? "Save route changes" : "Save this route")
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

            VStack(alignment: .leading, spacing: Spacing.s6) {
                Text("Name")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
                TextField("School run", text: $name)
                    .font(.custom(FontName.sansSemiBold, size: 17, relativeTo: .body))
                    .foregroundStyle(Palette.ink)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .padding(.horizontal, Spacing.s14)
                    .frame(height: 52)
                    .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.md)
                            .strokeBorder(Palette.accent, lineWidth: nameFocused ? 2 : 0)
                    }
                    .accessibilityLabel("Route name")
            }

            if let plan {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Saved with it")
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                    savedLine(Icon.route, plan.routeLine)
                    savedLine(plan.requestedMode == .video ? Icon.camera : Icon.gps,
                              plan.requestedMode == .video ? "Record as Video" : "Record as Trip only")
                    savedLine(Icon.autoStart, plan.automatic ?? true ? "Starts and stops by itself" : "You start and stop it")
                }
                .padding(.horizontal, Spacing.s16)
                .padding(.vertical, Spacing.s14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            }

            HStack(alignment: .top, spacing: Spacing.s8) {
                Image(systemName: Icon.calendar.systemName)
                    .accessibilityHidden(true)
                Text("Scheduled times aren’t saved. Pick a time each trip.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textStyle(.label)
            .foregroundStyle(Palette.inkMuted)

            Button(isEditing ? "Save changes" : "Save route", action: onSave)
                .buttonStyle(.blackBox(.primary))
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s20)
        .padding(.bottom, Spacing.s16)
        .onAppear { nameFocused = name.isEmpty }
    }

    private func savedLine(_ icon: Icon, _ text: String) -> some View {
        HStack(spacing: Spacing.s8) {
            Image(systemName: icon.systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(text)
                .textStyle(.body)
                .foregroundStyle(Palette.ink)
        }
    }
}
