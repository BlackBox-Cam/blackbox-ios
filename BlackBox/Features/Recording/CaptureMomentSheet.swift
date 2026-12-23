internal import AVFoundation
import SwiftUI

/// "Capture a moment" on a Trip Only drive: Photo or Short video, whether videos record sound,
/// and a note that GPS keeps recording. With camera access off it says so instead and offers
/// Settings.
struct CaptureMomentSheet: View {
    let onChoose: (TripAttachment.Kind, _ includesAudio: Bool) -> Void
    @AppStorage("tripCaptureSound") private var recordsSound = true
    @State private var cameraDenied = Self.isCameraDenied
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s14) {
            if cameraDenied {
                denied
            } else {
                choose
            }
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s20)
        .padding(.bottom, Spacing.s16)
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: Spacing.s14) {
            HStack {
                Text("Capture a moment")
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

            HStack(spacing: Spacing.s10) {
                option(.photo, icon: "camera", detail: "One picture")
                option(.video, icon: Icon.camera.systemName, detail: "Up to 30 s")
            }

            HStack(spacing: Spacing.s12) {
                Image(systemName: Icon.mic.systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Record sound in videos")
                        .textStyle(.body, weight: .medium)
                        .foregroundStyle(Palette.ink)
                    Text("Asks for the microphone the first time. If you say no, videos are silent.")
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Toggle("Record sound in videos", isOn: $recordsSound)
                    .toggleStyle(.blackBox)
                    .labelsHidden()
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.vertical, Spacing.s12)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))

            Label {
                Text("Your trip keeps recording GPS the whole time. Captures are saved with the place you took them.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: Icon.gps.systemName)
                    .accessibilityHidden(true)
            }
            .textStyle(.label)
            .foregroundStyle(Palette.inkMuted)
        }
    }

    private func option(_ kind: TripAttachment.Kind, icon: String, detail: String) -> some View {
        Button {
            if Self.isCameraDenied {
                cameraDenied = true
            } else {
                onChoose(kind, recordsSound)
            }
        } label: {
            VStack(alignment: .leading, spacing: Spacing.s10) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 44, height: 44)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.md))
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title)
                        .textStyle(.headline)
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .padding(Spacing.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .contentShape(.rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kind.title), \(detail)")
    }

    private var denied: some View {
        VStack(spacing: Spacing.s14) {
            Image(systemName: Icon.cameraOff.systemName)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.warning)
                .frame(width: 48, height: 48)
                .background(Palette.warningSoft, in: .circle)
                .accessibilityHidden(true)
            VStack(spacing: Spacing.s6) {
                Text("Camera access is off")
                    .font(.custom(FontName.sansBold, size: 21, relativeTo: .title2))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Your trip is still recording. To take photos or short videos, allow camera access in Settings.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.blackBox(.primary))
            Button("Not now") { dismiss() }
                .buttonStyle(.blackBox(.ghost))
        }
        .frame(maxWidth: .infinity)
    }

    private static var isCameraDenied: Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: true
        default: false
        }
    }
}
