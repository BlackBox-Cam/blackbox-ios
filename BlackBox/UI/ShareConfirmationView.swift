import SwiftUI

struct ShareConfirmationItem: Identifiable, Hashable {
    let source: ShareSource
    let fileName: String
    let durationSeconds: Double
    let fileSizeBytes: Int64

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
    let onShare: () -> Void
    let onExport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack {
                VStack {
                    Image(systemName: "film")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    VStack {
                        Text(item.fileName)
                            .font(.headline)
                            .multilineTextAlignment(.center)

                        Text(formattedDuration)
                            .foregroundStyle(.secondary)

                        Text(formattedFileSize)
                            .font(.title3.bold())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .cardStyle()

                if item.isLargeFileWarningRequired {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                            .accessibilityHidden(true)

                        Text("This file is over 50 MB. Sharing may be slower on mobile data.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.yellow.opacity(0.12))
                    .clipShape(.rect(cornerRadius: 12))
                }

                Spacer()

                VStack {
                    Button("Share", systemImage: "square.and.arrow.up") {
                        onShare()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .accessibilityLabel("Share video")

                    Button("Export to Files", systemImage: "folder") {
                        onExport()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .accessibilityLabel("Export video to Files")
                }
            }
            .padding()
            .navigationTitle("Share Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        onCancel()
                    }
                    .minimumTouchTarget()
                }
            }
        }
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
        onShare: {},
        onExport: {},
        onCancel: {}
    )
}
