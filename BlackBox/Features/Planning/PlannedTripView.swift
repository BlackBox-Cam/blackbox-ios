import SwiftUI

/// The planning flow: choose start and end, preview the route, then arm, save or start the trip.
/// Arming or saving returns to Home, where the plan waits; Start now begins recording.
struct PlannedTripView: View {
    private enum Step {
        case endpoints
        case preview
    }

    @State private var viewModel: PlannedTripViewModel
    let onStart: (PlannedTrip) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var step: Step = .endpoints
    @State private var picker: PlanEndpointKind?
    @State private var showsSchedules = false
    @State private var choosesScheduleTime = false
    @State private var showsTemplates = false
    @State private var namesTemplate = false
    @State private var templateName = ""
    @State private var planToSaveAsTemplate: PlannedTrip?
    @State private var confirmsArming = false
    @State private var armSheetHeight: CGFloat = 560
    @State private var saveSheetHeight: CGFloat = 480

    init(viewModel: PlannedTripViewModel, onStart: @escaping (PlannedTrip) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onStart = onStart
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                ProgressView("Loading plan…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .screenBackground()
            case .failed:
                fallback {
                    Text("Couldn’t load your planned trip.")
                        .textStyle(.body)
                        .foregroundStyle(Palette.inkMuted)
                    Button("Try again") { Task { await viewModel.load() } }
                        .buttonStyle(.blackBox(.primary))
                }
            case .armed(let plan):
                fallback {
                    HomeArmedTripCard(
                        plan: plan,
                        isSaving: viewModel.isSaving,
                        onStart: { onStart(plan) },
                        onEdit: {
                            if viewModel.beginEditing(plan) { step = .endpoints }
                        },
                        onCancel: { Task { await viewModel.disarm(plan) } }
                    )
                    Button("Plan another trip") {
                        viewModel.planAnother()
                        step = .endpoints
                    }
                    .buttonStyle(.blackBox(.secondary))
                    Button("Save as a route") { nameTemplate(plan) }
                        .buttonStyle(.blackBox(.secondary))
                    Button("Scheduled trips") { showsSchedules = true }
                        .buttonStyle(.blackBox(.secondary))
                    Button("Saved routes") { showsTemplates = true }
                        .buttonStyle(.blackBox(.secondary))
                }
            case .editing:
                if step == .preview, let start = viewModel.start, let end = viewModel.end {
                    PlanPreviewView(
                        viewModel: viewModel,
                        start: start,
                        end: end,
                        onBack: { step = .endpoints },
                        onArm: { confirmsArming = true },
                        onSave: { Task { await armAndReturn() } },
                        onStartNow: { Task { await armAndStart() } },
                        onSaveTemplate: { nameTemplate(nil) },
                        onSchedule: { choosesScheduleTime = true }
                    )
                } else {
                    PlanEndpointsView(
                        viewModel: viewModel,
                        onBack: { dismiss() },
                        onDropPin: { picker = $0 },
                        onPreview: { step = .preview },
                        onTemplates: { showsTemplates = true },
                        onSchedules: { showsSchedules = true }
                    )
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { if case .loading = viewModel.state { await viewModel.load() } }
        .task(id: viewModel.requestsSavedRoutes) {
            guard viewModel.requestsSavedRoutes else { return }
            viewModel.requestsSavedRoutes = false
            showsTemplates = true
        }
        .sheet(isPresented: $showsSchedules) {
            TripSchedulesView(viewModel: viewModel, onStart: onStart) { schedule in
                viewModel.editSchedule(schedule)
                step = .endpoints
            }
        }
        .sheet(isPresented: $choosesScheduleTime) {
            TripScheduleTimeView(
                existing: viewModel.editingSchedule,
                startName: viewModel.start?.name ?? "the start",
                recordsVideo: viewModel.mode == .video
            ) { date, zone in
                choosesScheduleTime = false
                Task {
                    if await viewModel.confirmSchedule(at: date, timeZone: zone) { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showsTemplates) {
            TripTemplatesView(
                viewModel: viewModel,
                onUse: { template in
                    viewModel.reuse(template.plan)
                    step = .endpoints
                },
                onEdit: { template in
                    viewModel.reuse(template.plan, editing: template)
                    step = .endpoints
                }
            )
        }
        .sheet(isPresented: $namesTemplate) {
            SaveRouteSheet(
                plan: planToSaveAsTemplate ?? viewModel.currentDraft,
                isEditing: viewModel.editingTemplate != nil,
                name: $templateName
            ) {
                namesTemplate = false
                Task {
                    let saved = await viewModel.saveTemplate(named: templateName, confirmedPlan: planToSaveAsTemplate)
                    if saved, viewModel.editingTemplate != nil { dismiss() }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { saveSheetHeight = $0 }
            .presentationDetents([.height(saveSheetHeight)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.xxl)
            .presentationBackground(Palette.surface)
        }
        .sheet(isPresented: $confirmsArming) {
            if let start = viewModel.start, let end = viewModel.end {
                PlanArmSheet(
                    start: start,
                    end: end,
                    mode: viewModel.mode,
                    isSaving: viewModel.isSaving,
                    onArm: {
                        confirmsArming = false
                        Task { await armAndReturn() }
                    },
                    onCancel: { confirmsArming = false }
                )
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { armSheetHeight = $0 }
                .presentationDetents([.height(armSheetHeight)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(Radius.xxl)
                .presentationBackground(Palette.surfaceRaised)
            }
        }
        .sheet(item: $picker) { kind in
            PlannedEndpointPicker(kind: kind, initialEndpoint: viewModel.endpoint(for: kind)) { endpoint in
                switch kind {
                case .start: viewModel.start = endpoint
                case .end: viewModel.end = endpoint
                case .stop(let id): viewModel.setStop(id: id, endpoint: endpoint)
                }
            }
            .id(kind)
        }
    }

    /// Loading failed or a plan is already armed: a plain screen with a way back.
    private func fallback<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s14) {
                HStack(spacing: Spacing.s4) {
                    Button("Back", systemImage: Icon.back.systemName) { dismiss() }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .contentShape(.rect)
                        .buttonStyle(.plain)
                    Text("Plan a trip")
                        .textStyle(.title)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.leading, -12)

                content()

                if let message = viewModel.message {
                    Text(message).textStyle(.caption).foregroundStyle(Palette.inkMuted)
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
        }
        .screenBackground()
    }

    private func nameTemplate(_ plan: PlannedTrip?) {
        planToSaveAsTemplate = plan
        templateName = viewModel.editingTemplate?.name ?? ""
        namesTemplate = true
    }

    private func armAndReturn() async {
        if await viewModel.arm() != nil { dismiss() }
    }

    private func armAndStart() async {
        if let plan = await viewModel.arm() { onStart(plan) }
    }
}
