import MapKit
import SwiftUI

struct PlannedEndpointPicker: View {
    let title: String
    let initialEndpoint: PlannedTrip.Endpoint?
    let onConfirm: (PlannedTrip.Endpoint) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [PlannedTrip.Endpoint] = []
    @State private var selected: PlannedTrip.Endpoint?
    @State private var position: MapCameraPosition = .automatic
    @State private var message: String?
    @State private var locationRequest = 0
    @State private var isLocating = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Search for a place", text: $query)
                        .submitLabel(.search)
                    ForEach(results, id: \.self) { endpoint in
                        Button(endpoint.name) { select(endpoint) }
                    }
                }

                Section {
                    MapReader { proxy in
                        Map(position: $position, interactionModes: [.pan, .zoom]) {
                            if let selected {
                                Marker(selected.name, coordinate: coordinate(for: selected))
                            }
                        }
                        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                            guard let coordinate = proxy.convert(tap.location, from: .local) else { return }
                            selected = endpoint(at: coordinate, named: "Dropped pin")
                        })
                    }
                    .frame(height: 240)
                    .accessibilityLabel("Endpoint map")
                    Button("Use current location", systemImage: "location") { locationRequest += 1 }
                        .disabled(isLocating)
                    if let selected {
                        LabeledContent("Selected", value: selected.name)
                    }
                    if let message {
                        Text(message)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Tap the map to drop a pin.")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") {
                        guard let selected else { return }
                        onConfirm(selected)
                        dismiss()
                    }
                    .disabled(selected == nil)
                }
            }
            .task {
                if selected == nil, let initialEndpoint { select(initialEndpoint) }
            }
            .task(id: query) { await search(query) }
            .task(id: locationRequest) {
                guard locationRequest > 0 else { return }
                await locate()
            }
        }
    }

    private func search(_ query: String) async {
        results = []
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else { return }
        do {
            try await Task.sleep(for: .milliseconds(300))
            results = try await PlannedEndpointLookup.search(term, near: position.region)
            message = results.isEmpty ? "No places found. You can drop a pin on the map." : nil
        } catch {
            guard !Task.isCancelled else { return }
            message = "Search is unavailable. You can still drop a pin."
        }
    }

    private func locate() async {
        isLocating = true
        defer { isLocating = false }
        let nearby = await PlannedEndpointLookup.currentLocation()
        guard !Task.isCancelled else { return }
        if let nearby {
            select(nearby)
        } else {
            message = "Current location is unavailable. Choose a place or drop a pin."
        }
    }

    private func select(_ endpoint: PlannedTrip.Endpoint) {
        selected = endpoint
        message = nil
        position = .region(MKCoordinateRegion(
            center: coordinate(for: endpoint),
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        ))
    }

    private func coordinate(for endpoint: PlannedTrip.Endpoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: endpoint.latitude, longitude: endpoint.longitude)
    }

    private func endpoint(at coordinate: CLLocationCoordinate2D, named name: String) -> PlannedTrip.Endpoint {
        PlannedTrip.Endpoint(latitude: coordinate.latitude, longitude: coordinate.longitude, name: name)
    }
}
