import MapKit
import SwiftUI

/// "Play from a place": the drive's route fills the screen. Tapping the route picks that
/// moment and a sheet offers Play from it. A dotted stretch has no GPS, so tapping it offers
/// the start of the stretch instead, since the video there is still complete.
struct PlayFromPlaceScreen: View {
    let route: RecordedRoute
    let bookmarks: [TripBookmark]
    let driveStart: Date
    /// "Rear only", "Front only" or "Combined" on a both-cameras drive.
    let viewTitle: String?
    let initialTime: Date?
    let formatSpeed: (Double?) -> String
    let onPlay: (Date) -> Void
    let onClose: () -> Void

    private enum Selection: Equatable {
        case point(Date)
        case gap(start: Date, end: Date)
    }

    @State private var selection: Selection?
    @State private var position: MapCameraPosition = .automatic
    @State private var cameraRevision = 0
    @State private var sheetHeight: CGFloat = 220

    var body: some View {
        ZStack {
            Palette.surface.ignoresSafeArea()

            map
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: Spacing.s10) {
                header
                legend
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.s16)
            .padding(.top, Spacing.s8)

            VStack {
                Spacer(minLength: 0)
                sheet
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .onAppear {
            position = .region(route.region)
            if selection == nil {
                let start = route.fixes.first?.timestamp
                if let time = initialTime ?? start { selection = .point(time) }
            }
        }
    }

    // MARK: Map

    private var map: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                ForEach(Array(gaps.enumerated()), id: \.offset) { _, gap in
                    MapPolyline(coordinates: [gap.from, gap.to])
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
                        Annotation("Moment", coordinate: .init(latitude: point.latitude, longitude: point.longitude)) {
                            Button {
                                selection = .point(bookmark.timestamp)
                            } label: {
                                Image(systemName: Icon.moment.systemName)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(Palette.onHud)
                                    .frame(width: 28, height: 28)
                                    .background(Palette.hud, in: .circle)
                                    .frame(width: Metrics.touch, height: Metrics.touch)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Moment at \(DisplayFormatting.timeWithSeconds(bookmark.timestamp))")
                        }
                    }
                }

                if let coordinate = selectedCoordinate {
                    Annotation("Chosen place", coordinate: coordinate) {
                        Circle()
                            .fill(.white)
                            .frame(width: 20, height: 20)
                            .overlay { Circle().fill(Palette.accent).padding(4) }
                            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                            .allowsHitTesting(false)
                    }
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .safeAreaPadding(.top, 130)
            .safeAreaPadding(.bottom, sheetHeight + 20)
            .onMapCameraChange(frequency: .continuous) { cameraRevision &+= 1 }
            .overlay {
                RouteScrubOverlay(
                    proxy: proxy,
                    lines: route.sections.map(\.coordinates) + gaps.map { [$0.from, $0.to] },
                    cameraRevision: cameraRevision,
                    onScrub: { selectPoint(at: $0, proxy: proxy, reach: 64) },
                    onTap: { tapRoute(at: $0, proxy: proxy) }
                )
            }
            .accessibilityLabel("Route map. Tap or drag along the route to choose where to play from.")
        }
    }

    /// A tap on the route picks the moment there; failing that, a tap on a dotted stretch picks
    /// that stretch.
    private func select(at point: CGPoint, proxy: MapProxy) {
        if selectPoint(at: point, proxy: proxy, reach: 32) { return }
        let nearest = gaps.compactMap { gap -> (gap: Gap, distance: CGFloat)? in
            guard let a = proxy.convert(gap.from, to: .local), let b = proxy.convert(gap.to, to: .local) else { return nil }
            return (gap, Self.distance(from: point, toSegment: a, b))
        }.min { $0.distance < $1.distance }
        if let nearest, nearest.distance <= 24 {
            selection = .gap(start: nearest.gap.start, end: nearest.gap.end)
        }
    }

    /// Picks the moment on the recorded line nearest the finger, within `reach` screen points.
    @discardableResult
    private func selectPoint(at point: CGPoint, proxy: MapProxy, reach: CGFloat) -> Bool {
        guard let coordinate = proxy.convert(point, from: .local),
              let metres = proxy.metres(across: reach, at: point),
              let time = route.playbackAnchor(near: coordinate, preferredTime: selectedTime, within: metres)
        else { return false }
        selection = .point(time)
        return true
    }

    /// A tap on a moment marker picks that moment; otherwise the route or a dotted stretch.
    private func tapRoute(at point: CGPoint, proxy: MapProxy) {
        let hit = bookmarks.first { bookmark in
            guard let position = bookmark.position,
                  let screen = proxy.convert(.init(latitude: position.latitude, longitude: position.longitude), to: .local)
            else { return false }
            return hypot(screen.x - point.x, screen.y - point.y) <= Metrics.touch / 2
        }
        if let hit {
            selection = .point(hit.timestamp)
        } else {
            select(at: point, proxy: proxy)
        }
    }

