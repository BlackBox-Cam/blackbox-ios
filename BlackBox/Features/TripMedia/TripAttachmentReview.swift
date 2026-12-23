internal import AVFoundation
import MapKit
import SwiftUI

/// "Captures · 4" on a Trip Only drive's summary and detail: the route with a pin for each
/// placed capture, a strip of captures in the order they were taken, and a line for the chosen
/// one with Open, Play, Place or Review. Opening a capture shows it full screen.
struct TripAttachmentReview: View {
    @State private var model: TripAttachmentReviewModel
    @State private var localSelectedID: UUID?
    /// Set when the route map above shares the selection.
    private var sharedSelectedID: Binding<UUID?>?
    /// Off when the summary's route map already shows the capture pins.
    private var showsMap = true
    @State private var viewing: ViewerRequest?
    @State private var placing: TripAttachment?
    @State private var pendingShare: ShareConfirmationItem?
    let routeModel: RecordedRouteViewModel
    let onShare: (ShareConfirmationItem) -> Void

    private struct ViewerRequest: Identifiable {
        let id: UUID
    }

    init(
        sessionID: String, store: TripAttachmentStore, routeModel: RecordedRouteViewModel,
        onShare: @escaping (ShareConfirmationItem) -> Void
    ) {
        _model = State(initialValue: TripAttachmentReviewModel(sessionID: sessionID, store: store))
        self.routeModel = routeModel
        self.onShare = onShare
    }

    /// For the Trip saved page: the summary owns the captures and the selection, and its route
    /// card draws the pins.
    init(
        model: TripAttachmentReviewModel, selectedID: Binding<UUID?>, routeModel: RecordedRouteViewModel,
        onShare: @escaping (ShareConfirmationItem) -> Void
    ) {
        _model = State(initialValue: model)
        sharedSelectedID = selectedID
        showsMap = false
        self.routeModel = routeModel
        self.onShare = onShare
    }

    private var selectedID: UUID? {
        get { sharedSelectedID?.wrappedValue ?? localSelectedID }
        nonmutating set {
            if let sharedSelectedID { sharedSelectedID.wrappedValue = newValue } else { localSelectedID = newValue }
        }
    }

