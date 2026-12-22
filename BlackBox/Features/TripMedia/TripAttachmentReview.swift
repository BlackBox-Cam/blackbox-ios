import MapKit
import SwiftUI

struct TripAttachmentReview: View {
    @State private var model: TripAttachmentReviewModel
    @State private var selected: TripAttachment?
    @State private var pendingShare: ShareConfirmationItem?
    let routeModel: RecordedRouteViewModel
    let onShare: (ShareConfirmationItem) -> Void

    init(
        sessionID: String, store: TripAttachmentStore, routeModel: RecordedRouteViewModel,
        onShare: @escaping (ShareConfirmationItem) -> Void
    ) {
        _model = State(initialValue: TripAttachmentReviewModel(sessionID: sessionID, store: store))
        self.routeModel = routeModel
        self.onShare = onShare
    }

    var body: some View {
        Group {
            if !model.attachments.isEmpty || model.error != nil {
                VStack(alignment: .leading, spacing: Spacing.s10) {
                    Text("Trip media").font(.headline).accessibilityAddTraits(.isHeader)
                    let annotations = pins
                    if let first = annotations.first {
                        let region = route?.region ?? MKCoordinateRegion(
                            center: first.coordinate.mapCoordinate,
                            latitudinalMeters: 1500, longitudinalMeters: 1500
                        )
                        attachmentMap(region: region, sections: route?.sections ?? [], annotations: annotations)
                    }
                    LazyVStack(spacing: Spacing.s4) {
                        ForEach(model.attachments) { attachment in
                            Button {
                                selected = attachment
                            } label: {
                                TripAttachmentRow(item: attachment, url: model.store.file(for: attachment))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if let error = model.error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                .cardStyle()
            }
        }
        .task(id: model.sessionID) { await model.load() }
        .sheet(item: $selected, onDismiss: shareAfterDismissal) { item in
            TripAttachmentDetail(
                item: item, review: model, route: route,
                onShare: { share in
                    pendingShare = share
                    selected = nil
                }
            )
        }
    }

    private var route: RecordedRoute? {
        if case .loaded(let route) = routeModel.route { return route }
        return nil
    }

    private struct Coordinate: Hashable {
        let latitude: Double
        let longitude: Double

        var mapCoordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    private var pins: [(coordinate: Coordinate, attachments: [TripAttachment])] {
        let placed = model.attachments.filter { $0.state == .saved && $0.placement != nil }
        return Dictionary(grouping: placed) { item in
            Coordinate(latitude: item.placement?.latitude ?? 0, longitude: item.placement?.longitude ?? 0)
        }
        .map { ($0.key, $0.value) }
        .sorted { ($0.attachments.first?.id.uuidString ?? "") < ($1.attachments.first?.id.uuidString ?? "") }
    }

    private func attachmentMap(
        region: MKCoordinateRegion,
        sections: [RecordedRoute.Section],
        annotations: [(coordinate: Coordinate, attachments: [TripAttachment])]
    ) -> some View {
        Map(initialPosition: .region(region)) {
            ForEach(sections) { section in
                MapPolyline(coordinates: section.coordinates).stroke(.tint, lineWidth: 3)
            }
            ForEach(annotations, id: \.coordinate) { pin in
                Annotation("Trip media", coordinate: pin.coordinate.mapCoordinate) {
                    Menu {
                        ForEach(pin.attachments) { attachment in
                            Button(mediaTitle(attachment)) { selected = attachment }
                        }
                    } label: {
                        Label("Trip media at this point", systemImage: "camera.fill")
                            .labelStyle(.iconOnly)
                            .frame(width: Metrics.touch, height: Metrics.touch)
                            .background(.regularMaterial, in: .circle)
                    }
                }
            }
        }
        .frame(height: 190)
        .clipShape(.rect(cornerRadius: Radius.md))
    }

    private func mediaTitle(_ item: TripAttachment) -> String {
        guard let captured = item.capturedAt else { return item.kind.title }
        return "\(item.kind.title) · \(captured.formatted(date: .omitted, time: .standard))"
    }

    private func shareAfterDismissal() {
        guard let item = pendingShare else { return }
        pendingShare = nil
        onShare(item)
    }
}

private struct TripAttachmentRow: View {
    let item: TripAttachment
    let url: URL
    @State private var thumbnail: UIImage?

    var body: some View {
        HStack(spacing: Spacing.s10) {
            ZStack {
                Palette.surfaceControl
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Image(systemName: item.kind == .photo ? "photo" : "film")
                }
            }
            .frame(width: 56, height: 44)
            .clipShape(.rect(cornerRadius: Radius.md))
            .accessibilityHidden(true)

            VStack(alignment: .leading) {
                Text(item.kind.title).font(.subheadline.bold())
                if let date = item.capturedAt {
                    Text(date, format: .dateTime.hour().minute().second()).font(.caption)
                }
            }
            Spacer()
            if item.state == .draft { Text("Draft").font(.caption) }
            else if item.placement == nil { Text("Unplaced").font(.caption) }
            Image(systemName: "chevron.right").accessibilityHidden(true)
        }
        .frame(minHeight: Metrics.touch)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .task(id: item.id) {
            if item.kind == .photo {
                if let frame = await TripAttachmentReviewModel.photoThumbnail(from: url, maxPixels: 160),
                   !Task.isCancelled { thumbnail = UIImage(cgImage: frame) }
            } else if let bytes = try? await VideoFrameGenerator.jpegData(from: url), !Task.isCancelled {
                thumbnail = UIImage(data: bytes)
            }
        }
    }
}
