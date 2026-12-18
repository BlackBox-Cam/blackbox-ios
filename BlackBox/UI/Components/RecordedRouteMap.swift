import MapKit
import SwiftUI

struct RecordedRouteMap: View {
    let route: RecordedRoute
    var plannedRoute: PlannedRoute? = nil
    let formatSpeed: (Double?) -> String

    @State private var routeOnly = false
    @State private var position: MapCameraPosition?
    @State private var selectedID: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            Toggle("Route only", isOn: $routeOnly)
                .onChange(of: routeOnly) { _, enabled in
                    if enabled && selectedID == nil { selectedID = route.fixes.first?.id }
                }

            if routeOnly {
                RecordedRouteDiagram(route: route, plannedRoute: plannedRoute, selected: selectedFix)
                    .frame(height: 240)
            } else {
                routeMap()
            }

            if let plannedRoute {
                LabeledContent("Planned distance", value: DisplayFormatting.distance(plannedRoute.distanceMetres))
                    .font(.caption)
            }

            switch route.coverage {
            case .recorded:
                EmptyView()
            case .partial:
                Text("Partial GPS coverage")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            case .checkpoints:
                Text("Route based on saved GPS checkpoints")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }

            if let selectedFix {
                RecordedRouteFixDetails(
                    fix: selectedFix,
                    speed: formatSpeed(selectedFix.speedKmh),
                    onPrevious: selectedFix.id > 0 ? { selectNearbyFix(selectedFix.id - 1) } : nil,
                    onNext: selectedFix.id + 1 < route.fixes.count ? { selectNearbyFix(selectedFix.id + 1) } : nil
                )
            }
        }
    }

    private func routeMap() -> some View {
            MapReader { proxy in
                Map(position: cameraPosition, interactionModes: [.pan, .zoom]) {
                    if let plannedRoute {
                        MapPolyline(coordinates: plannedRoute.points.map {
                            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                        })
                        .stroke(Palette.inkMuted, style: StrokeStyle(lineWidth: 3, dash: [7, 5]))
                    }
                    ForEach(route.sections) { section in
                        if section.coordinates.count > 1 {
                            MapPolyline(coordinates: section.coordinates)
                                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        } else if let coordinate = section.coordinates.first {
                            MapCircle(center: coordinate, radius: 8)
                                .foregroundStyle(Palette.accent)
                        }
                    }

                    if let first = route.fixes.first {
                        endpoint(first, title: route.fixes.count == 1 ? "Recorded GPS fix" : "Route start", symbol: "flag.fill", anchor: .bottom)
                    }
                    if let last = route.fixes.last, last.id != route.fixes.first?.id {
                        endpoint(last, title: "Route end", symbol: "flag.checkered", anchor: .top)
                    }
                    if let selectedFix, selectedFix.id != route.fixes.first?.id, selectedFix.id != route.fixes.last?.id {
                        Annotation("Selected GPS fix", coordinate: selectedFix.coordinate) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.title)
                                .foregroundStyle(Palette.accent)
                                .background(Palette.surfaceRaised, in: .circle)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { tap in
                        selectFix(near: tap.location, proxy: proxy)
                    }
                )
                .accessibilityLabel("Recorded route map")
            }
            .frame(height: 240)
            .clipShape(.rect(cornerRadius: Radius.sm))
            .overlay(alignment: .topTrailing) {
                Button {
                    position = .region(route.region)
                } label: {
                    Label("Recenter route", systemImage: "scope")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .background(Palette.surfaceRaised, in: .circle)
                .padding(Spacing.s8)
            }

    }

    private var cameraPosition: Binding<MapCameraPosition> {
        Binding(get: { position ?? .region(route.region) }, set: { position = $0 })
    }

    private var selectedFix: RecordedRoute.Fix? {
        guard let selectedID, route.fixes.indices.contains(selectedID) else { return nil }
        return route.fixes[selectedID]
    }

    private func endpoint(
        _ fix: RecordedRoute.Fix, title: LocalizedStringKey, symbol: String, anchor: UnitPoint
    ) -> some MapContent {
        Annotation(title, coordinate: fix.coordinate, anchor: anchor) {
            Button {
                selectedID = fix.id
            } label: {
                Label(title, systemImage: symbol)
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.ink)
            .background(Palette.surfaceRaised, in: .circle)
        }
    }

    private func selectFix(near point: CGPoint, proxy: MapProxy) {
        guard let coordinate = proxy.convert(point, from: .local),
              let fix = route.nearestFix(to: coordinate),
              let screenPoint = proxy.convert(fix.coordinate, to: .local),
              hypot(point.x - screenPoint.x, point.y - screenPoint.y) <= 36 else { return }
        selectedID = fix.id
    }

    private func selectNearbyFix(_ id: Int) {
        let fix = route.fixes[id]
        selectedID = id
        if let current = position?.region {
            position = .region(MKCoordinateRegion(center: fix.coordinate, span: current.span))
        }
    }
}
