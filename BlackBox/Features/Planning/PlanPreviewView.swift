import SwiftUI

/// The route preview: the suggested route on a map, how to record it, whether it starts and stops by
/// itself, then Arm trip (or Save plan) and Start now. Without a route preview the trip can still be armed.
struct PlanPreviewView: View {
    @Bindable var viewModel: PlannedTripViewModel
    let start: PlannedTrip.Endpoint
    let end: PlannedTrip.Endpoint
    let onBack: () -> Void
    /// Arm trip with automatic start on: the explainer sheet comes first.
    let onArm: () -> Void
    /// Save plan with automatic start off.
    let onSave: () -> Void
    let onStartNow: () -> Void
    let onSaveTemplate: () -> Void
    let onSchedule: () -> Void

    /// The map is 330pt tall from the top of the screen; the panel overlaps its bottom 28pt.
    private static let mapHeight: CGFloat = 330

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                PlannedRouteMap(start: start, end: end, route: route, stops: viewModel.stops)
                    .safeAreaPadding(.top, 90)
                    .safeAreaPadding(.bottom, Radius.xxl)
                    .frame(height: Self.mapHeight)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top)

            VStack(spacing: 0) {
                Color.clear
                    .frame(height: Self.mapHeight - Radius.xxl)
                    .allowsHitTesting(false)
                panel
            }
            .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .topLeading) {
            Button("Back to start and end", systemImage: Icon.back.systemName, action: onBack)
                .labelStyle(.iconOnly)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.touch, height: Metrics.touch)
                .background(Palette.surfaceRaised, in: .circle)
                .buttonStyle(.plain)
                .padding(.leading, Spacing.s16)
        }
        .background(Palette.surface)
        .task(id: PreviewKey(start: start, end: end, stops: viewModel.stops)) {
            switch viewModel.preview {
            case .idle, .loading: await viewModel.previewRoute()
            case .loaded, .failed: break
            }
        }
    }

    private var route: PlannedRoute? {
        if case .loaded(let route) = viewModel.preview { route } else { nil }
    }

    // MARK: Panel

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s14) {
                endpoints
                routeSummary
                recordAs
                automaticSwitch
                if let notice = viewModel.reuseNotice { Text(notice).textStyle(.caption) }
                if viewModel.editingTemplate == nil && viewModel.editingSchedule == nil {
                    Button("Save as template", systemImage: "bookmark", action: onSaveTemplate)
                        .frame(minHeight: Metrics.touch)
                        .disabled(viewModel.isSaving)
                    Button("Schedule start", systemImage: "calendar", action: onSchedule)
                        .frame(minHeight: Metrics.touch)
                        .disabled(viewModel.isSaving)
                }
                if let message = viewModel.message {
                    Text(message)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.record)
                }
            }
            .padding(.top, 18)
            .padding(.horizontal, Spacing.s20)
            .padding(.bottom, Spacing.s16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.s10) {
                if viewModel.editingSchedule != nil {
                    Button("Save schedule changes", action: onSchedule)
                        .buttonStyle(.blackBox(.primary))
                } else if viewModel.editingTemplate != nil {
                    Button("Save template changes", action: onSaveTemplate)
                        .buttonStyle(.blackBox(.primary))
                } else {
                    Button(viewModel.automatic ? "Arm trip" : "Save plan") {
                        viewModel.automatic ? onArm() : onSave()
                    }
                    .buttonStyle(.blackBox(.primary))

                    Button("Start now", action: onStartNow)
                        .buttonStyle(.blackBox(.secondary))
                }
            }
            .disabled(viewModel.isSaving)
            .padding(.horizontal, Spacing.s20)
            .padding(.bottom, Spacing.s8)
            .background(Palette.surfaceRaised)
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl)
                .fill(Palette.surfaceRaised)
                .ignoresSafeArea(edges: .bottom)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl))
    }

    private var endpoints: some View {
        HStack(spacing: Spacing.s12) {
            VStack(alignment: .leading, spacing: Spacing.s6) {
                endpointLine(start.name) {
                    Circle().fill(Palette.accent)
                }
                ForEach(Array(viewModel.stops.enumerated()), id: \.element.id) { index, stop in
                    endpointLine("Stop \(index + 1) · \(stop.endpoint.name)") {
                        Circle().fill(Palette.part2)
                    }
                }
                endpointLine(end.name) {
                    RoundedRectangle(cornerRadius: 3).fill(Palette.ink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button("Edit", action: onBack)
                .textStyle(.body, weight: .semibold)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, Spacing.s14)
                .padding(.vertical, Spacing.s8)
                .background(Palette.surfaceControl, in: .capsule)
                .frame(minHeight: Metrics.touch)
                .contentShape(.rect)
                .buttonStyle(.plain)
                .accessibilityLabel("Edit start and end")
        }
    }

    private func endpointLine<Marker: View>(_ name: String, @ViewBuilder marker: () -> Marker) -> some View {
        HStack(spacing: Spacing.s10) {
            marker().frame(width: 12, height: 12)
            Text(name)
                .textStyle(.bodyStrong)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var routeSummary: some View {
        switch viewModel.preview {
        case .idle, .loading:
            HStack(spacing: Spacing.s14) {
                ProgressView()
                Text("Finding a route…")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Spacing.s12)
            .padding(.horizontal, Spacing.s14)
            .background(Palette.surface, in: .rect(cornerRadius: 16))
        case .loaded(let route):
            VStack(alignment: .leading, spacing: Spacing.s10) {
                HStack(spacing: Spacing.s14) {
                    Image(systemName: Icon.route.systemName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Palette.part2)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Suggested route")
                            .textStyle(.label, weight: .medium)
                            .foregroundStyle(Palette.inkMuted)
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.s4) {
                            Text(DisplayFormatting.distance(route.distanceMetres))
                                .textStyle(.stat)
                                .foregroundStyle(Palette.ink)
                            if let duration = route.durationSeconds {
                                Text("· \(DisplayFormatting.approximateDriveTime(seconds: duration))")
                                    .textStyle(.body)
                                    .foregroundStyle(Palette.inkMuted)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Spacing.s12)
                .padding(.horizontal, Spacing.s14)
                .background(Palette.surface, in: .rect(cornerRadius: 16))
                .accessibilityElement(children: .combine)

                Text("A preview only. BlackBox measures the distance you actually drive.")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .failed(let message):
            HStack(spacing: Spacing.s12) {
                Image(systemName: Icon.warning.systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.warning)
                    .frame(width: 34, height: 34)
                    .background(Palette.warningSoft, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Route preview unavailable")
                        .textStyle(.body, weight: .bold)
                        .foregroundStyle(Palette.ink)
                    Text(message)
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Retry") {
                    Task { await viewModel.previewRoute() }
                }
                .textStyle(.body, weight: .semibold)
                .foregroundStyle(Palette.accent)
                .frame(minWidth: Metrics.touch, minHeight: Metrics.touch)
                .contentShape(.rect)
                .buttonStyle(.plain)
            }
            .padding(.vertical, Spacing.s12)
            .padding(.horizontal, Spacing.s14)
            .background(Palette.surface, in: .rect(cornerRadius: 16))
        }
    }

    private var recordAs: some View {
        VStack(alignment: .leading, spacing: Spacing.s6) {
            Text("Record as")
                .textStyle(.label)
                .foregroundStyle(Palette.inkMuted)
                .accessibilityHidden(true)
            RecordingModeControl(mode: $viewModel.mode, showsIcons: false)
                .accessibilityLabel("Record as")
            if viewModel.mode == .video, (DualCameraDevices.isSupported || viewModel.usesDualCamera) {
                Toggle("Dual Camera", isOn: $viewModel.usesDualCamera)
                    .frame(minHeight: Metrics.touch)
            }
        }
    }

    private var automaticSwitch: some View {
        Toggle(isOn: $viewModel.automatic) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Start and stop automatically")
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                Text(viewModel.automatic
                     ? "Starts near \(start.name), stops at \(end.name). Needs location access set to “Always”."
                     : "You start and stop this trip yourself.")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.blackBox)
        .frame(minHeight: Metrics.touch)
    }
}

private struct PreviewKey: Hashable {
    let start: PlannedTrip.Endpoint
    let end: PlannedTrip.Endpoint
    let stops: [PlannedTrip.Stop]
}