    var body: some View {
        Group {
            if !model.attachments.isEmpty || model.error != nil {
                VStack(alignment: .leading, spacing: Spacing.s10) {
                    if showsMap && !pins.isEmpty {
                        attachmentMap
                    }

                    HStack(alignment: .firstTextBaseline) {
                        Text("Captures · \(model.attachments.count)")
                            .textStyle(.bodyStrong)
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text("In the order you took them")
                            .textStyle(.label)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .padding(.horizontal, Spacing.s16)
                    .padding(.top, showsMap && !pins.isEmpty ? Spacing.s4 : Spacing.s14)

                    ScrollView(.horizontal) {
                        HStack(spacing: Spacing.s10) {
                            ForEach(model.attachments) { item in
                                captureButton(item)
                            }
                        }
                        .padding(.horizontal, Spacing.s16)
                    }
                    .scrollIndicators(.hidden)

                    if let selected {
                        selectedLine(selected)
                            .padding(.horizontal, Spacing.s16)
                    }

                    if let error = model.error {
                        Text(error)
                            .textStyle(.caption)
                            .foregroundStyle(Palette.record)
                            .padding(.horizontal, Spacing.s16)
                    }
                }
                .padding(.bottom, Spacing.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .clipShape(.rect(cornerRadius: Radius.lg))
            }
        }
        .task(id: model.sessionID) { await model.load() }
        .fullScreenCover(item: $viewing, onDismiss: shareAfterDismissal) { request in
            TripMediaViewer(
                review: model,
                startID: request.id,
                route: route,
                onShare: { share in
                    pendingShare = share
                    viewing = nil
                }
            )
        }
        .fullScreenCover(item: $placing) { item in
            if let route {
                TripPlaceCaptureScreen(item: item, url: model.store.file(for: item), route: route) { fix in
                    await model.place(item, at: fix)
                }
            }
        }
    }

    // MARK: Selection

    private var selected: TripAttachment? {
        model.attachments.first { $0.id == selectedID } ?? model.attachments.first
    }

    private func captureButton(_ item: TripAttachment) -> some View {
        let isSelected = item.id == selected?.id
        return Button {
            selectedID = item.id
        } label: {
            VStack(spacing: 5) {
                TripCaptureThumbnail(item: item, url: model.store.file(for: item))
                    .frame(width: 70, height: 70)
                    .clipShape(.rect(cornerRadius: Radius.md))
                    .overlay(alignment: .topLeading) {
                        if item.state == .draft {
                            FootageBadge(text: "Draft")
                                .padding(4)
                        } else if item.placement == nil {
                            Image(systemName: Icon.gpsOff.systemName)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Palette.warning)
                                .frame(width: 22, height: 22)
                                .background(Palette.footageBadge, in: .circle)
                                .padding(4)
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.md)
                            .strokeBorder(Palette.accent, lineWidth: isSelected ? 3 : 0)
                    }
                Text(item.capturedAt.map(DisplayFormatting.timeOfDay) ?? "--")
                    .textStyle(.label)
                    .monospacedDigit()
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(width: 70)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle(item))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func selectedLine(_ item: TripAttachment) -> some View {
        HStack(spacing: Spacing.s10) {
            Text(line(for: item))
                .textStyle(.caption)
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: { act(on: item) }) {
                Text(actionTitle(for: item))
                    .textStyle(.caption, weight: .bold)
                    .foregroundStyle(Palette.onAccent)
                    .padding(.horizontal, Spacing.s14)
                    .frame(height: 36)
                    .background(Palette.accent, in: .capsule)
                    .frame(minHeight: Metrics.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, Spacing.s12)
        .padding(.trailing, Spacing.s8)
        .padding(.vertical, 2)
        .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.md))
    }

    private func line(for item: TripAttachment) -> String {
        let time = item.capturedAt.map(DisplayFormatting.timeOfDay).map { " at \($0)" } ?? ""
        let base = "\(item.kind.title)\(time)"
        if item.state == .draft { return "\(base) · not saved to the trip yet" }
        if item.placement == nil {
            return canPlace ? "\(base) · no GPS fix. Place it on the route?" : "\(base) · no GPS fix"
        }
        return item.placement?.origin == .manual ? "\(base) · placed by you" : base
    }

    private func actionTitle(for item: TripAttachment) -> String {
        if item.state == .draft { return "Review" }
        if item.placement == nil && canPlace { return "Place" }
        return item.kind == .video ? "Play" : "Open"
    }

    private func act(on item: TripAttachment) {
        if item.state == .saved && item.placement == nil && canPlace {
            placing = item
        } else {
            viewing = ViewerRequest(id: item.id)
        }
    }

    private var canPlace: Bool { !(route?.fixes.isEmpty ?? true) }

    private func accessibilityTitle(_ item: TripAttachment) -> String {
        var parts = [item.kind.title]
        if let captured = item.capturedAt { parts.append(DisplayFormatting.timeOfDay(captured)) }
        if item.state == .draft { parts.append("Draft") } else if item.placement == nil { parts.append("No location") }
        return parts.joined(separator: ", ")
    }

    // MARK: Map

    private var route: RecordedRoute? {
        if case .loaded(let route) = routeModel.route { return route }
        return nil
    }

    private var pins: [TripAttachment] {
        model.attachments.filter { $0.state == .saved && $0.placement != nil }
    }

    private var attachmentMap: some View {
        let region = route?.region ?? MKCoordinateRegion(
            center: pins[0].placement.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                ?? CLLocationCoordinate2D(),
            latitudinalMeters: 1500, longitudinalMeters: 1500
        )
        return Map(initialPosition: .region(region)) {
            ForEach(route?.sections ?? []) { section in
                MapPolyline(coordinates: section.coordinates).stroke(Palette.accent, lineWidth: 4)
            }
            ForEach(pins) { item in
                if let placement = item.placement {
                    Annotation(
                        accessibilityTitle(item),
                        coordinate: CLLocationCoordinate2D(latitude: placement.latitude, longitude: placement.longitude)
                    ) {
                        TripCapturePin(kind: item.kind, isSelected: item.id == selected?.id) {
                            selectedID = item.id
                        }
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapControlVisibility(.hidden)
        .frame(height: 210)
    }

    private func shareAfterDismissal() {
        guard let item = pendingShare else { return }
        pendingShare = nil
        onShare(item)
    }
}

/// A capture's spot on a map: a small camera badge, larger and accented when chosen.
struct TripCapturePin: View {
    let kind: TripAttachment.Kind
    var isSelected = false
    var action: (() -> Void)?

    var body: some View {
        let size: CGFloat = isSelected ? 34 : 26
        let badge = Image(systemName: kind == .photo ? "camera.fill" : "video.fill")
            .font(.system(size: isSelected ? 14 : 11, weight: .bold))
            .foregroundStyle(isSelected ? Palette.onAccent : Palette.ink)
            .frame(width: size, height: size)
            .background(isSelected ? Palette.accent : Palette.surface, in: .circle)
            .overlay(Circle().strokeBorder(Palette.surface, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        if let action {
            Button(action: action) {
                badge.frame(width: Metrics.touch, height: Metrics.touch).contentShape(.circle)
            }
            .buttonStyle(.plain)
        } else {
            badge
        }
    }
}

/// A capture's still: the photo, or a frame from the clip with its length.
struct TripCaptureThumbnail: View {
    let item: TripAttachment
    let url: URL
    @State private var thumbnail: UIImage?
    @State private var seconds: Double?

    var body: some View {
        ZStack {
            Palette.camera
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: item.kind == .photo ? "photo" : "film")
                    .foregroundStyle(Palette.onFootage.opacity(0.6))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if item.kind == .video, let seconds {
                FootageBadge(text: Duration.seconds(seconds.rounded()).formatted(.time(pattern: .minuteSecond)), isNumeric: true)
                    .padding(4)
            }
        }
        .accessibilityHidden(true)
        .task(id: item.id) {
            if item.kind == .photo {
                if let frame = await TripAttachmentReviewModel.photoThumbnail(from: url, maxPixels: 240),
                   !Task.isCancelled { thumbnail = UIImage(cgImage: frame) }
            } else {
                if let bytes = try? await VideoFrameGenerator.jpegData(from: url), !Task.isCancelled {
                    thumbnail = UIImage(data: bytes)
                }
                if let duration = try? await AVURLAsset(url: url).load(.duration), !Task.isCancelled {
                    seconds = duration.seconds
                }
            }
        }
    }
}
