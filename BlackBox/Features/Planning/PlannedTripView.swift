import SwiftUI

struct PlannedTripView: View {
    private enum EndpointKind: String, Identifiable {
        case start, end
        var id: Self { self }
        var title: String { self == .start ? "Choose start" : "Choose destination" }
    }

    @State private var viewModel: PlannedTripViewModel
    let onStart: (PlannedTrip) -> Void
    @State private var picker: EndpointKind?
    @State private var previewRequest = 0
    @State private var confirmsArming = false

    init(viewModel: PlannedTripViewModel, onStart: @escaping (PlannedTrip) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onStart = onStart
    }

    var body: some View {
        @Bindable var model = viewModel
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s14) {
                ScreenHeader(title: "Plan a trip", subtitle: "Choose where it starts and ends")

                switch model.state {
                case .loading:
                    ProgressView("Loading plan…")
                case .failed:
                    Text("Couldn't load your planned drive.")
                    Button("Try Again") { Task { await model.load() } }
                        .buttonStyle(.blackBox(.primary))
                case .editing:
                    HStack(spacing: Spacing.s12) {
                        VStack(spacing: Spacing.s8) {
                            endpoint("Start", value: model.start?.name ?? "Choose start", icon: "circle.circle") {
                                picker = .start
                            }
                            Divider().overlay(Palette.line)
                            endpoint("End", value: model.end?.name ?? "Choose destination", icon: "square.square") {
                                picker = .end
                            }
                        }
                        Button("Swap start and end", systemImage: "arrow.up.arrow.down") {
                            let previousStart = model.start
                            model.start = model.end
                            model.end = previousStart
                        }
                        .buttonStyle(.icon(.filled))
                        .disabled(model.start == nil && model.end == nil)
                    }
                    .cardStyle()

                    RecordingModeControl(mode: $model.mode)

                    switch model.preview {
                    case .idle: EmptyView()
                    case .loading: ProgressView("Getting route…")
                    case .loaded(let route): PlannedRoutePreview(route: route)
                    case .failed(let message):
                        NoticeBanner(icon: .info, title: "Preview unavailable", message: message)
                    }

                    Button("Preview route", systemImage: Icon.route.systemName) { previewRequest += 1 }
                        .buttonStyle(.blackBox(.secondary))
                        .disabled(model.start == nil || model.end == nil)
                    Text("Previewing shares the start and end coordinates with the routing service.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)

                    VStack(alignment: .leading, spacing: Spacing.s8) {
                        Toggle("Automatic start and arrival stop", isOn: $model.automatic)
                            .textStyle(.bodyStrong)
                            .tint(Palette.accent)
                        Text("Background starts require Always location access and record a trip without media.")
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .cardStyle()

                    Button("Arm trip") { confirmsArming = true }
                        .buttonStyle(.blackBox(.primary))
                        .disabled(model.start == nil || model.end == nil || model.isSaving)
                case .armed(let plan):
                    HomeArmedTripCard(
                        plan: plan,
                        isSaving: model.isSaving,
                        onStart: { onStart(plan) },
                        onEdit: { Task { await model.disarm(plan, edit: true) } },
                        onCancel: { Task { await model.disarm(plan, edit: false) } }
                    )
                    if let route = plan.route {
                        PlannedRoutePreview(route: route)
                    }
                }

                if let message = model.message {
                    Text(message).textStyle(.caption).foregroundStyle(Palette.inkMuted)
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.bottom, Spacing.s16)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .task { if case .loading = model.state { await model.load() } }
        .task(id: previewRequest) {
            if previewRequest > 0 { await model.previewRoute() }
        }
        .sheet(isPresented: $confirmsArming) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s14) {
                    ScreenHeader(title: "Arm this trip?")
                    if let start = model.start, let end = model.end {
                        Text("\(start.name) → \(end.name)")
                            .textStyle(.bodyStrong)
                    }
                    Text(model.automatic
                         ? "BlackBox checks for your start and arrival. An automatic background start records a trip without media."
                         : "Your trip will be ready to start manually from Home.")
                        .textStyle(.body)
                        .foregroundStyle(Palette.inkMuted)

                    Button("Arm trip") {
                        confirmsArming = false
                        Task { await model.arm() }
                    }
                    .buttonStyle(.blackBox(.primary))
                    .disabled(model.isSaving)

                    Button("Keep editing") { confirmsArming = false }
                        .buttonStyle(.blackBox(.secondary))
                }
                .padding(Spacing.s20)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Palette.surfaceRaised)
        }
        .sheet(item: $picker) { kind in
            PlannedEndpointPicker(title: kind.title, initialEndpoint: kind == .start ? model.start : model.end) { endpoint in
                switch kind {
                case .start: model.start = endpoint
                case .end: model.end = endpoint
                }
            }
            .id(kind)
        }
    }

    private func endpoint(_ title: LocalizedStringKey, value: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: icon)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.s4) {
                    Text(title).textStyle(.label).foregroundStyle(Palette.inkMuted)
                    Text(value).textStyle(.bodyStrong).foregroundStyle(Palette.ink)
                }
                Spacer()
                Image(systemName: Icon.chevronRight.systemName)
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

}
