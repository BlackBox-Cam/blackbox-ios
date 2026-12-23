import MapKit
import SwiftUI

/// A drive's full route, as the design's route map: the map fills the screen under a back
/// button, the drive's time and a map key; Map / Route only and recenter sit above a bottom
/// sheet with the distance driven, a GPS point you can step through, and the planned route.
struct RouteMapScreen: View {
    enum Style: Hashable {
        case map
        case routeOnly
    }

    let session: Session
    let route: RecordedRoute
    let plan: PlannedTrip?
    let distance: String
    let formatSpeed: (Double?) -> String
    let onClose: () -> Void
    var bookmarks: [TripBookmark] = []
    var onBookmark: ((TripBookmark) -> Void)?

    @State private var style: Style = .map
    @State private var showsPlanned = false
    @State private var position: MapCameraPosition?
    @State private var selectedID = 0
    @State private var dragAnchor: RecordedRoute.Fix?
    @State private var dragMarkerOffset = CGSize.zero
    @GestureState private var dragTranslation: CGSize?
    @State private var sheetHeight: CGFloat = 276
    @State private var cameraRevision = 0

    /// Room the back button, title and map key take at the top.
    private static let topOverlayHeight: CGFloat = 130

    var body: some View {
        ZStack {
            Palette.surface.ignoresSafeArea()

            mapLayer
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: Spacing.s10) {
                header
                legend
                Spacer(minLength: 0)
                mapControls
                    .padding(.bottom, Spacing.s12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.s16)
            .padding(.top, Spacing.s8)
            .padding(.bottom, sheetHeight)

            VStack {
                Spacer(minLength: 0)
                bottomSheet
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .onAppear {
            if selectedID >= route.fixes.count { selectedID = 0 }
        }
    }

    // MARK: Map

    @ViewBuilder
    private var mapLayer: some View {
        switch style {
        case .map:
            map
        case .routeOnly:
            RecordedRouteDiagram(
                route: route, plannedRoute: visiblePlannedRoute, selected: selectedFix,
                onSelect: { selectedID = $0.id }
            )
                .padding(.top, Self.topOverlayHeight + 60)
                .padding(.bottom, sheetHeight + 70)
                .padding(.horizontal, Spacing.s16)
        }
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: cameraPosition, interactionModes: [.pan, .zoom]) {
                if let visiblePlannedRoute {
                    MapPolyline(coordinates: visiblePlannedRoute.points.map {
                        CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                    })
                    .stroke(Palette.part2, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 8]))
                }

                ForEach(Array(gaps.enumerated()), id: \.offset) { _, gap in
                    MapPolyline(coordinates: gap)
                        .stroke(Palette.inkMuted, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [1, 8]))
                }

                ForEach(route.sections) { section in
                    if section.coordinates.count > 1 {
                        MapPolyline(coordinates: section.coordinates)
                            .stroke(Palette.surfaceRaised, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                        MapPolyline(coordinates: section.coordinates)
                            .stroke(Palette.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }
                }

                ForEach(bookmarks) { bookmark in
                    if let point = bookmark.position {
                        Annotation("Marked moment", coordinate: .init(latitude: point.latitude, longitude: point.longitude)) {
                            Button("Open marked moment", systemImage: "bookmark.fill") { onBookmark?(bookmark) }
                                .labelStyle(.iconOnly)
                                .frame(width: Metrics.touch, height: Metrics.touch)
                                .background(.regularMaterial, in: .circle)
                        }
                    }
                }

                if let first = route.fixes.first {
                    Annotation("Route start", coordinate: first.coordinate) {
                        RouteStartMarker()
                    }
                }
                if let last = route.fixes.last, last.id != route.fixes.first?.id {
                    Annotation("Route end", coordinate: last.coordinate) {
                        RouteEndMarker()
                    }
                }
                if let selectedFix {
                    let anchor = dragAnchor ?? selectedFix
                    Annotation("Selected GPS point", coordinate: anchor.coordinate, anchor: .bottom) {
                        SelectedPointMarker(
                            title: "\(DisplayFormatting.timeWithSeconds(selectedFix.timestamp)) · \(formatSpeed(selectedFix.speedKmh))",
                            detail: pointLabel
                        )
                        .contentShape(.rect)
                        .highPriorityGesture(pointDrag)
                        .offset(dragMarkerOffset)
                    }
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .safeAreaPadding(.top, Self.topOverlayHeight)
            .safeAreaPadding(.bottom, sheetHeight + 60)
            .onMapCameraChange(frequency: .continuous) { cameraRevision &+= 1 }
            .overlay {
                if style == .map {
                    RouteScrubOverlay(
                        proxy: proxy, lines: route.sections.map(\.coordinates), cameraRevision: cameraRevision,
                        onScrub: { selectFix(near: $0, proxy: proxy, reach: 64) },
                        onTap: { tapRoute(at: $0, proxy: proxy) }
                    )
                }
            }
            .task(id: dragTranslation) {
                guard let translation = dragTranslation else {
                    dragAnchor = nil
                    dragMarkerOffset = .zero
                    return
                }

                // Query MapKit after the annotation's gesture and layout callbacks return.
                await Task.yield()
                guard !Task.isCancelled else { return }
                updateDrag(translation, proxy: proxy)
            }
            .accessibilityLabel("Recorded route map")
        }
    }

    /// Straight dotted links across GPS gaps, from the end of one recorded section to the next.
    private var gaps: [[CLLocationCoordinate2D]] {
        zip(route.sections, route.sections.dropFirst()).compactMap { before, after in
            guard let end = before.coordinates.last, let start = after.coordinates.first else { return nil }
            return [end, start]
        }
    }

    // MARK: Overlays

    private var header: some View {
        HStack(spacing: Spacing.s10) {
            Button(action: onClose) {
                Image(systemName: Icon.back.systemName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: Metrics.touch, height: Metrics.touch)
                    .background(Palette.surfaceRaised, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to summary")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .textStyle(.bodyStrong, weight: .bold)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
            }
            .lineLimit(1)
            .padding(.vertical, Spacing.s8)
            .padding(.horizontal, Spacing.s14)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: 16))
        }
    }

