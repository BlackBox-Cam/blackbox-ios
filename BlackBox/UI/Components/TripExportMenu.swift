import SwiftUI

/// "Share trip" on a finished Trip Only drive: opens a sheet to choose the GPX route (exact
/// locations) or the trip summary picture.
struct TripExportMenu: View {
    let session: Session
    let metrics: TripExportRequest.Metrics
    let route: RecordedRoute?
    let onShare: (ShareConfirmationItem) -> Void

    @State private var choosing = false
    @State private var pending: ShareConfirmationItem?
    @State private var sheetHeight: CGFloat = 420

    var body: some View {
        Button {
            choosing = true
        } label: {
            Label("Share trip", systemImage: Icon.share.systemName)
        }
        .buttonStyle(.blackBox(.primary))
        .sheet(isPresented: $choosing, onDismiss: sharePending) {
            ShareTripSheet(session: session, metrics: metrics, route: route) { item in
                pending = item
                choosing = false
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
            .presentationDetents([.height(sheetHeight)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.xxl)
            .presentationBackground(Palette.surface)
        }
    }

    /// The confirmation opens once this sheet has gone, so the two don't overlap.
    private func sharePending() {
        guard let pending else { return }
        self.pending = nil
        onShare(pending)
    }
}

/// The Share trip chooser: GPX route, or a note that there's too little GPS for one, and the
/// trip summary picture.
struct ShareTripSheet: View {
    let session: Session
    let metrics: TripExportRequest.Metrics
    let route: RecordedRoute?
    let onChoose: (ShareConfirmationItem) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            HStack {
                Text("Share trip")
                    .font(.custom(FontName.sansBold, size: 22, relativeTo: .title2))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: Icon.close.systemName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .background(Palette.surfaceControl, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            if let details = gpxDetails {
                option(
                    title: "GPX route",
                    chip: InfoChip(text: "Exact locations", icon: .warning, tone: .warning),
                    detail: "Every recorded point with its time\(details.partsPhrase). Opens in map apps.",
                    icon: "map"
                ) {
                    choose(.gpx, details: details)
                }
            } else {
                option(
                    title: "GPX route",
                    chip: InfoChip(text: "Too few GPS points", tone: .warning),
                    detail: "There isn’t enough GPS for a route file. The summary below still works.",
                    icon: "map",
                    action: nil
                )
            }

            option(
                title: "Trip summary",
                chip: InfoChip(text: "Route shape", tone: .warning),
                detail: "A picture with the date, distance, time, speeds and stops, and the shape of your route. No map or place names.",
                icon: "photo"
            ) {
                choose(.summaryImage, details: gpxDetails)
            }

            HStack(alignment: .top, spacing: Spacing.s8) {
                Image(systemName: Icon.info.systemName)
                    .accessibilityHidden(true)
                Text("Photos and videos from this trip are shared one at a time, from the trip.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textStyle(.label)
            .foregroundStyle(Palette.inkMuted)
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s20)
        .padding(.bottom, Spacing.s16)
    }

    private var gpxDetails: TripExportDetails? {
        guard let route, route.fixes.count >= 2,
              let first = route.fixes.first?.timestamp, let last = route.fixes.last?.timestamp else { return nil }
        return TripExportDetails(points: route.fixes.count, parts: max(route.sections.count, 1), first: first, last: last)
    }

    private func option<Chip: View>(
        title: String, chip: Chip, detail: String, icon: String, action: (() -> Void)?
    ) -> some View {
        let enabled = action != nil
        return Button {
            action?()
        } label: {
            HStack(alignment: .top, spacing: Spacing.s12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(enabled ? Palette.ink : Palette.inkMuted)
                    .frame(width: 40, height: 40)
                    .background(Palette.surfaceControl, in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: Spacing.s8) {
                        Text(title)
                            .textStyle(.headline)
                            .foregroundStyle(enabled ? Palette.ink : Palette.inkMuted)
                        chip
                    }
                    Text(detail)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.vertical, Spacing.s14)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .contentShape(.rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityElement(children: .combine)
    }

    private func choose(_ format: TripExportRequest.Format, details: TripExportDetails?) {
        let request = TripExportRequest(sessionID: session.id, format: format, metrics: metrics)
        let stamp = session.startTime.formatted(.dateTime.day().month(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        var item = ShareConfirmationItem(
            source: .tripExport(request),
            fileName: "Trip \(stamp).\(format == .gpx ? "gpx" : "png")",
            durationSeconds: session.duration(),
            fileSizeBytes: 0
        )
        item.exportDetails = details
        onChoose(item)
    }
}

/// What the GPX confirmation says about the file: how many points, in how many parts, and when.
struct TripExportDetails: Hashable {
    let points: Int
    let parts: Int
    let first: Date
    let last: Date

    /// ", in 2 parts because of one GPS gap".
    var partsPhrase: String {
        guard parts > 1 else { return "" }
        let gaps = parts - 1
        return ", in \(parts) parts because of \(gaps == 1 ? "one GPS gap" : "\(gaps) GPS gaps")"
    }

    var timeRange: String {
        "\(DisplayFormatting.timeOfDay(first)) to \(DisplayFormatting.timeOfDay(last))"
    }
}
