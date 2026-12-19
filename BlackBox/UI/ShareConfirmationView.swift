import SwiftUI

struct ShareConfirmationItem: Identifiable, Hashable {
    let source: ShareSource
    let fileName: String
    let durationSeconds: Double
    let fileSizeBytes: Int64
    var videoLocationEnabled: Bool?

    var id: String {
        switch source {
        case .file(let url):
            return "file-\(url.path())"
        case .session(let sessionId):
            return "session-\(sessionId)"
        }
    }

    var isLargeFileWarningRequired: Bool {
        fileSizeBytes > 50 * 1_048_576
    }
}

enum ShareSource: Hashable {
    case file(URL)
    case session(String)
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
                    VideoThumbnail(image: thumbnailStore.thumbnail(for: item.source))
                        .frame(width: Metrics.thumbnailWidth, height: Metrics.thumbnailHeight)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(itemName)
                            .textStyle(.bodyStrong)
                            .foregroundStyle(Palette.ink)

                        Text(formattedDuration)
                            .textStyle(.numericLabel)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                .padding(Spacing.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.lg))
                .accessibilityElement(children: .combine)

                // The share sheet always shows the file size before the Share button.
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

                Text(note)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(3)

                NoticeBanner(
                    icon: .gps,
                    title: item.videoLocationEnabled == false ? "Location was off" : "Location on video",
                    message: item.videoLocationEnabled == false
                        ? "This recording was made with the location overlay off."
                        : "Any place names and coordinates shown on the video are included when you share or export it."
                )

                VStack(spacing: Spacing.s10) {
                    Button("Share…", systemImage: Icon.share.systemName, action: onShare)
                        .buttonStyle(.blackBox(.primary))
                        .accessibilityLabel("Share video")

                    Button("Save to Files", systemImage: Icon.folder.systemName, action: onExport)
                        .buttonStyle(.blackBox(.secondary))
                        .accessibilityLabel("Save video to Files")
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

    private var title: String {
        isClip ? "Share clip" : "Share drive"
    }

    private var itemName: String {
        isClip ? "Clip" : "Drive"
    }

    private var note: String {
        let original = isClip ? "Your clip stays in Clips." : "Your original recording stays on this phone."
        if item.isLargeFileWarningRequired {
            return "Large files may take a while to send over mobile data. \(original)"
        }

        return original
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
