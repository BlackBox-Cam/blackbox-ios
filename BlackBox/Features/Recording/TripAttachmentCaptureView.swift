internal import AVFoundation
import AVKit
import SwiftUI

/// Taking a photo or short video on a Trip Only drive, full screen over the trip. The camera
/// fills the screen under the trip clock and sound pills, with the shutter at the bottom; a
/// video shows "0:12 / 0:30" while it records. Then a review: the capture on top, and below it
/// when it was taken, whether it's on the trip's map, and Save to trip, Retake or Discard.
/// If the trip ended while a clip was recording, the review asks whether to keep that clip.
struct TripAttachmentCaptureView: View {
    @Bindable var model: TripAttachmentCaptureViewModel
    /// False once the trip has stopped: the review then asks about a clip cut short.
    let tripIsLive: Bool
    let tripClock: String
    let onEndTrip: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var rotation: CGFloat = 90
    @State private var clipSeconds: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch model.state {
            case .opening:
                ProgressView()
                    .tint(Palette.onFootage)
                    .accessibilityLabel("Opening camera")
            case .failed(let message):
                failed(message)
            case .draft(let draft):
                review(draft)
            case .ready, .capturing, .recording, .finishing:
                camera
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

    // MARK: Camera

    private var camera: some View {
        ZStack {
            TripAttachmentCameraPreview(session: model.camera.session, rotation: $rotation)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                HStack(spacing: Spacing.s8) {
                    Button { dismiss() } label: {
                        Image(systemName: Icon.close.systemName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.onFootage)
                            .frame(width: Metrics.touch, height: Metrics.touch)
                            .background(Palette.footageBadge, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .disabled(model.isBusy)
                    .opacity(model.isBusy ? 0.4 : 1)

                    footagePill(icon: Icon.route.systemName) {
                        Text("Trip \(Text(tripClock).monospacedDigit()) · GPS on")
                    }
                    Spacer(minLength: 0)
                    if model.kind == .video {
                        footagePill(icon: model.includesAudio ? Icon.mic.systemName : Icon.micOff.systemName) {
                            Text(model.includesAudio ? "Sound on" : "Silent")
                        }
                    }
                }
                .padding(.horizontal, Spacing.s16)
                .padding(.top, Spacing.s8)

                Spacer(minLength: 0)

                VStack(spacing: Spacing.s14) {
                    if let silent = model.silentReason {
                        Text(silent)
                            .textStyle(.caption)
                            .foregroundStyle(Palette.onFootage)
                    }
                    if let error = model.actionError {
                        Text(error)
                            .textStyle(.caption)
                            .foregroundStyle(Palette.onFootage)
                    }
                    if case .recording(let started) = model.state {
                        clipTimer(started: started)
                    }
                    ZStack {
                        shutter
                        if tripIsLive && !model.isBusy {
                            HStack {
                                Button("End trip", action: onEndTrip)
                                    .textStyle(.caption, weight: .bold)
                                    .foregroundStyle(Palette.onFootage)
                                    .padding(.horizontal, Spacing.s14)
                                    .frame(minHeight: Metrics.touch)
                                    .background(Palette.footageBadge, in: .capsule)
                                    .buttonStyle(.plain)
                                Spacer()
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.s20)
                .padding(.top, 80)
                .padding(.bottom, Spacing.s24)
                .frame(maxWidth: .infinity)
                .background {
                    LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func footagePill<Label: View>(icon: String, @ViewBuilder label: () -> Label) -> some View {
        HStack(spacing: Spacing.s6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .accessibilityHidden(true)
            label()
        }
        .textStyle(.caption, weight: .semibold)
        .foregroundStyle(Palette.onFootage)
        .padding(.horizontal, Spacing.s12)
        .frame(height: 32)
        .background(Palette.footageBadge, in: .capsule)
        .accessibilityElement(children: .combine)
    }

    private func clipTimer(started: Date) -> some View {
        TimelineView(.periodic(from: started, by: 1)) { context in
            let elapsed = min(TripAttachmentCamera.maximumClipSeconds, max(0, context.date.timeIntervalSince(started)))
            HStack(spacing: Spacing.s6) {
                Circle()
                    .fill(Palette.onFootage)
                    .frame(width: 8, height: 8)
                Text("\(Self.clock(elapsed)) \(Text("/ \(Self.clock(TripAttachmentCamera.maximumClipSeconds))").fontWeight(.medium).foregroundStyle(Palette.onFootage.opacity(0.8)))")
                    .font(Typography.button.font(weight: .bold))
                    .monospacedDigit()
            }
            .foregroundStyle(Palette.onFootage)
            .padding(.horizontal, Spacing.s12)
            .padding(.vertical, Spacing.s6)
            .background(Palette.record, in: .capsule)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clip \(Int(elapsed)) seconds of 30")
        }
    }

    private var shutter: some View {
        Button {
            switch model.state {
            case .ready: model.capture(rotation: rotation)
            case .recording, .capturing: if model.kind == .video { model.stopVideo() }
            default: break
            }
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(Palette.onFootage, lineWidth: 4)
                switch model.state {
                case .recording:
                    stopSquare
                case .capturing where model.kind == .video:
                    stopSquare
                case .capturing, .finishing:
                    ProgressView()
                        .tint(Palette.onFootage)
                default:
                    Circle()
                        .fill(model.kind == .photo ? Palette.onFootage : Palette.record)
                        .padding(8)
                }
            }
            .frame(width: 84, height: 84)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(model.state.isFinishingOrPhoto(kind: model.kind))
        .accessibilityLabel(shutterLabel)
    }

    private var stopSquare: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(Palette.record)
            .frame(width: 30, height: 30)
    }

    private var shutterLabel: String {
        switch model.state {
        case .recording: "Stop recording the clip"
        case .capturing, .finishing: model.kind == .photo ? "Taking photo" : "Finishing clip"
        default: model.kind == .photo ? "Take photo" : "Record short video"
        }
    }

    private static func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond))
    }

    // MARK: Review

    private func review(_ draft: TripAttachment) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                TripAttachmentPreview(kind: draft.kind, url: model.draftURL(draft), fills: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .ignoresSafeArea(edges: .top)

                footagePill(icon: draft.kind == .photo ? "camera" : Icon.camera.systemName) {
                    if draft.kind == .video, let clipSeconds {
                        Text("Video \(Text(Self.clock(clipSeconds)).monospacedDigit())")
                    } else {
                        Text(draft.kind == .photo ? "Photo" : "Video")
                    }
                }
                .padding(.horizontal, Spacing.s16)
                .padding(.top, Spacing.s8)
            }

            VStack(alignment: .leading, spacing: Spacing.s12) {
                if tripIsLive || draft.kind == .photo {
                    captureDetails(draft)
                } else {
                    cutShortDetails
                }

                if let error = model.actionError {
                    Text(error)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.record)
                }

                Spacer(minLength: Spacing.s8)

                Button(tripIsLive || draft.kind == .photo ? "Save to trip" : "Keep clip") { resolve(save: true) }
                    .buttonStyle(.blackBox(.primary))

                if model.canRetake && tripIsLive {
                    HStack(spacing: Spacing.s10) {
                        Button("Retake") { Task { await model.retake() } }
                            .buttonStyle(.blackBox(.secondary))
                        Button("Discard") { resolve(save: false) }
                            .buttonStyle(.blackBox(.secondary))
                    }
                } else {
                    Button("Discard") { resolve(save: false) }
                        .buttonStyle(.blackBox(.secondary))
                }
            }
            .disabled(model.isResolvingDraft)
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s24)
            .padding(.bottom, Spacing.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl)
                    .fill(Palette.surface)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .task(id: draft.id) {
            guard draft.kind == .video else { return }
            let asset = AVURLAsset(url: model.draftURL(draft))
            if let duration = try? await asset.load(.duration), !Task.isCancelled {
                clipSeconds = duration.seconds
            }
        }
    }

    private func captureDetails(_ draft: TripAttachment) -> some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: Icon.gps.systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 40, height: 40)
                .background(Palette.accentSoft, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.capturedAt.map(DisplayFormatting.timeWithSeconds) ?? draft.kind.title)
                    .font(.custom(FontName.numericSemiBold, size: 17, relativeTo: .headline))
                    .foregroundStyle(Palette.ink)
                Text(draft.placement == nil
                     ? "No GPS yet · you can place it on the map later"
                     : "Added to this trip’s map")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var cutShortDetails: some View {
        VStack(alignment: .leading, spacing: Spacing.s4) {
            Text("Your trip ended during a clip")
                .font(.custom(FontName.sansBold, size: 20, relativeTo: .title3))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(clipSeconds.map { "BlackBox kept the \(Int($0.rounded())) seconds you took. Add it to this trip?" }
                 ?? "BlackBox kept the part you took. Add it to this trip?")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Failure

    private func failed(_ message: String) -> some View {
        VStack(spacing: Spacing.s14) {
            Image(systemName: Icon.cameraOff.systemName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Palette.onFootage)
                .accessibilityHidden(true)
            Text("Capture unavailable")
                .textStyle(.headline)
                .foregroundStyle(Palette.onFootage)
            Text(message)
                .textStyle(.caption)
                .foregroundStyle(Palette.onFootage.opacity(0.8))
                .multilineTextAlignment(.center)
            Button("Back to trip") { dismiss() }
                .buttonStyle(.blackBox(.secondary, compact: true))
        }
        .padding(Spacing.s24)
    }

    private func resolve(save: Bool) {
        Task { if await model.resolveDraft(save: save) { dismiss() } }
    }
}

private extension TripAttachmentCaptureViewModel.State {
    /// The shutter waits while a clip finishes or a photo is being taken.
    func isFinishingOrPhoto(kind: TripAttachment.Kind) -> Bool {
        switch self {
        case .finishing: true
        case .capturing: kind == .photo
        default: false
        }
    }
}

struct TripAttachmentPreview: View {
    let kind: TripAttachment.Kind
    let url: URL
    /// Fills its frame (cropping) instead of fitting inside it.
    var fills = false
    @State private var player: AVPlayer?
    @State private var photo: UIImage?
    @State private var photoUnavailable = false

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
                    .aspectRatio(fills ? nil : 16 / 9, contentMode: .fit)
            } else if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .aspectRatio(contentMode: fills ? .fill : .fit)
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
