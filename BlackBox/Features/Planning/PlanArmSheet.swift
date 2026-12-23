import SwiftUI

/// Explains an automatic plan before it is armed: where it starts, what happens in the background,
/// and where it stops. Shown only with "Start and stop automatically" on.
struct PlanArmSheet: View {
    let start: PlannedTrip.Endpoint
    let end: PlannedTrip.Endpoint
    let mode: TripRecordingMode
    let isSaving: Bool
    let onArm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s16) {
            Text("How this trip starts and stops")
                .font(.custom(FontName.sansBold, size: 21, relativeTo: .title2))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)

            row(
                icon: Icon.gps,
                title: "Starts near \(start.name)",
                detail: "Recording begins on its own as you drive off from the start. You can also tap Start now."
            )
            if mode == .video {
                row(
                    icon: Icon.cameraOff,
                    title: "In the background, no video",
                    detail: "If BlackBox isn’t open or your phone is locked, it records the trip only: route, speed and distance."
                )
            } else {
                row(
                    icon: Icon.route,
                    title: "Works in the background",
                    detail: "BlackBox records the trip even if it isn’t open or your phone is locked: route, speed and distance."
                )
            }
            row(
                icon: Icon.destination,
                title: "Stops at \(end.name)",
                detail: "Recording ends when you arrive. You can stop or cancel any time."
            )

            Label {
                Text("Needs location access set to “Always”")
            } icon: {
                Image(systemName: Icon.info.systemName)
                    .accessibilityHidden(true)
            }
            .textStyle(.caption)
            .foregroundStyle(Palette.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Spacing.s10)
            .padding(.horizontal, Spacing.s12)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.md))

            VStack(spacing: Spacing.s10) {
                Button("Arm trip", action: onArm)
                    .buttonStyle(.blackBox(.primary))
                    .disabled(isSaving)
                Button("Not now", action: onCancel)
                    .buttonStyle(.blackBox(.ghost))
            }
        }
        .padding(.top, Spacing.s24)
        .padding(.horizontal, Spacing.s20)
        .padding(.bottom, Spacing.s8)
    }

    private func row(icon: Icon, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: Spacing.s12) {
            Image(systemName: icon.systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 36, height: 36)
                .background(Palette.accentSoft, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
