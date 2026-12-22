import SwiftUI

struct TripExportMenu: View {
    let session: Session
    let metrics: TripExportRequest.Metrics
    let hasRoute: Bool
    let onShare: (ShareConfirmationItem) -> Void

    var body: some View {
        Menu("Export trip", systemImage: Icon.share.systemName) {
            ForEach(TripExportRequest.Format.allCases) { format in
                Button(format.title, systemImage: format == .gpx ? "map" : "photo") {
                    let request = TripExportRequest(sessionID: session.id, format: format, metrics: metrics)
                    onShare(ShareConfirmationItem(
                        source: .tripExport(request),
                        fileName: "\(format.fileStem).\(format.rawValue)",
                        durationSeconds: session.duration(),
                        fileSizeBytes: 0
                    ))
                }
                .disabled(format == .gpx && !hasRoute)
            }
        }
        .frame(minHeight: Metrics.touch)
        .buttonStyle(.blackBox(.secondary))
    }
}
