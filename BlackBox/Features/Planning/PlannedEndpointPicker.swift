import MapKit
import SwiftUI

/// Choose a start or end on the map: search, tap to drop a pin, or use the current location.
/// Search being unavailable never blocks the choice; a pin or the current location still works.
struct PlannedEndpointPicker: View {
    let kind: PlanEndpointKind
    let initialEndpoint: PlannedTrip.Endpoint?
    let onConfirm: (PlannedTrip.Endpoint) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [PlaceSearchResult] = []
    @State private var selected: PlannedTrip.Endpoint?
    @State private var position: MapCameraPosition = .automatic
    @State private var searchUnavailable = false
    @State private var locationFailed = false
    @State private var locationRequest: LocationRequest?

    private enum LocationRequest: Equatable {
        case current
        case pin(latitude: Double, longitude: Double)
    }
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            searchArea
            map
            footer
        }
        .background(Palette.surfaceRaised)
        .presentationDetents([.large])
        .presentationCornerRadius(Radius.xxl)
        .presentationBackground(Palette.surfaceRaised)
        .task { await positionMapOnOpen() }
        .task(id: query) { await search(query) }
        .task(id: locationRequest) {
            if let locationRequest { await resolve(locationRequest) }
        }
    }

    // MARK: Header

    private var header: some View {
        ZStack {
            Text(kind.pickerTitle)
                .textStyle(.navTitle)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button("Cancel") { dismiss() }
                    .textStyle(.button, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(minHeight: Metrics.touch)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                Spacer()
                Button("Confirm") {
                    guard locationRequest == nil, let selected else { return }
                    onConfirm(selected)
                    dismiss()
                }
                .textStyle(.button)
                .foregroundStyle(selected == nil || locationRequest != nil ? Palette.inkMuted : Palette.accent)
                .frame(minHeight: Metrics.touch)
                .contentShape(.rect)
                .buttonStyle(.plain)
                .disabled(selected == nil || locationRequest != nil)
            }
        }
        .padding(.top, Spacing.s8)
        .padding(.horizontal, Spacing.s16)
        .padding(.bottom, Spacing.s4)
    }

    // MARK: Search

    private var searchArea: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            HStack(spacing: Spacing.s10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
                TextField("Search for a place", text: $query)
                    .textStyle(.bodyStrong, weight: .medium)
                    .foregroundStyle(Palette.ink)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .focused($searchFocused)
            }
            .padding(.horizontal, Spacing.s14)
            .frame(height: 46)
            .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.md))

            if searchUnavailable {
                HStack(alignment: .top, spacing: Spacing.s10) {
                    Image(systemName: Icon.warning.systemName)
                        .foregroundStyle(Palette.warning)
                        .accessibilityHidden(true)
                    Text("\(Text("Search is unavailable.").fontWeight(.bold).foregroundStyle(Palette.warning)) You can still drop a pin on the map or use your current location.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Spacing.s10)
                .padding(.horizontal, Spacing.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.warningSoft, in: .rect(cornerRadius: Radius.md))
                .accessibilityElement(children: .combine)
            }

            if !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(results.prefix(4).enumerated()), id: \.element.id) { index, result in
                        if index > 0 {
                            Rectangle().fill(Palette.line).frame(height: 1)
                        }
                        Button { select(result.endpoint) } label: {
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
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .padding(.horizontal, Spacing.s14)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Palette.surface, in: .rect(cornerRadius: Radius.md))
            }
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.bottom, Spacing.s12)
    }

    // MARK: Map

    private var map: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                if let selected {
                    Annotation(selected.name, coordinate: coordinate(for: selected), anchor: .bottom) {
                        VStack(spacing: 2) {
                            Text(selected.name)
                                .textStyle(.label, weight: .bold)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                                .padding(.vertical, Spacing.s6)
                                .padding(.horizontal, Spacing.s10)
                                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.sm))
                                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                            Image(systemName: "mappin")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(kind == .start ? Palette.accent : Palette.ink)
                        }
                        .accessibilityHidden(true)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                guard let coordinate = proxy.convert(tap.location, from: .local) else { return }
                searchFocused = false
                locationFailed = false
                let request = LocationRequest.pin(latitude: coordinate.latitude, longitude: coordinate.longitude)
                guard request != locationRequest else { return }
                selected = PlannedTrip.Endpoint(
                    latitude: coordinate.latitude, longitude: coordinate.longitude, name: "Finding place…"
                )
                locationRequest = request
            })
        }
        .overlay(alignment: .topLeading) {
            Text("Tap the map to drop a pin")
                .textStyle(.label)
                .foregroundStyle(Palette.onHud)
                .padding(.vertical, 7)
                .padding(.horizontal, 11)
                .background(Palette.hud, in: .capsule)
                .padding(.leading, Spacing.s16)
                .padding(.top, Spacing.s12)
                .allowsHitTesting(false)
        }
        .frame(maxHeight: .infinity)
        .accessibilityLabel("Map. Tap to drop a pin.")
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            if let selected {
                HStack(spacing: Spacing.s12) {
                    Group {
                        if kind == .start {
                            Circle().strokeBorder(Palette.accent, lineWidth: 4)
                        } else {
                            RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.ink, lineWidth: 4)
                        }
                    }
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.name)
                            .textStyle(.bodyStrong)
                            .foregroundStyle(Palette.ink)
                        let coordinates = Self.coordinateText(selected)
                        if selected.name != coordinates {
                            Text(coordinates)
                                .textStyle(.numericLabel)
                                .foregroundStyle(Palette.inkMuted)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            } else if locationFailed {
                Text("Current location is unavailable. Search for a place or drop a pin.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }

            Button(locationRequest == .current ? "Locating…" : "Use current location", systemImage: Icon.gps.systemName) {
                if case .pin = locationRequest { selected = nil }
                locationRequest = .current
            }
            .buttonStyle(.blackBox(.secondary))
            .disabled(locationRequest == .current)
        }
        .padding(.top, Spacing.s14)
        .padding(.horizontal, Spacing.s16)
        .padding(.bottom, Spacing.s8)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.line).frame(height: 1)
        }
    }

    // MARK: Actions

    private func positionMapOnOpen() async {
        guard selected == nil else { return }
        if let initialEndpoint {
            select(initialEndpoint)
            return
        }

        guard let fix = await PlannedEndpointLookup.currentFix(), !Task.isCancelled,
              selected == nil, locationRequest == nil, !position.positionedByUser else { return }
        centerMap(on: fix.coordinate)
    }

    private func search(_ query: String) async {
        results = []
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else {
            searchUnavailable = false
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(300))
            let matches = try await PlannedEndpointLookup.search(term, near: position.region)
            try Task.checkCancellation()
            results = matches
            searchUnavailable = false
        } catch {
            guard !Task.isCancelled else { return }
            searchUnavailable = true
        }
    }

    private func resolve(_ request: LocationRequest) async {
        locationFailed = false
        let endpoint: PlannedTrip.Endpoint?
        switch request {
        case .current:
            endpoint = await PlannedEndpointLookup.currentLocation()
        case .pin(let latitude, let longitude):
            endpoint = await PlannedEndpointLookup.endpoint(at: CLLocation(latitude: latitude, longitude: longitude))
        }

        guard !Task.isCancelled, locationRequest == request else { return }
        locationRequest = nil
        if let endpoint {
            select(endpoint, recenters: request == .current)
        } else {
            locationFailed = true
        }
    }

    private func select(_ endpoint: PlannedTrip.Endpoint, recenters: Bool = true) {
        locationRequest = nil
        selected = endpoint
        results = []
        searchFocused = false
        locationFailed = false
        guard recenters else { return }
        centerMap(on: coordinate(for: endpoint))
    }

    private func centerMap(on coordinate: CLLocationCoordinate2D) {
        position = .region(MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        ))
    }

    private func coordinate(for endpoint: PlannedTrip.Endpoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: endpoint.latitude, longitude: endpoint.longitude)
    }

    /// "5.63720° N, 0.16500° W"
    private static func coordinateText(_ endpoint: PlannedTrip.Endpoint) -> String {
        DisplayFormatting.coordinate(latitude: endpoint.latitude, longitude: endpoint.longitude)
    }
}