    private var legend: some View {
        HStack(spacing: Spacing.s6) {
            legendChip("Recorded") {
                Capsule().fill(Palette.accent).frame(width: 22, height: 4)
            }
            if !gaps.isEmpty {
                legendChip("No GPS") { dots(Palette.inkMuted) }
            }
            if visiblePlannedRoute != nil {
                legendChip("Planned") { dots(Palette.part2) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Map key")
    }

    private func legendChip<Swatch: View>(_ label: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: Spacing.s8) {
            swatch()
                .accessibilityHidden(true)
            Text(label)
                .textStyle(.label, weight: .semibold)
                .foregroundStyle(Palette.ink)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, Spacing.s10)
        .background(Palette.surfaceRaised, in: .capsule)
    }

    private func dots(_ color: Color) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                Circle().fill(color).frame(width: 4, height: 4)
            }
        }
        .frame(width: 22)
    }

    private var mapControls: some View {
        HStack {
            ChoiceSegmentedControl(
                accessibilityLabel: "Map style",
                options: [Style.map, .routeOnly],
                selection: $style,
                density: .compact
            ) { $0 == .map ? "Map" : "Route only" }
            .padding(3)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))

            Spacer(minLength: 0)

            if style == .map {
                Button {
                    position = .region(route.region)
                } label: {
                    Image(systemName: "scope")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .background(Palette.surfaceRaised, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recenter route")
            }
        }
    }

    // MARK: Bottom sheet

    private var bottomSheet: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            Capsule()
                .fill(Palette.line)
                .frame(width: 40, height: 5)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Distance driven")
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                    Text(distance)
                        .font(.custom(FontName.numericSemiBold, size: 26, relativeTo: .title).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                }
                Spacer(minLength: 0)
                if let badge = DrivenDistanceCard.badge(for: session) {
                    Text(badge)
                        .textStyle(.label, weight: .semibold)
                        .foregroundStyle(Palette.warning)
                        .padding(.vertical, 5)
                        .padding(.horizontal, Spacing.s10)
                        .background(Palette.warningSoft, in: .capsule)
                }
            }
            .accessibilityElement(children: .combine)

            if let selectedFix {
                pointStepper(selectedFix)
            }

            if let plannedRoute = plan?.route, let plan {
                Toggle(isOn: $showsPlanned) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show planned route")
                            .textStyle(.bodyStrong, weight: .semibold)
                            .foregroundStyle(Palette.ink)
                        Text("Suggested \(DisplayFormatting.distance(plannedRoute.distanceMetres)), \(plan.start.name) → \(plan.end.name)")
                            .textStyle(.label)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                .toggleStyle(.blackBox)
                .frame(minHeight: Metrics.touch)
            }
        }
        .padding(.top, Spacing.s10)
        .padding(.horizontal, Spacing.s20)
        .padding(.bottom, Spacing.s34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl)
                .fill(Palette.surfaceRaised)
        }
    }

    private func pointStepper(_ fix: RecordedRoute.Fix) -> some View {
        HStack(spacing: Spacing.s6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(pointLabel)
                    .textStyle(.label, weight: .semibold)
                    .foregroundStyle(Palette.inkMuted)
                Text("\(DisplayFormatting.timeWithSeconds(fix.timestamp)) · \(formatSpeed(fix.speedKmh))")
                    .font(.custom(FontName.numericSemiBold, size: 15, relativeTo: .body))
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 2)
                Text(DisplayFormatting.coordinate(latitude: fix.latitude, longitude: fix.longitude))
                    .font(.custom(FontName.numericMedium, size: 13, relativeTo: .footnote))
                    .foregroundStyle(Palette.inkMuted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            stepButton("Previous GPS point", icon: Icon.back.systemName, enabled: fix.id > 0) {
                step(to: fix.id - 1)
            }
            stepButton("Next GPS point", icon: "chevron.right", enabled: fix.id + 1 < route.fixes.count) {
                step(to: fix.id + 1)
            }
        }
        .padding(.vertical, Spacing.s8)
        .padding(.leading, Spacing.s14)
        .padding(.trailing, Spacing.s6)
        .background(Palette.surface, in: .rect(cornerRadius: 16))
    }

    private func stepButton(_ label: String, icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(enabled ? Palette.ink : Palette.inkMuted)
                .frame(width: Metrics.touch, height: Metrics.touch)
                .background(Palette.surfaceControl, in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    // MARK: State

    private var visiblePlannedRoute: PlannedRoute? {
        showsPlanned ? plan?.route : nil
    }

    private var cameraPosition: Binding<MapCameraPosition> {
        Binding(get: { position ?? .region(route.region) }, set: { position = $0 })
    }

    private var selectedFix: RecordedRoute.Fix? {
        route.fixes.indices.contains(selectedID) ? route.fixes[selectedID] : nil
    }

    /// "GPS point 132 of 214"
    private var pointLabel: String {
        "GPS point \((selectedID + 1).formatted()) of \(route.fixes.count.formatted())"
    }

    /// "Today, 08:12 – 08:38"
    private var title: String {
        let start = DisplayFormatting.dayAndTime(session.startTime)
        guard let end = session.endTime else { return start }
        return "\(start) – \(DisplayFormatting.timeOfDay(end))"
    }

    /// "Video · planned trip · 214 GPS points"
    private var subtitle: String {
        var parts = [session.recordingMode == .video ? "Video" : "Trip only"]
        if plan != nil { parts.append("planned trip") }
        parts.append("\(route.fixes.count.formatted()) GPS \(route.fixes.count == 1 ? "point" : "points")")
        return parts.joined(separator: " · ")
    }

    private var pointDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($dragTranslation) { value, translation, _ in
                translation = value.translation
            }
    }

    private func updateDrag(_ translation: CGSize, proxy: MapProxy) {
        guard let anchor = dragAnchor ?? selectedFix,
              let origin = proxy.convert(anchor.coordinate, to: .local) else { return }
        let target = CGPoint(x: origin.x + translation.width, y: origin.y + translation.height)
        guard let match = fix(near: target, proxy: proxy, reach: 64), selectedID != match.fix.id else { return }
        dragAnchor = anchor
        dragMarkerOffset = CGSize(width: match.screenPoint.x - origin.x, height: match.screenPoint.y - origin.y)
        selectedID = match.fix.id
    }

    private func selectFix(near point: CGPoint, proxy: MapProxy, reach: CGFloat = 32) {
        if let match = fix(near: point, proxy: proxy, reach: reach), selectedID != match.fix.id {
            selectedID = match.fix.id
        }
    }

    /// A tap on a marked moment opens it; anywhere else on the route picks the point there.
    private func tapRoute(at point: CGPoint, proxy: MapProxy) {
        let hit = bookmarks.first { bookmark in
            guard let position = bookmark.position,
                  let screen = proxy.convert(.init(latitude: position.latitude, longitude: position.longitude), to: .local)
            else { return false }
            return hypot(screen.x - point.x, screen.y - point.y) <= Metrics.touch / 2
        }
        if let hit, let onBookmark {
            onBookmark(hit)
        } else {
            selectFix(near: point, proxy: proxy)
        }
    }

    /// The recorded point nearest the finger, measured along the whole line rather than only at
    /// fixes, so a touch between two far-apart fixes still lands. `reach` is in screen points.
    private func fix(near point: CGPoint, proxy: MapProxy, reach: CGFloat = 32) -> (fix: RecordedRoute.Fix, screenPoint: CGPoint)? {
        guard let coordinate = proxy.convert(point, from: .local),
              let metres = proxy.metres(across: reach, at: point),
              let time = route.playbackAnchor(near: coordinate, preferredTime: selectedFix?.timestamp, within: metres),
              let fix = route.fix(closestTo: time),
              let screenPoint = proxy.convert(fix.coordinate, to: .local) else { return nil }
        return (fix, screenPoint)
    }

    private func step(to id: Int) {
        guard route.fixes.indices.contains(id) else { return }
        selectedID = id
        if style == .map, let current = position?.region {
            position = .region(MKCoordinateRegion(center: route.fixes[id].coordinate, span: current.span))
        }
    }
}

/// The chosen GPS point: its time and speed in a small card above a ring on the route.
private struct SelectedPointMarker: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: Spacing.s6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.custom(FontName.numericSemiBold, size: 13, relativeTo: .footnote))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
            }
            .fixedSize()
            .padding(.vertical, Spacing.s8)
            .padding(.horizontal, Spacing.s12)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.sm))

            Circle()
                .fill(Palette.surface.opacity(0.6))
                .overlay { Circle().strokeBorder(Palette.ink, lineWidth: 3) }
                .overlay { Circle().fill(Palette.ink).frame(width: 9, height: 9) }
                .frame(width: 26, height: 26)
                // The marker is anchored at its bottom edge; this puts the ring's centre there.
                .padding(.bottom, -13)
        }
        .accessibilityHidden(true)
    }
}
