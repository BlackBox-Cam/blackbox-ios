import MapKit
import SwiftUI

struct TripAttachmentDetail: View {
    let item: TripAttachment
    let review: TripAttachmentReviewModel
    let route: RecordedRoute?
    let onShare: (ShareConfirmationItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showsPlacement = false
    @State private var confirmsDeletion = false
    @State private var isWorking = false

    private var current: TripAttachment { review.attachments.first { $0.id == item.id } ?? item }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.s16) {
                    TripAttachmentPreview(kind: item.kind, url: review.store.file(for: item))
                    if let date = item.capturedAt {
                        Text(date, format: .dateTime.day().month().hour().minute().second())
                    }
                    if current.state == .draft {
                        Text("Draft").font(.headline)
                        HStack {
                            Button("Discard", role: .destructive) { resolve(save: false) }
                            Spacer()
                            Button("Save") { resolve(save: true) }.buttonStyle(.borderedProminent)
                        }
                    } else {
                        if current.placement == nil, let route, !route.fixes.isEmpty {
                            Button("Place on recorded route", systemImage: "mappin") { showsPlacement = true }
                                .frame(minHeight: Metrics.touch)
                        } else if current.placement?.origin == .manual {
                            Text("Manually placed").font(.caption)
                        } else if current.placement == nil {
                            Text("Unplaced").font(.caption)
                        }
                        HStack {
                            Button("Delete", role: .destructive) { confirmsDeletion = true }
                            Spacer()
                            Button("Share", systemImage: "square.and.arrow.up") {
                                isWorking = true
                                Task { onShare(await review.shareItem(current)); isWorking = false }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    if let error = review.error { Text(error).font(.caption).foregroundStyle(.red) }
                }
                .padding(Spacing.s16)
                .disabled(isWorking)
            }
            .navigationTitle(item.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(isWorking)
                }
            }
            .confirmationDialog("Delete this attachment?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { resolve(save: false) }
            }
            .sheet(isPresented: $showsPlacement) {
                if let route {
                    TripAttachmentPlacementPicker(route: route) { fix in
                        let placed = await review.place(current, at: fix)
                        if placed { showsPlacement = false }
                    }
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
    }

    private func resolve(save: Bool) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            if await review.resolve(current, save: save) { dismiss() }
            isWorking = false
        }
    }
}

private struct TripAttachmentPlacementPicker: View {
    let route: RecordedRoute
    let onPlace: (RecordedRoute.Fix) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var candidate: RecordedRoute.Fix?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            VStack {
                MapReader { proxy in
                    Map(initialPosition: .region(route.region)) {
                        ForEach(route.sections) { section in
                            MapPolyline(coordinates: section.coordinates).stroke(.tint, lineWidth: 3)
                        }
                        if let candidate {
                            Marker("Selected recorded point", coordinate: candidate.coordinate)
                        }
                    }
                    .onTapGesture { point in
                        guard let coordinate = proxy.convert(point, from: .local) else { return }
                        candidate = route.nearestFix(to: coordinate)
                    }
                    .accessibilityLabel("Recorded route")
                }
                HStack {
                    Button("Previous point", systemImage: "chevron.left") { step(-1) }
                        .labelStyle(.iconOnly)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                    Spacer()
                    if let candidate { Text(candidate.timestamp, format: .dateTime.hour().minute().second()) }
                    else { Text("Choose a recorded point").font(.caption) }
                    Spacer()
                    Button("Next point", systemImage: "chevron.right") { step(1) }
                        .labelStyle(.iconOnly)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                }
                .padding(.horizontal)
                Button("Place attachment") {
                    guard let candidate else { return }
                    isSaving = true
                    Task { await onPlace(candidate); isSaving = false }
                }
                .buttonStyle(.borderedProminent)
                .disabled(candidate == nil || isSaving)
                .padding(.bottom)
            }
            .navigationTitle("Place on route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func step(_ offset: Int) {
        guard !route.fixes.isEmpty else { return }
        let current = route.fixes.firstIndex { $0.id == candidate?.id } ?? (offset > 0 ? -1 : route.fixes.count)
        candidate = route.fixes[min(max(current + offset, 0), route.fixes.count - 1)]
    }
}
