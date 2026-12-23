import MapKit
import SwiftUI

/// A Trip Only capture full screen: swipe between captures under a "1 of 4" pill, with when it
/// was taken, where it is on the route, and Share or Delete below. A draft offers Save to trip
/// or Discard instead.
struct TripMediaViewer: View {
    let review: TripAttachmentReviewModel
    let route: RecordedRoute?
    let onShare: (ShareConfirmationItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentID: UUID?
    @State private var confirmsDeletion = false
    @State private var isWorking = false

    init(review: TripAttachmentReviewModel, startID: UUID, route: RecordedRoute?,
         onShare: @escaping (ShareConfirmationItem) -> Void) {
        self.review = review
        self.route = route
        self.onShare = onShare
        _currentID = State(initialValue: startID)
    }

    private var items: [TripAttachment] { review.attachments }
    private var current: TripAttachment? { items.first { $0.id == currentID } ?? items.first }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                TabView(selection: $currentID) {
                    ForEach(items) { item in
                        TripAttachmentPreview(kind: item.kind, url: review.store.file(for: item), fills: item.kind == .photo)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            .tag(Optional(item.id))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea(edges: .top)

                if let current {
                    panel(current)
                }
            }

            HStack {
                Button { dismiss() } label: {
                    Image(systemName: Icon.back.systemName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.onFootage)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .background(Palette.footageBadge, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to trip")
                .disabled(isWorking)

                Spacer()

                if let current, let index = items.firstIndex(where: { $0.id == current.id }), items.count > 1 {
                    Text("\(index + 1) of \(items.count)")
                        .textStyle(.caption, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(Palette.onFootage)
                        .padding(.horizontal, Spacing.s12)
                        .frame(height: 32)
                        .background(Palette.footageBadge, in: .capsule)
                }
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.top, Spacing.s8)
        }
        .confirmationDialog(
            "Delete this \(current?.kind == .video ? "video" : "photo")?",
            isPresented: $confirmsDeletion,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { resolve(save: false) }
        } message: {
            Text("The trip and its other captures stay.")
        }
        .onChange(of: items.map(\.id)) { _, ids in
            if ids.isEmpty { dismiss() }
            else if let currentID, !ids.contains(currentID) { self.currentID = ids.first }
        }
    }

    private func panel(_ item: TripAttachment) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title(item))
                    .font(.custom(FontName.numericSemiBold, size: 19, relativeTo: .title3))
                    .foregroundStyle(Palette.ink)
                Text(placeLine(item))
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            .accessibilityElement(children: .combine)

            if let placement = item.placement {
                placementMap(item, placement: placement)
            }

            if let error = review.error {
                Text(error)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.record)
            }

            if item.state == .draft {
                Button("Save to trip") { resolve(save: true) }
                    .buttonStyle(.blackBox(.primary))
                Button("Discard") { resolve(save: false) }
                    .buttonStyle(.blackBox(.secondary))
            } else {
                HStack(spacing: Spacing.s10) {
                    Button {
                        isWorking = true
                        Task {
                            onShare(await review.shareItem(item))
                            isWorking = false
                        }
                    } label: {
                        Label("Share", systemImage: Icon.share.systemName)
                    }
                    .buttonStyle(.blackBox(.secondary))
                    Button(role: .destructive) { confirmsDeletion = true } label: {
                        Label(item.kind == .video ? "Delete video" : "Delete photo", systemImage: Icon.trash.systemName)
                    }
                    .buttonStyle(.blackBox(.destructive))
                }
                Text("Deleting a capture keeps the trip and its other captures.")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(maxWidth: .infinity)
            }
        }
        .disabled(isWorking)
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s20)
        .padding(.bottom, Spacing.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl)
                .fill(Palette.surface)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func placementMap(_ item: TripAttachment, placement: TripAttachment.Placement) -> some View {
        let coordinate = CLLocationCoordinate2D(latitude: placement.latitude, longitude: placement.longitude)
        return Map(
            position: .constant(.region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 900, longitudinalMeters: 900))),
            interactionModes: []
        ) {
            ForEach(route?.sections ?? []) { section in
                MapPolyline(coordinates: section.coordinates).stroke(Palette.accent, lineWidth: 4)
            }
            Annotation("", coordinate: coordinate) {
                TripCapturePin(kind: item.kind, isSelected: true)
            }
            .annotationTitles(.hidden)
        }
        .mapControlVisibility(.hidden)
        .frame(height: 110)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .id(item.id)
        .accessibilityHidden(true)
    }

    private func title(_ item: TripAttachment) -> String {
        guard let captured = item.capturedAt else { return item.kind.title }
        return "\(item.kind.title) · \(DisplayFormatting.timeWithSeconds(captured))"
    }

    private func placeLine(_ item: TripAttachment) -> String {
        if item.state == .draft { return "Not saved to the trip yet" }
        switch item.placement?.origin {
        case .capture: return "Where you took it, from GPS"
        case .manual: return "Placed by you on the route"
        case nil: return "No location · there was no GPS fix then"
        }
    }

    private func resolve(save: Bool) {
        guard !isWorking, let item = current else { return }
        isWorking = true
        Task {
            _ = await review.resolve(item, save: save)
            isWorking = false
        }
    }
}