    private static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        guard length > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1)
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    private struct Gap {
        let from: CLLocationCoordinate2D
        let to: CLLocationCoordinate2D
        let start: Date
        let end: Date
    }

    /// Stretches between recorded sections, with the times GPS was lost and found again.
    private var gaps: [Gap] {
        zip(route.sections, route.sections.dropFirst()).compactMap { before, after in
            guard let from = before.coordinates.last, let to = after.coordinates.first,
                  let last = before.lastFixID, route.fixes.indices.contains(last),
                  route.fixes.indices.contains(after.id) else { return nil }
            return Gap(from: from, to: to, start: route.fixes[last].timestamp, end: route.fixes[after.id].timestamp)
        }
    }

    private var selectedTime: Date? {
        switch selection {
        case .point(let time): time
        case .gap(let start, _): start
        case nil: nil
        }
    }

    private var selectedCoordinate: CLLocationCoordinate2D? {
        guard case .point(let time) = selection else { return nil }
        return route.playbackCoordinate(at: time)
    }

    private func speed(at time: Date) -> Double? {
        route.fixes.last { $0.timestamp <= time }?.speedKmh ?? route.fixes.first?.speedKmh
    }

    // MARK: Overlays

    private var header: some View {
        HStack(spacing: Spacing.s10) {
            Button(action: onClose) {
                Image(systemName: Icon.back.systemName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.onHud)
                    .frame(width: Metrics.touch, height: Metrics.touch)
                    .background(Palette.hud, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            VStack(alignment: .leading, spacing: 1) {
                Text("Play from a place")
                    .textStyle(.bodyStrong, weight: .bold)
                    .foregroundStyle(Palette.onHud)
                    .accessibilityAddTraits(.isHeader)
                Text("Tap or drag along the route")
                    .textStyle(.label)
                    .foregroundStyle(Palette.onHudMuted)
            }
            .padding(.vertical, Spacing.s8)
            .padding(.horizontal, Spacing.s14)
            .background(Palette.hud, in: .rect(cornerRadius: 16))
        }
    }

    private var legend: some View {
        HStack(spacing: Spacing.s6) {
            if !bookmarks.isEmpty {
                HUDPill {
                    Label("Moment", systemImage: Icon.moment.systemName)
                        .textStyle(.label, weight: .semibold)
                }
            }
            if !gaps.isEmpty {
                HUDPill {
                    HStack(spacing: Spacing.s6) {
                        HStack(spacing: 2) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(Palette.onHudMuted).frame(width: 3, height: 3)
                            }
                        }
                        .accessibilityHidden(true)
                        Text("No GPS")
                            .textStyle(.label, weight: .semibold)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Map key")
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            switch selection {
            case .point(let time):
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(DisplayFormatting.timeWithSeconds(time)) · \(formatSpeed(speed(at: time)))")
                            .font(.custom(FontName.numericSemiBold, size: 22, relativeTo: .title2).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                        Text("\(DisplayFormatting.playbackTime(max(0, time.timeIntervalSince(driveStart)))) into the drive")
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    Spacer(minLength: Spacing.s8)
                    if let viewTitle {
                        InfoChip(text: viewTitle)
                    }
                }
                playButton(time)
                if viewTitle != nil {
                    Text("Plays the view you were watching. Switch views in the player.")
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            case .gap(let start, let end):
                HStack(alignment: .top, spacing: Spacing.s12) {
                    Image(systemName: Icon.gpsOff.systemName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.warning)
                        .frame(width: 40, height: 40)
                        .background(Palette.warningSoft, in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No GPS on this stretch")
                            .font(.custom(FontName.sansBold, size: 19, relativeTo: .title3))
                            .foregroundStyle(Palette.ink)
                        Text("\(DisplayFormatting.timeWithSeconds(start)) – \(DisplayFormatting.timeWithSeconds(end)). The video is complete here; BlackBox just doesn’t know exactly where you were.")
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                playButton(start)
            case nil:
                Text("Tap anywhere on the route to choose where to play from.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .padding(.top, 22)
        .padding(.horizontal, Spacing.s20)
        .padding(.bottom, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl))
    }

    private func playButton(_ time: Date) -> some View {
        Button("Play from \(DisplayFormatting.timeWithSeconds(time))", systemImage: Icon.play.systemName) {
            onPlay(time)
        }
        .buttonStyle(.blackBox(.primary))
    }
}
