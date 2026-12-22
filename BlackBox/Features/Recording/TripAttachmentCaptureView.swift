internal import AVFoundation
import AVKit
import SwiftUI

struct TripAttachmentCaptureView: View {
    @Bindable var model: TripAttachmentCaptureViewModel
    let canEndTrip: Bool
    let onEndTrip: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var rotation: CGFloat = 90

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.s16) {
                switch model.state {
                case .opening:
                    ProgressView("Opening camera…")
                case .failed(let message):
                    ContentUnavailableView("Capture unavailable", systemImage: "camera", description: Text(message))
                case .draft(let draft):
                    TripAttachmentPreview(kind: draft.kind, url: model.draftURL(draft))
                    HStack {
                        Button("Discard", role: .destructive) { resolve(save: false) }
                        Spacer()
                        Button("Save") { resolve(save: true) }
                            .buttonStyle(.borderedProminent)
                    }
                    .disabled(model.isResolvingDraft)
                case .ready, .capturing, .recording, .finishing:
                    TripAttachmentCameraPreview(session: model.camera.session, rotation: $rotation)
                        .clipped()
                        .accessibilityHidden(true)
                    controls
                }
                if let error = model.actionError {
                    Text(error).foregroundStyle(.red)
                }
            }
            .padding(Spacing.s16)
            .navigationTitle(model.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(model.isBusy || model.isResolvingDraft)
                }
                if canEndTrip {
                    ToolbarItem(placement: .primaryAction) {
                        Button("End trip", role: .destructive, action: onEndTrip)
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy || model.isResolvingDraft)
        .task { await model.open() }
        .task {
            let sessionID = ObjectIdentifier(model.camera.session)
            let interruptions = NotificationCenter.default.notifications(named: AVCaptureSession.wasInterruptedNotification)
                .map { notification in notification.object.map { ObjectIdentifier($0 as AnyObject) } }
            for await interruptedID in interruptions {
                guard !Task.isCancelled else { return }
                if interruptedID == sessionID { model.endCapture() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.endCapture() }
        }
        .onDisappear { model.endCapture() }
    }

    @ViewBuilder
    private var controls: some View {
        switch model.state {
        case .ready:
            if model.kind == .video {
                Toggle("Record audio", isOn: $model.includesAudio)
                    .frame(minHeight: Metrics.touch)
            }
            Button(model.kind == .photo ? "Take photo" : "Record short video", systemImage: "camera") {
                model.capture(rotation: rotation)
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: Metrics.touch)
        case .recording(let started):
            TimelineView(.periodic(from: started, by: 1)) { context in
                Text(Duration.seconds(min(TripAttachmentCamera.maximumClipSeconds, max(0, context.date.timeIntervalSince(started)))),
                     format: .time(pattern: .minuteSecond(padMinuteToLength: 2)))
                .monospacedDigit()
                .accessibilityLabel("Clip elapsed time")
            }
            if !model.includesAudio { Text(model.silentReason ?? "Silent clip").font(.caption) }
            Button("Stop clip", systemImage: "stop.fill") { model.stopVideo() }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: Metrics.touch)
        case .capturing, .finishing:
            ProgressView(model.kind == .photo ? "Capturing photo…" : "Preparing clip…")
        default:
            EmptyView()
        }
    }

    private func resolve(save: Bool) {
        Task { if await model.resolveDraft(save: save) { dismiss() } }
    }
}

struct TripAttachmentPreview: View {
    let kind: TripAttachment.Kind
    let url: URL
    @State private var player: AVPlayer?
    @State private var photo: UIImage?
    @State private var photoUnavailable = false

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
                    .aspectRatio(16 / 9, contentMode: .fit)
            } else if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Captured photo")
            } else if photoUnavailable {
                ContentUnavailableView("Photo unavailable", systemImage: "photo")
            } else {
                ProgressView("Loading attachment…")
            }
        }
        .task(id: url) {
            if kind == .video {
                player = AVPlayer(url: url)
            } else {
                if let frame = await TripAttachmentReviewModel.photoThumbnail(from: url, maxPixels: 1800),
                   !Task.isCancelled {
                    photo = UIImage(cgImage: frame)
                } else if !Task.isCancelled {
                    photoUnavailable = true
                }
            }
        }
        .onDisappear { player?.pause() }
    }
}
