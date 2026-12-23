import SwiftUI

/// "Share trip" on a finished drive, Trip Only or video: opens `ShareTripSheet`.
struct TripExportMenu: View {
    let session: Session
    let metrics: TripExportRequest.Metrics
    let route: RecordedRoute?
    /// The Trip saved page makes it the main button; a video drive's cards show it as secondary.
    var isPrimary = true

    @State private var choosing = false
    @State private var sheetHeight: CGFloat = 420

    var body: some View {
        Button {
            choosing = true
        } label: {
            Label("Share trip", systemImage: Icon.share.systemName)
        }
        .buttonStyle(.blackBox(isPrimary ? .primary : .secondary))
        .sheet(isPresented: $choosing) {
            ShareTripSheet(session: session, metrics: metrics, route: route)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
                .presentationDetents([.height(sheetHeight)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(Radius.xxl)
                .presentationBackground(Palette.surface)
        }
    }
}

/// The Share trip sheet, in the design's three steps:
/// - Choose: GPX route (or a note that there's too little GPS for one) and the trip summary.
/// - GPX: what the file reveals, the file with its size and parts, Share GPX… and Back.
/// - Summary: a preview of the picture and Share picture….
/// Each file is made when its step opens, so the sheet can show its real size and look.
struct ShareTripSheet: View {
    let session: Session
    let metrics: TripExportRequest.Metrics
    let route: RecordedRoute?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.tripExportActions) private var actions
    @State private var step: Step = .choose
    @State private var prepared: Prepared?
    @State private var isSharing = false
    @State private var error: String?

    private enum Step: Hashable {
        case choose, gpx, summary

        var format: TripExportRequest.Format? {
            switch self {
            case .choose: nil
            case .gpx: .gpx
            case .summary: .summaryImage
            }
        }
    }

    private struct Prepared {
        let format: TripExportRequest.Format
        /// `nil` once handed to the share sheet, which removes the file when it's done.
        var url: URL?
        let bytes: Int64
        let preview: UIImage?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            HStack {
                Text(title)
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

            switch step {
            case .choose: chooser
            case .gpx: gpxStep
            case .summary: summaryStep
            }

            if let error {
                Text(error)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.record)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s20)
        .padding(.bottom, Spacing.s16)
        .animation(.snappy, value: step)
        .task(id: step) { await prepare() }
        .onDisappear(perform: discardPrepared)
    }

    private var title: String {
        switch step {
        case .choose: "Share trip"
        case .gpx: "Share GPX route"
        case .summary: "Trip summary"
        }
    }

    // MARK: Choose

    private var chooser: some View {
        Group {
            if let details = gpxDetails {
                option(
                    title: "GPX route",
                    chip: InfoChip(text: "Exact locations", icon: .warning, tone: .warning),
                    detail: "Every recorded point with its time\(details.partsPhrase). Opens in map apps.",
                    icon: "map"
                ) { open(.gpx) }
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
                chip: InfoChip(text: "Shows your route", tone: .warning),
                detail: "A picture with the date, distance, time, speeds and stops, and your route on a map.",
                icon: "photo"
            ) { open(.summary) }

            HStack(alignment: .top, spacing: Spacing.s8) {
                Image(systemName: Icon.info.systemName)
                    .accessibilityHidden(true)
                Text(session.recordingMode == .video
                     ? "The video is shared on its own, with Share."
                     : "Photos and videos from this trip are shared one at a time, from the trip.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textStyle(.label)
            .foregroundStyle(Palette.inkMuted)
        }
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

    // MARK: GPX

    private var gpxStep: some View {
        Group {
            HStack(alignment: .top, spacing: Spacing.s12) {
                Image(systemName: Icon.warning.systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .padding(.top, 1)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This file shows exactly where you went")
                        .textStyle(.caption, weight: .bold)
                    Text(gpxWarning)
                        .textStyle(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Palette.warning)
            .padding(.horizontal, Spacing.s14)
            .padding(.vertical, Spacing.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.warningSoft, in: .rect(cornerRadius: 16))
            .accessibilityElement(children: .combine)

            HStack(spacing: Spacing.s12) {
                Image(systemName: "map")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 36, height: 36)
                    .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.sm))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(fileStem).gpx")
                        .font(.custom(FontName.numericSemiBold, size: 14, relativeTo: .subheadline))
                        .foregroundStyle(Palette.ink)
                    Text(gpxFileDetail)
                        .font(.custom(FontName.numericMedium, size: 12, relativeTo: .caption))
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .padding(.horizontal, Spacing.s14)
            .padding(.vertical, Spacing.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .accessibilityElement(children: .combine)

            Text("Your planned route and stops aren’t in the file, only what was recorded.")
                .textStyle(.label)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)

            shareButton("Share GPX…")

            Button("Back") { step = .choose }
                .buttonStyle(.blackBox(.secondary))
        }
    }

    private var gpxWarning: String {
        guard let details = gpxDetails else {
            return "Anyone you send it to can see your route and when you drove it."
        }
        return "\(details.points.formatted()) points with times, \(details.timeRange). Anyone you send it to can see your route and when you drove it."
    }

    /// "38 KB · 2 parts · recorded route only"
    private var gpxFileDetail: String {
        var parts: [String] = []
        if let prepared, prepared.format == .gpx {
            parts.append(DisplayFormatting.fileSize(prepared.bytes))
        } else {
            parts.append("Preparing…")
        }
        if let details = gpxDetails { parts.append(details.parts == 1 ? "1 part" : "\(details.parts) parts") }
        parts.append("recorded route only")
        return parts.joined(separator: " · ")
    }

    // MARK: Summary picture

    private var summaryStep: some View {
        Group {
            ZStack {
                Palette.surfaceRaised
                if let preview = prepared?.format == .summaryImage ? prepared?.preview : nil {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel("Preview of the trip summary picture")
                } else {
                    ProgressView()
                }
            }
            .frame(width: 256, height: 320)
            .clipShape(.rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.line) }
            .frame(maxWidth: .infinity)

            Text("Saved as a 1080 × 1350 picture")
                .textStyle(.label)
                .foregroundStyle(Palette.inkMuted)
                .frame(maxWidth: .infinity)

            shareButton("Share picture…")
        }
    }

    // MARK: Files

    private func shareButton(_ title: String) -> some View {
        Button {
            share()
        } label: {
            Label(title, systemImage: Icon.share.systemName)
        }
        .buttonStyle(.blackBox(.primary))
        .disabled(prepared?.format != step.format || isSharing)
    }

    private func open(_ next: Step) {
        error = nil
        step = next
    }

    /// Makes the step's file, unless it's already made.
    private func prepare() async {
        guard let format = step.format else {
            discardPrepared()
            return
        }
        guard prepared?.format != format else { return }
        discardPrepared()
        do {
            let url = try await actions.makeFile(request(format))
            guard !Task.isCancelled, step.format == format else {
                try? FileManager.default.removeItem(at: url)
                return
            }
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            // Read the data, not a path: the file name has spaces, and `path()` percent-encodes them.
            let preview = format == .summaryImage ? (try? Data(contentsOf: url)).flatMap(UIImage.init(data:)) : nil
            prepared = Prepared(format: format, url: url, bytes: bytes, preview: preview)
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func share() {
        guard let format = step.format, var current = prepared, current.format == format else { return }
        isSharing = true
        error = nil
        Task {
            defer { isSharing = false }
            do {
                // A second Share makes the file again: the first share sheet removed it.
                let url: URL
                if let existing = current.url {
                    url = existing
                } else {
                    url = try await actions.makeFile(request(format))
                }
                current.url = nil
                prepared = current
                try await actions.share(url)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func discardPrepared() {
        if let url = prepared?.url { try? FileManager.default.removeItem(at: url) }
        prepared = nil
    }

    private func request(_ format: TripExportRequest.Format) -> TripExportRequest {
        TripExportRequest(sessionID: session.id, format: format, metrics: metrics, fileName: fileStem)
    }

    /// "Trip 22 Dec 0742", as in the design.
    private var fileStem: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMM HHmm"
        return "Trip \(formatter.string(from: session.startTime))"
    }

    private var gpxDetails: TripExportDetails? {
        guard let route, route.fixes.count >= 2,
              let first = route.fixes.first?.timestamp, let last = route.fixes.last?.timestamp else { return nil }
        return TripExportDetails(points: route.fixes.count, parts: max(route.sections.count, 1), first: first, last: last)
    }
}

/// What the GPX step says about the file: how many points, in how many parts, and when.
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

/// How the Share trip sheet makes and shares its files. `MainTabView` supplies the real ones
/// from the dependency container.
nonisolated struct TripExportActions: Sendable {
    var makeFile: @MainActor @Sendable (TripExportRequest) async throws -> URL
    var share: @MainActor @Sendable (URL) async throws -> Void
}

nonisolated private enum TripExportUnavailable: LocalizedError {
    case notSetUp
    var errorDescription: String? { "Sharing isn’t available here." }
}

nonisolated private struct TripExportActionsKey: EnvironmentKey {
    static var defaultValue: TripExportActions {
        TripExportActions(
            makeFile: { _ in throw TripExportUnavailable.notSetUp },
            share: { _ in throw TripExportUnavailable.notSetUp }
        )
    }
}

extension EnvironmentValues {
    var tripExportActions: TripExportActions {
        get { self[TripExportActionsKey.self] }
        set { self[TripExportActionsKey.self] = newValue }
    }
}
