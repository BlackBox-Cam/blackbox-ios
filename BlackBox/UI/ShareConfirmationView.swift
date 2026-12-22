import SwiftUI

struct ShareConfirmationItem: Identifiable, Hashable {
    let source: ShareSource
    let fileName: String
    let durationSeconds: Double
    let fileSizeBytes: Int64
    var videoLocationEnabled: Bool?
    var audioIncluded: Bool?
    var attachmentKind: TripAttachment.Kind?

    var id: String {
        switch source {
        case .tripExport(let request):
            return "trip-export-\(request.sessionID)-\(request.format.rawValue)"
        case .file(let url):
            return "file-\(url.path())"
        case .session(let sessionId):
            return "session-\(sessionId)"
        case .cameraView(let sessionId, let role):
            return "session-\(sessionId)-\(role.rawValue)"
        }
    }

    var isLargeFileWarningRequired: Bool {
        fileSizeBytes > 50 * 1_048_576
    }
}

enum ShareSource: Hashable {
    case file(URL)
    case session(String)
    case cameraView(String, TripVideoRole)
    case tripExport(TripExportRequest)
}

struct ShareConfirmationView: View {
    let item: ShareConfirmationItem
    let thumbnailStore: ThumbnailStore
    let onShare: () -> Void
    let onExport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s16) {
                HStack {
                    Text(title)
                        .textStyle(.headline)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)

                    Spacer()

                    Button("Close", systemImage: Icon.close.systemName, action: onCancel)
                        .buttonStyle(.icon(.filled))
                        .accessibilityLabel("Close")
                }

                HStack(spacing: Spacing.s14) {
                    if let format = tripExportFormat {
                        Image(systemName: format == .gpx ? "map" : "photo")
                            .font(.title2)
                            .foregroundStyle(Palette.inkMuted)
                            .frame(width: Metrics.thumbnailWidth, height: Metrics.thumbnailHeight)
                            .accessibilityHidden(true)
                    } else {
                        VideoThumbnail(image: thumbnailStore.thumbnail(for: item.source))
                            .frame(width: Metrics.thumbnailWidth, height: Metrics.thumbnailHeight)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(itemName)
                            .textStyle(.bodyStrong)
                            .foregroundStyle(Palette.ink)

                        if item.attachmentKind != .photo {
                            Text(formattedDuration)
                                .textStyle(.numericLabel)
                                .foregroundStyle(Palette.inkMuted)
                        }
                    }
                }
                .padding(Spacing.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.lg))
                .accessibilityElement(children: .combine)

                if tripExportFormat == nil {
                    fileSizeRow
                }

                if let format = tripExportFormat {
                    Label(format.disclosure, systemImage: Icon.warning.systemName)
                        .textStyle(.body)
                        .foregroundStyle(Palette.ink)
                } else if item.attachmentKind == nil {
                    locationNotice
                } else {
                    Text("The file can include when it was captured. Placement on the trip map stays in BlackBox.")
                        .textStyle(.caption)
                    if item.audioIncluded == true {
                        Label("Includes recorded audio", systemImage: "waveform").textStyle(.caption)
                    }
                }

                if case .cameraView(_, let role) = item.source {
                    if role == .front || role == .combined {
                        Label("This view can show the cabin", systemImage: "person.crop.rectangle")
                            .textStyle(.caption)
                    }
                    if item.audioIncluded == true {
                        Label("Includes recorded audio", systemImage: "waveform")
                            .textStyle(.caption)
                    }
                }

                if item.isLargeFileWarningRequired {
                    Text("Large files may take a while to send over mobile data. \(isClip ? "Your clip stays in Clips." : "Your original recording stays on this phone.")")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .lineSpacing(3)
                }

                VStack(spacing: Spacing.s10) {
                    Button("Share…", systemImage: Icon.share.systemName, action: onShare)
                        .buttonStyle(.blackBox(.primary))
                        .accessibilityLabel(tripExportFormat.map { "Share \($0.title)" } ?? (item.attachmentKind == .photo ? "Share photo" : "Share video"))

                    Button("Save to Files", action: onExport)
                        .buttonStyle(.blackBox(.secondary))
                        .accessibilityLabel(tripExportFormat.map { "Save \($0.title) to Files" } ?? (item.attachmentKind == .photo ? "Save photo to Files" : "Save video to Files"))
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s20)
            .padding(.bottom, Spacing.s16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task(id: item.id) {
            await thumbnailStore.loadThumbnail(for: item.source)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.surfaceRaised)
        .presentationCornerRadius(30)
    }

    private var isClip: Bool {
        if case .file = item.source { return true }
        return false
    }

    private var tripExportFormat: TripExportRequest.Format? {
        if case .tripExport(let request) = item.source { return request.format }
        return nil
    }

    private var fileSizeRow: some View {
        HStack {
            Text("File size")
                .textStyle(.body)
                .foregroundStyle(Palette.inkMuted)
            Spacer()
            Text(formattedFileSize)
                .font(.custom(FontName.numericSemiBold, size: 22, relativeTo: .title2).monospacedDigit())
                .foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, Spacing.s14)
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Palette.line, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if let format = tripExportFormat { return "Share \(format.title)" }
        if let kind = item.attachmentKind { return kind == .photo ? "Share photo" : "Share video" }
        return isClip ? "Share clip" : "Share drive"
    }

    private var itemName: String {
        if let format = tripExportFormat { return format.title }
        if let kind = item.attachmentKind { return kind.title }
        if case .cameraView(_, let role) = item.source { return role.title }
        return isClip ? "Clip" : "Drive"
    }

    /// Whether the picture carries place names and coordinates. Recordings made with
    /// location on video off say so; everything else is treated as showing location.
    @ViewBuilder
    private var locationNotice: some View {
        let showsLocation = item.videoLocationEnabled != false
        HStack(alignment: .top, spacing: Spacing.s12) {
            Image(systemName: showsLocation ? Icon.warning.systemName : Icon.gpsOff.systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(showsLocation ? Palette.warning : Palette.inkMuted)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(showsLocation ? "This video shows where you were" : "No location on this video")
                    .textStyle(.body, weight: .bold)
                    .foregroundStyle(showsLocation ? Palette.warning : Palette.ink)
                Text(showsLocation
                     ? "Place names and coordinates are part of the picture. Anyone you send it to can see them, and shared copies stay with them."
                     : "Location on video was off when it was recorded. The picture shows only the time and speed.")
                    .textStyle(.caption)
                    .foregroundStyle(showsLocation ? Palette.ink : Palette.inkMuted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.s12)
        .padding(.horizontal, Spacing.s14)
        .background(showsLocation ? Palette.warningSoft : Palette.surfaceControl, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var formattedDuration: String {
        Duration.seconds(item.durationSeconds).formatted(
            .time(pattern: .minuteSecond(padMinuteToLength: 1))
        )
    }

    private var formattedFileSize: String {
        item.fileSizeBytes.formatted(.byteCount(style: .file))
    }
}

#Preview {
    ShareConfirmationView(
        item: ShareConfirmationItem(
            source: .file(URL.documentsDirectory.appending(path: "Drive.mp4")),
            fileName: "Drive.mp4",
            durationSeconds: 412,
            fileSizeBytes: 72 * 1_048_576
        ),
        thumbnailStore: try! DependencyContainer().thumbnailStore,
        onShare: {},
        onExport: {},
        onCancel: {}
    )
}
