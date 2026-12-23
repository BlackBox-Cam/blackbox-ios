import SwiftUI

/// "Saved videos" on a both-cameras drive: Rear only, Front only and Combined, each with its
/// length and size and a Play button. Combined shows a progress bar while it's being made and
/// Try again if it failed. A note under the card says what the state means.
struct SavedVideosCard: View {
    let outputs: DualDriveOutputs
    let onPlay: (TripVideoRole) -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            VStack(spacing: 0) {
                row(.rear, original: outputs.rear)
                Divider().overlay(Palette.line)
                row(.front, original: outputs.front)
                Divider().overlay(Palette.line)
                combinedRow
            }
            .padding(.vertical, Spacing.s6)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Saved videos")

            note
        }
    }

    private func row(_ role: TripVideoRole, original: DualDriveOutputs.Original?) -> some View {
        HStack(spacing: Spacing.s12) {
            SavedViewThumbnail(role: role, isBusy: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(role.title)
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                Text(original.map(Self.summary) ?? "No footage saved")
                    .textStyle(.timestamp)
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if original != nil {
                playButton(role)
            }
        }
        .padding(.vertical, Spacing.s10)
        .padding(.horizontal, Spacing.s14)
    }

    private var combinedRow: some View {
        HStack(spacing: Spacing.s12) {
            SavedViewThumbnail(role: .combined, isBusy: outputs.isMakingCombined)
            VStack(alignment: .leading, spacing: 2) {
                Text(TripVideoRole.combined.title)
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                switch outputs.combined {
                case .making:
                    Text("Making the combined video…")
                        .textStyle(.timestamp)
                        .foregroundStyle(Palette.inkMuted)
                    MakingProgressBar()
                        .padding(.top, Spacing.s4)
                case .ready(let duration, let bytes):
                    Text(Self.summary(.init(duration: duration, bytes: bytes)))
                        .textStyle(.timestamp)
                        .foregroundStyle(Palette.inkMuted)
                case .failed(let spaceNeeded):
                    Text(spaceNeeded == nil ? "Couldn’t finish" : "Couldn’t finish: not enough space")
                        .textStyle(.timestamp)
                        .foregroundStyle(Palette.warning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            switch outputs.combined {
            case .ready:
                playButton(.combined)
            case .failed:
                Button(action: onRetry) {
                    Text("Try again")
                        .textStyle(.caption, weight: .bold)
                        .foregroundStyle(Palette.onAccent)
                        .padding(.horizontal, Spacing.s14)
                        .frame(height: 36)
                        .background(Palette.accent, in: .capsule)
                        .frame(minHeight: Metrics.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(outputs.isRetrying)
            case .making:
                EmptyView()
            }
        }
        .padding(.vertical, Spacing.s10)
        .padding(.horizontal, Spacing.s14)
    }

    private func playButton(_ role: TripVideoRole) -> some View {
        Button { onPlay(role) } label: {
            Image(systemName: Icon.play.systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: Metrics.touch, height: Metrics.touch)
                .background(Palette.accentSoft, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(role.title)")
    }

    private var noteContent: (text: String, isWarning: Bool) {
        switch outputs.combined {
        case .making:
            return ("You can keep using BlackBox. If it closes before the combined video is finished, tap Try again when you’re back.", false)
        case .failed(let spaceNeeded?):
            return ("Your rear and front videos are saved. Free up about \(DisplayFormatting.fileSize(spaceNeeded)), then try again.", true)
        case .failed:
            return (outputs.retryError.map { "Your rear and front videos are saved. \($0)" }
                ?? "Your rear and front videos are saved. Try again to make the combined video.", true)
        case .ready:
            return ("All three videos are saved and can be played, trimmed or shared on their own.", false)
        }
    }

    private var note: some View {
        let isWarning = noteContent.isWarning
        let text = noteContent.text
        return HStack(alignment: .top, spacing: Spacing.s10) {
            Image(systemName: isWarning ? Icon.warning.systemName : Icon.info.systemName)
                .font(.system(size: 14, weight: .semibold))
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text)
                .textStyle(.caption)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(isWarning ? Palette.warning : Palette.inkMuted)
        .padding(.vertical, 11)
        .padding(.horizontal, Spacing.s14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isWarning ? Palette.warningSoft : Palette.surfaceRaised, in: .rect(cornerRadius: 16))
    }

    /// "42:18 · 1.1 GB"
    private static func summary(_ original: DualDriveOutputs.Original) -> String {
        "\(DisplayFormatting.sessionDuration(seconds: original.duration, style: .adaptiveHistoryList)) · \(DisplayFormatting.fileSize(original.bytes))"
    }
}

/// A 72 × 44 picture of a view: the road for Rear, the cabin for Front, and the road with a
/// small cabin inset for Combined. Dimmed while that video is being made.
private struct SavedViewThumbnail: View {
    let role: TripVideoRole
    let isBusy: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Palette.camera
            Image(systemName: role == .front ? "person.crop.rectangle" : "road.lanes")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Palette.onFootage.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if role == .combined {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Palette.cameraSky)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(Palette.onFootage.opacity(0.8))
                    }
                    .frame(width: 26, height: 15)
                    .overlay {
                        RoundedRectangle(cornerRadius: 3).strokeBorder(.white, lineWidth: 1)
                    }
                    .padding(Spacing.s4)
            }
            if isBusy {
                Color.black.opacity(0.55)
            }
        }
        .frame(width: 72, height: 44)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}

/// A 5pt `surfaceControl` track with an `accent` bar moving across it: the render reports no
/// percentage, so it shows activity rather than a figure.
private struct MakingProgressBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.surfaceControl)
                if reduceMotion {
                    Capsule().fill(Palette.accent).frame(width: proxy.size.width * 0.4)
                } else {
                    TimelineView(.animation) { context in
                        let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                        Capsule()
                            .fill(Palette.accent)
                            .frame(width: proxy.size.width * 0.4)
                            .offset(x: (proxy.size.width * 1.4) * phase - proxy.size.width * 0.4)
                    }
                }
            }
            .clipShape(.capsule)
        }
        .frame(height: 5)
        .accessibilityElement()
        .accessibilityLabel("Making the combined video")
        .accessibilityAddTraits(.updatesFrequently)
    }
}
