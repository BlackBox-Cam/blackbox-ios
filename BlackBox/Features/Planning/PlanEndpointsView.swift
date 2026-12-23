import MapKit
import SwiftUI

/// "Plan a trip": choose where it starts and ends. Each end is a search field; results list under
/// the card, with their distance from the other end. Current location and Drop a pin fill whichever
/// end is being edited.
struct PlanEndpointsView: View {
    @Bindable var viewModel: PlannedTripViewModel
    let onBack: () -> Void
    let onDropPin: (PlanEndpointKind) -> Void
    let onPreview: () -> Void
    let onTemplates: () -> Void
    let onSchedules: () -> Void

    @FocusState private var focused: PlanEndpointKind?
    @State private var startText = ""
    @State private var endText = ""
    @State private var lastField: PlanEndpointKind = .start
    @State private var results: [PlaceSearchResult] = []
    @State private var searchOutcome: SearchOutcome = .none
    @State private var currentLocationTarget: PlanEndpointKind?
    @State private var locationFailed = false

    private enum SearchOutcome {
        case none
        case noMatches
        case unavailable
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s14) {
                header
                if let template = viewModel.editingTemplate {
                    InfoChip(text: "Editing \(template.name)", icon: .bookmark)
                } else if viewModel.editingSchedule != nil {
                    InfoChip(text: "Editing scheduled trip", icon: .calendar)
                }
                if let notice = viewModel.reuseNotice {
                    Text(notice)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
                itineraryCard

                if showsResults {
                    resultsCard
                } else if let notice {
                    Text(notice)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                chips

                Text("Drag stops to change the order. Up to \(PlannedTrip.maximumStops) stops between start and end.")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)

                if viewModel.editingTemplate == nil && viewModel.editingSchedule == nil {
                    linkRow(
                        "Saved routes",
                        detail: viewModel.templates.isEmpty
                            ? "Save a route from its preview to reuse it"
                            : viewModel.templates.prefix(3).map(\.name).joined(separator: " · "),
                        icon: Icon.bookmark.systemName,
                        action: onTemplates
                    )
                    if !viewModel.schedules.isEmpty {
                        linkRow(
                            "Scheduled trips",
                            detail: viewModel.schedules.count == 1 ? "1 scheduled" : "\(viewModel.schedules.count) scheduled",
                            icon: Icon.calendar.systemName,
                            action: onSchedules
                        )
                    }
                }

                Text("Apple Maps receives search terms and coordinates for place lookup. Your saved trips stay on this phone.")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button("Preview route", action: onPreview)
                .buttonStyle(.blackBox(.primary))
                .disabled(currentLocationTarget != nil || viewModel.start == nil || viewModel.end == nil)
                .padding(.horizontal, Spacing.s20)
                .padding(.bottom, Spacing.s8)
                .background(Palette.surface)
        }
        .screenBackground()
        .onAppear {
            startText = viewModel.start?.name ?? startText
            endText = viewModel.end?.name ?? endText
        }
        .onChange(of: viewModel.start) { _, endpoint in
            if let endpoint { startText = endpoint.name }
        }
        .onChange(of: viewModel.end) { _, endpoint in
            if let endpoint { endText = endpoint.name }
        }
        .onChange(of: focused) { _, field in
            if let field { lastField = field }
        }
        .task {
            await viewModel.loadTemplates()
            await viewModel.loadSchedules()
        }
        .task(id: currentLocationTarget) {
            if let currentLocationTarget { await useCurrentLocation(for: currentLocationTarget) }
        }
        .task(id: SearchKey(field: focused, text: activeText)) {
            await search()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Spacing.s4) {
            Button("Back", systemImage: Icon.back.systemName, action: onBack)
                .labelStyle(.iconOnly)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.touch, height: Metrics.touch)
                .contentShape(.rect)
                .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("Plan a trip")
                    .textStyle(.title)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Start, stops in order, then where it ends")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }

            Spacer(minLength: 0)

            Button("Reverse the trip", systemImage: "arrow.up.arrow.down", action: swap)
                .labelStyle(.iconOnly)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.touch, height: Metrics.touch)
                .background(Palette.surfaceControl, in: .circle)
                .buttonStyle(.plain)
                .disabled(viewModel.start == nil && viewModel.end == nil && startText.isEmpty && endText.isEmpty)
        }
        .padding(.leading, -12)
    }

    // MARK: Endpoints

    private var itineraryCard: some View {
        VStack(spacing: 0) {
            endpointRow(.start)
            ForEach(Array(viewModel.stops.enumerated()), id: \.element.id) { index, stop in
                divider
                stopRow(stop, index: index)
            }
            divider
            endpointRow(.end)
            divider
            Button {
                onDropPin(.stop(UUID()))
            } label: {
                HStack(spacing: Spacing.s12) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 28)
                    Text("Add stop")
                        .textStyle(.body, weight: .semibold)
                    Spacer()
                    Text("\(viewModel.stops.count) of \(PlannedTrip.maximumStops)")
                        .textStyle(.numericLabel)
                        .foregroundStyle(Palette.inkMuted)
                }
                .foregroundStyle(Palette.accent)
                .padding(.horizontal, Spacing.s16)
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.stops.count >= PlannedTrip.maximumStops)
            .opacity(viewModel.stops.count >= PlannedTrip.maximumStops ? 0.5 : 1)
            .accessibilityValue("\(viewModel.stops.count) of \(PlannedTrip.maximumStops) stops")
        }
        .padding(.vertical, 4)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .animation(.easeInOut(duration: 0.2), value: viewModel.stops.map(\.id))
    }

    private var divider: some View {
        Rectangle()
            .fill(Palette.line)
            .frame(height: 1)
    }

    private func rowLabel(_ text: String) -> some View {
        Text(text)
            .textStyle(.tabLabel)
            .foregroundStyle(Palette.inkMuted)
            .accessibilityHidden(true)
    }

    private func removeButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, systemImage: Icon.close.systemName, action: action)
            .labelStyle(.iconOnly)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Palette.inkMuted)
            .frame(width: Metrics.touch, height: Metrics.touch)
            .contentShape(.rect)
            .buttonStyle(.plain)
    }

    private func endpointRow(_ kind: PlanEndpointKind) -> some View {
        HStack(spacing: Spacing.s12) {
            Color.clear.frame(width: 20, height: 1)
            ItineraryMarker(kind: kind == .start ? .start : .end)

            VStack(alignment: .leading, spacing: 1) {
                rowLabel(kind.label)
                TextField(kind.placeholder, text: text(for: kind))
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                    .focused($focused, equals: kind)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityLabel(kind == .start ? "Start point" : "End point")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !currentText(kind).isEmpty {
                removeButton(kind == .start ? "Remove start" : "Remove end") { clear(kind) }
            }
        }
        .padding(.leading, Spacing.s8)
        .padding(.trailing, Spacing.s4)
        .frame(minHeight: 60)
    }

    private func stopRow(_ stop: PlannedTrip.Stop, index: Int) -> some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: Icon.dragHandle.systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
                .frame(width: 20)
                .accessibilityHidden(true)
            ItineraryMarker(kind: .stop(index + 1))

            Button {
                onDropPin(.stop(stop.id))
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    rowLabel("STOP \(index + 1)")
                    Text(stop.endpoint.name)
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop \(index + 1), \(stop.endpoint.name)")
            .accessibilityHint("Changes this stop")

            removeButton("Remove stop \(index + 1)") {
                viewModel.stops.removeAll { $0.id == stop.id }
            }
        }
        .padding(.leading, Spacing.s8)
        .padding(.trailing, Spacing.s4)
        .frame(minHeight: 60)
        .background(Palette.surfaceRaised)
        .draggable(stop.id.uuidString) {
            Text("Stop \(index + 1) · \(stop.endpoint.name)")
                .textStyle(.bodyStrong)
                .padding(Spacing.s12)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        }
        .dropDestination(for: String.self) { items, _ in
            guard let dragged = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            viewModel.moveStop(id: dragged, to: stop.id)
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Move earlier") { viewModel.moveStop(id: stop.id, by: -1) }
        .accessibilityAction(named: "Move later") { viewModel.moveStop(id: stop.id, by: 1) }
    }

    private func linkRow(_ title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 36, height: 36)
                    .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.sm))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: Icon.chevronRight.systemName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
            }
            .padding(.horizontal, Spacing.s14)
            .padding(.vertical, Spacing.s12)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .contentShape(.rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Chips

    private var chips: some View {
        HStack(spacing: Spacing.s10) {
            chip(currentLocationTarget != nil ? "Locating…" : "Current location", icon: Icon.gps.systemName) {
                currentLocationTarget = target
                focused = nil
            }
            .disabled(currentLocationTarget != nil)

            chip("Drop a pin", icon: "mappin") {
                currentLocationTarget = nil
                focused = nil
                onDropPin(target)
            }
        }
    }

    private func chip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .textStyle(.body, weight: .semibold)
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.md))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: Results

    private var resultsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Results for “\(activeText.trimmingCharacters(in: .whitespaces))”")
                .textStyle(.label)
                .foregroundStyle(Palette.inkMuted)
                .padding(.horizontal, Spacing.s14)
                .padding(.top, Spacing.s12)
                .padding(.bottom, Spacing.s8)

            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                if index > 0 {
                    Rectangle().fill(Palette.line).frame(height: 1)
                }
                Button { select(result) } label: {
                    resultRow(result)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: 20))
        .clipShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search results")
    }

    private func resultRow(_ result: PlaceSearchResult) -> some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: "mappin")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
                .frame(width: 36, height: 36)
                .background(Palette.surfaceControl, in: .circle)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(result.endpoint.name)
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                if let area = result.area {
                    Text(area)
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let distance = result.distanceMetres {
                Text(DisplayFormatting.distance(distance))
                    .textStyle(.numericLabel)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .padding(.horizontal, Spacing.s14)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    // MARK: State

    private var activeText: String {
        switch focused {
        case .start: startText
        case .end: endText
        case .stop, nil: ""
        }
    }

    /// The end that Current location and Drop a pin fill: the one being edited, else the first empty one.
    private var target: PlanEndpointKind {
        if let focused { return focused }
        if viewModel.start == nil { return .start }
        if viewModel.end == nil { return .end }
        return lastField
    }

    private var showsResults: Bool {
        focused != nil && !results.isEmpty
    }

    private var notice: String? {
        if locationFailed { return "Current location is unavailable. Search for a place or drop a pin." }
        guard focused != nil else { return nil }
        switch searchOutcome {
        case .none: return nil
        case .noMatches: return "No places found. Try another name, or drop a pin."
        case .unavailable: return "Search is unavailable. You can still drop a pin on the map or use your current location."
        }
    }

    private func currentText(_ kind: PlanEndpointKind) -> String {
        kind == .start ? startText : endText
    }

    private func endpoint(_ kind: PlanEndpointKind) -> PlannedTrip.Endpoint? {
        kind == .start ? viewModel.start : viewModel.end
    }

    private func setEndpoint(_ endpoint: PlannedTrip.Endpoint?, for kind: PlanEndpointKind) {
        if currentLocationTarget == kind { currentLocationTarget = nil }
        switch kind {
        case .start: viewModel.start = endpoint
        case .end: viewModel.end = endpoint
        case .stop: break
        }
    }

    /// Typing over a chosen place clears it, so Preview route only runs with places picked from results.
    private func text(for kind: PlanEndpointKind) -> Binding<String> {
        Binding(
            get: { currentText(kind) },
            set: { value in
                if currentLocationTarget == kind { currentLocationTarget = nil }
                if kind == .start { startText = value } else { endText = value }
                if endpoint(kind)?.name != value { setEndpoint(nil, for: kind) }
                locationFailed = false
            }
        )
    }

    private func clear(_ kind: PlanEndpointKind) {
        if kind == .start { startText = "" } else { endText = "" }
        setEndpoint(nil, for: kind)
        results = []
    }

    private func swap() {
        currentLocationTarget = nil
        let previousStart = viewModel.start
        viewModel.start = viewModel.end
        viewModel.end = previousStart
        viewModel.stops.reverse()
        (startText, endText) = (endText, startText)
    }

    private func select(_ result: PlaceSearchResult) {
        let kind = focused ?? lastField
        setEndpoint(result.endpoint, for: kind)
        if kind == .start { startText = result.endpoint.name } else { endText = result.endpoint.name }
        results = []
        focused = kind == .start && viewModel.end == nil ? .end : nil
    }

    private func useCurrentLocation(for kind: PlanEndpointKind) async {
        locationFailed = false
        let here = await PlannedEndpointLookup.currentLocation()
        guard !Task.isCancelled, currentLocationTarget == kind else { return }
        currentLocationTarget = nil
        if let here {
            setEndpoint(here, for: kind)
        } else {
            locationFailed = true
        }
    }

    private func search() async {
        results = []
        searchOutcome = .none
        guard let field = focused else { return }
        let term = activeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2, term != endpoint(field)?.name else { return }
        let other = field == .start ? viewModel.end : viewModel.start
        do {
            try await Task.sleep(for: .milliseconds(300))
            let region = other.map {
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
                )
            }
            let matches = try await PlannedEndpointLookup.search(term, near: region, from: other)
            try Task.checkCancellation()
            results = matches
            searchOutcome = matches.isEmpty ? .noMatches : .none
        } catch {
            guard !Task.isCancelled else { return }
            searchOutcome = .unavailable
        }
    }
}

private struct SearchKey: Hashable {
    let field: PlanEndpointKind?
    let text: String
}
