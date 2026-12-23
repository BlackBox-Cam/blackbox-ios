import SwiftUI

extension TripStopTracker: Identifiable {}

/// "Add a stop" during a trip: Stop here makes where you are now a stop and checks in to it;
/// Add a stop ahead opens the place picker, and BlackBox then watches for that place like a
/// planned stop. Works on any trip, planned or not.
struct AddStopSheet: View {
    let tracker: TripStopTracker
    let onStopHere: () -> Void
    let onAddAhead: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s14) {
            HStack {
                Text("Add a stop")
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

            option(
                icon: .gps, title: "Stop here", detail: stopHereDetail,
                isEnabled: tracker.canStopHere, action: onStopHere
            )
            option(
                icon: .addStop, title: "Add a stop ahead",
                detail: "Search or drop a pin. It becomes your next stop, and BlackBox notes when you arrive.",
                isEnabled: tracker.canAddStop, action: onAddAhead
            )

            Label {
                Text("The trip keeps recording. Stops you add show in the trip’s summary with when you arrived and left.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: Icon.route.systemName)
                    .accessibilityHidden(true)
            }
            .textStyle(.label)
            .foregroundStyle(Palette.inkMuted)
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s20)
        .padding(.bottom, Spacing.s16)
    }

    private var stopHereDetail: String {
        if tracker.activeVisit != nil { return "You’re at a stop now. Resume the trip first." }
        if !tracker.canStopHere { return "Waiting for a GPS fix…" }
        return "Marks where you are now as a stop, arrived \(DisplayFormatting.timeOfDay(.now))."
    }

    private func option(
        icon: Icon, title: String, detail: String, isEnabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: icon.systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 40, height: 40)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: Icon.chevronRight.systemName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Spacing.s14)
            .padding(.vertical, Spacing.s12)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .contentShape(.rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }
}

/// Presents Add a stop, then the place picker for a stop ahead once the first sheet has gone.
private struct AddStopFlow: ViewModifier {
    @Binding var tracker: TripStopTracker?
    @State private var pickerTracker: TripStopTracker?
    @State private var opensPicker = false
    @State private var sheetHeight: CGFloat = 360
    @State private var pickerStopID = UUID()

    func body(content: Content) -> some View {
        content
            .sheet(item: $tracker, onDismiss: openPicker) { tracker in
                AddStopSheet(
                    tracker: tracker,
                    onStopHere: {
                        Task { await tracker.stopHere() }
                        self.tracker = nil
                    },
                    onAddAhead: {
                        pickerTracker = tracker
                        self.tracker = nil
                    }
                )
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
                .presentationDetents([.height(sheetHeight)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(Radius.xxl)
                .presentationBackground(Palette.surface)
            }
            .sheet(isPresented: $opensPicker, onDismiss: { pickerTracker = nil }) {
                PlannedEndpointPicker(kind: .stop(pickerStopID), initialEndpoint: nil) { endpoint in
                    let tracker = pickerTracker
                    Task { await tracker?.addStop(endpoint) }
                }
            }
    }

    private func openPicker() {
        guard pickerTracker != nil else { return }
        pickerStopID = UUID()
        // Waits for the first sheet to finish going, so the two don't overlap.
        opensPicker = true
    }
}

extension View {
    /// Shows Add a stop while `tracker` is set.
    func addStopFlow(tracker: Binding<TripStopTracker?>) -> some View {
        modifier(AddStopFlow(tracker: tracker))
    }
}

/// "Add stop" on the video recording screen, above Mark moment.
struct AddStopHUDButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s8) {
                Image(systemName: Icon.addStop.systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityHidden(true)
                Text("Add stop")
                    .textStyle(.body, weight: .bold)
            }
            .foregroundStyle(Palette.onHud)
            .padding(.leading, Spacing.s14)
            .padding(.trailing, 18)
            .frame(height: 48)
            .background(Palette.hud, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a stop")
    }
}