/// "Place this photo": the route full screen, with where you were around the capture's time
/// highlighted and a pin you move by tapping the route. Place here saves it as placed by you.
struct TripPlaceCaptureScreen: View {
    let item: TripAttachment
    let url: URL
    let route: RecordedRoute
    let onPlace: (RecordedRoute.Fix) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var candidate: RecordedRoute.Fix?
    @State private var isSaving = false
    @State private var cameraRevision = 0

    /// Fixes within this many seconds of the capture count as "around that time".
    private static let window: TimeInterval = 120

    var body: some View {
        ZStack(alignment: .top) {
            MapReader { proxy in
                Map(initialPosition: .region(route.region)) {
                    ForEach(route.sections) { section in
                        MapPolyline(coordinates: section.coordinates).stroke(Palette.accent.opacity(0.55), lineWidth: 4)
                    }
                    if nearby.count > 1 {
                        MapPolyline(coordinates: nearby.map(\.coordinate)).stroke(Palette.warning, lineWidth: 8)
                    }
                    if let candidate {
                        Annotation("Pin", coordinate: candidate.coordinate) {
                            TripCapturePin(kind: item.kind, isSelected: true)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapControlVisibility(.hidden)
                .onTapGesture { point in movePin(to: point, proxy: proxy) }
                .onMapCameraChange(frequency: .continuous) { cameraRevision &+= 1 }
                .overlay {
                    RouteScrubOverlay(
                        proxy: proxy, lines: route.sections.map(\.coordinates), cameraRevision: cameraRevision,
                        onScrub: { movePin(to: $0, proxy: proxy) },
                        onTap: { movePin(to: $0, proxy: proxy) }
                    )
                }
                .accessibilityLabel("Your route")
            }
            .ignoresSafeArea()

            HStack(spacing: Spacing.s10) {
                Button { dismiss() } label: {
                    Image(systemName: Icon.close.systemName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.onHud)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .background(Palette.hud, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")

                VStack(alignment: .leading, spacing: 1) {
                    Text("Place this \(item.kind == .video ? "video" : "photo")")
                        .textStyle(.bodyStrong, weight: .bold)
                        .foregroundStyle(Palette.onHud)
                    Text("Drag along your route to move the pin")
                        .textStyle(.label)
                        .foregroundStyle(Palette.onHudMuted)
                }
                .padding(.horizontal, Spacing.s14)
                .padding(.vertical, Spacing.s8)
                .background(Palette.hud, in: .rect(cornerRadius: 16))
                .accessibilityElement(children: .combine)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.top, Spacing.s8)

            VStack {
                Spacer()
                panel
            }
        }
        .onAppear {
            if candidate == nil { candidate = nearestInTime ?? route.fixes.first }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            HStack(spacing: Spacing.s12) {
                TripCaptureThumbnail(item: item, url: url)
                    .frame(width: 64, height: 64)
                    .clipShape(.rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.custom(FontName.numericSemiBold, size: 17, relativeTo: .headline))
                        .foregroundStyle(Palette.ink)
                    Text(nearby.count > 1
                         ? "There was no GPS fix then. The highlighted stretch is where you were around that time."
                         : "There was no GPS fix then. Put it where you think you were.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)

            Label("It will show as “placed by you” on the map.", systemImage: Icon.info.systemName)
                .textStyle(.label)
                .foregroundStyle(Palette.inkMuted)

            Button("Place here") {
                guard let candidate else { return }
                isSaving = true
                Task {
                    if await onPlace(candidate) { dismiss() }
                    isSaving = false
                }
            }
            .buttonStyle(.blackBox(.primary))
            .disabled(candidate == nil || isSaving)

            Button("Leave without a place") { dismiss() }
                .buttonStyle(.blackBox(.ghost))
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s20)
        .padding(.bottom, Spacing.s16)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl)
                .fill(Palette.surface)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func movePin(to point: CGPoint, proxy: MapProxy) {
        guard let coordinate = proxy.convert(point, from: .local),
              let fix = route.nearestFix(to: coordinate), fix.id != candidate?.id else { return }
        candidate = fix
    }

    private var title: String {
        guard let captured = item.capturedAt else { return item.kind.title }
        return "\(item.kind.title) · \(DisplayFormatting.timeWithSeconds(captured))"
    }

    private var nearby: [RecordedRoute.Fix] {
        guard let captured = item.capturedAt else { return [] }
        return route.fixes.filter { abs($0.timestamp.timeIntervalSince(captured)) <= Self.window }
    }

    private var nearestInTime: RecordedRoute.Fix? {
        guard let captured = item.capturedAt else { return nil }
        return route.fixes.min { abs($0.timestamp.timeIntervalSince(captured)) < abs($1.timestamp.timeIntervalSince(captured)) }
    }
}
