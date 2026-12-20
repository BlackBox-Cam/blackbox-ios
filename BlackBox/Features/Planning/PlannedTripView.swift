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
    @State private var confirmsArming = false
    @State private var armSheetHeight: CGFloat = 560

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
                            Task {
                                await viewModel.disarm(plan, edit: true)
                                step = .endpoints
                            }
                        },
                        onCancel: { Task { await viewModel.disarm(plan, edit: false) } }
                    )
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
                        onStartNow: { Task { await armAndStart() } }
                    )
                } else {
                    PlanEndpointsView(
                        viewModel: viewModel,
                        onBack: { dismiss() },
                        onDropPin: { picker = $0 },
                        onPreview: { step = .preview }
                    )
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { if case .loading = viewModel.state { await viewModel.load() } }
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
            PlannedEndpointPicker(kind: kind, initialEndpoint: kind == .start ? viewModel.start : viewModel.end) { endpoint in
                switch kind {
                case .start: viewModel.start = endpoint
                case .end: viewModel.end = endpoint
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

    private func armAndReturn() async {
        if await viewModel.arm() != nil { dismiss() }
    }

    private func armAndStart() async {
        if let plan = await viewModel.arm() { onStart(plan) }
    }
}
