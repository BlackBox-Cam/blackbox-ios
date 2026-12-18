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

    init(viewModel: PlannedTripViewModel, onStart: @escaping (PlannedTrip) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onStart = onStart
    }

    var body: some View {
        @Bindable var model = viewModel
        Form {
            switch model.state {
            case .loading:
                ProgressView("Loading plan…")
            case .failed:
                Text("Couldn't load your planned drive.")
                Button("Try Again") { Task { await model.load() } }
            case .editing:
                Section("Endpoints") {
                    Button { picker = .start } label: {
                        LabeledContent("Start", value: model.start?.name ?? "Choose start")
                    }
                    Button { picker = .end } label: {
                        LabeledContent("Destination", value: model.end?.name ?? "Choose destination")
                    }
                }
                Picker("Recording mode", selection: $model.mode) {
                    Text("Video").tag(TripRecordingMode.video)
                    Text("GPS only").tag(TripRecordingMode.noMedia)
                }
                Section {
                    Button("Preview route") { previewRequest += 1 }
                        .disabled(model.start == nil || model.end == nil)
                    switch model.preview {
                    case .idle: EmptyView()
                    case .loading: ProgressView("Getting route…")
                    case .loaded(let route): PlannedRoutePreview(route: route)
                    case .failed(let message): Text(message)
                    }
                } footer: {
                    Text("Requesting a preview shares the start and destination coordinates with the routing service.")
                }
                Section {
                    Toggle("Automatic start and arrival stop", isOn: $model.automatic)
                } footer: {
                    Text("Allow Always location access for background starts. Background starts use GPS only. You can also start and stop manually.")
                }
                Button("Arm drive") { Task { await model.arm() } }
                    .disabled(model.start == nil || model.end == nil || model.isSaving)
            case .armed(let plan):
                Section("Armed drive") {
                    LabeledContent("Start", value: plan.start.name)
                    LabeledContent("Destination", value: plan.end.name)
                    LabeledContent("Recording mode", value: plan.requestedMode == .video ? "Video" : "GPS only")
                }
                if let route = plan.route {
                    PlannedRoutePreview(route: route)
                }
                Section {
                    Button("Start now") { onStart(plan) }
                    Button("Edit plan") { Task { await model.disarm(plan, edit: true) } }
                    Button("Cancel plan", role: .destructive) { Task { await model.disarm(plan, edit: false) } }
                } footer: {
                    Text(plan.automatic == true ? "Automatic transitions depend on location access and iOS. Start or stop manually at any time." : "Start this plan manually when you’re ready to drive.")
                }
                .disabled(model.isSaving)
            }

            if let message = model.message {
                Text(message).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Plan a drive")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .task(id: previewRequest) {
            if previewRequest > 0 { await model.previewRoute() }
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
}
