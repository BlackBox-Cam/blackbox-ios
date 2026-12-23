import SwiftUI

/// The trip screen's bottom panel. Live: speed, top speed and distance, with Stop. After Stop:
/// "Saving trip…", or, if saving failed, a way to try again. A trip-only drive has no Pause.
/// Before the trip is running it shows "Starting trip…", or why it couldn't start.
struct TripControlPanel: View {
    enum Phase {
        case starting
        case startFailed
        case live
        case saving
        case failed
    }

    /// The panel's Capture moment bar: how many captures are saved, and a draft to finish.
    struct Capture {
        let savedCount: Int
        let hasDraft: Bool
        let onCapture: () -> Void
        let onReviewDraft: () -> Void
        var onAddStop: (() -> Void)? = nil
    }

    let phase: Phase
    /// `nil` until GPS reports a speed; shown as a muted "--".
    let speed: String?
    let unit: String
    let topSpeed: String
    let distance: String
    let duration: String
    var startFailureMessage: String? = nil
    /// Offered while a trip with captures is live; replaces the "Trip only" note.
    var capture: Capture? = nil
    let onStop: () -> Void
    /// Try saving again, or try starting again.
    let onRetry: () -> Void
    /// Leave the screen; offered only when nothing is recording.
    let onLeave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s16) {
            switch phase {
            case .starting: progress(title: "Starting trip…", detail: "Waiting for your location")
            case .startFailed: startFailed
            case .live: live
            case .saving: progress(title: "Saving trip…", detail: "\(duration) · \(distance)")
            case .failed: failed
            }

            Spacer(minLength: 0)

            if let capture, phase == .live {
                captureBar(capture)
            } else if phase != .failed && phase != .startFailed {
                Label {
                    Text("Trip only · no camera or microphone")
                } icon: {
                    Image(systemName: Icon.route.systemName)
                        .accessibilityHidden(true)
                }
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
                .frame(maxWidth: .infinity)
                .padding(Spacing.s12)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))
            }
        }
        .padding(.top, Spacing.s24)
        .padding(.horizontal, Spacing.s24)
        .padding(.bottom, Spacing.s16)
        .frame(maxWidth: .infinity, minHeight: 228, alignment: .top)
        // Keeps the panel at its own height (262pt with the Home indicator area) instead of
        // sharing the screen's free space, so the map fills everything above it.
        .fixedSize(horizontal: false, vertical: true)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl)
                .fill(Palette.surface)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var live: some View {
        HStack(alignment: .center, spacing: Spacing.s16) {
            VStack(alignment: .leading, spacing: Spacing.s6) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s6) {
                    if let speed {
                        Text(speed)
                            .textStyle(.speedHero)
                            .foregroundStyle(Palette.ink)
                            .contentTransition(.numericText())
                    } else {
                        Text("--")
                            .textStyle(.progressFigure)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    Text(unit)
                        .textStyle(.button, weight: .semibold)
                        .foregroundStyle(Palette.inkMuted)
                }
                Text("Top \(Text(topSpeed).foregroundStyle(Palette.ink)) · Driven \(Text(distance).foregroundStyle(Palette.ink))")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(speed.map { "Speed \($0) \(unit)" } ?? "Speed not known yet"). Top speed \(topSpeed). Driven \(distance).")

            StopButton(accessibilityLabel: "Stop and save trip", action: onStop)
        }
    }

    private func captureBar(_ capture: Capture) -> some View {
        HStack(spacing: Spacing.s8) {
            Button(action: capture.onCapture) {
                HStack(spacing: Spacing.s10) {
                    Image(systemName: "camera")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                    Text("Capture moment")
                        .textStyle(.button)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 0)
                    if capture.savedCount > 0 {
                        Text("\(capture.savedCount) captured")
                            .textStyle(.label, weight: .semibold)
                            .foregroundStyle(Palette.inkMuted)
                            .padding(.horizontal, Spacing.s10)
                            .padding(.vertical, Spacing.s4)
                            .background(Palette.surfaceControl, in: .capsule)
                    }
                }
                .padding(.leading, Spacing.s16)
                .padding(.trailing, Spacing.s8)
                .frame(height: 52)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: 16))
                .contentShape(.rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            if let onAddStop = capture.onAddStop {
                Button(action: onAddStop) {
                    HStack(spacing: Spacing.s6) {
                        Image(systemName: Icon.addStop.systemName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.accent)
                            .accessibilityHidden(true)
                        Text("Stop")
                            .textStyle(.button)
                            .foregroundStyle(Palette.ink)
                    }
                    .padding(.horizontal, Spacing.s14)
                    .frame(height: 52)
                    .background(Palette.surfaceRaised, in: .rect(cornerRadius: 16))
                    .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add a stop")
            }

            if capture.hasDraft {
                Button("Review draft", action: capture.onReviewDraft)
                    .textStyle(.caption, weight: .bold)
                    .foregroundStyle(Palette.warning)
                    .padding(.horizontal, Spacing.s14)
                    .frame(height: 52)
                    .background(Palette.warningSoft, in: .rect(cornerRadius: 16))
                    .buttonStyle(.plain)
            }
        }
    }

    private func progress(title: String, detail: String) -> some View {
        HStack(spacing: Spacing.s14) {
            LaunchStepSpinner()
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.s4) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .textStyle(.numericLabel)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .padding(.top, Spacing.s12)
        .accessibilityElement(children: .combine)
    }

    private var failed: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: Icon.warning.systemName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.warning)
                    .frame(width: 40, height: 40)
                    .background(Palette.warningSoft, in: .circle)
                    .accessibilityHidden(true)
                Text("Trip ended, not saved yet")
                    .font(.custom(FontName.sansBold, size: 19, relativeTo: .title3))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Text("BlackBox couldn’t save this trip. Your route is still on this phone; try saving again.")
                .textStyle(.body)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try saving again", action: onRetry)
                .buttonStyle(.blackBox(.primary, compact: true))
            // Not in the design: the screen has no back button, so this keeps a way out.
            Button("Back to Home", action: onLeave)
                .buttonStyle(.blackBox(.ghost))
        }
    }

    private var startFailed: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            Text("Trip didn’t start")
                .font(.custom(FontName.sansBold, size: 19, relativeTo: .title3))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(startFailureMessage ?? "If another drive is recording, finish it first, then try again.")
                .textStyle(.body)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.s10) {
                Button("Back", action: onLeave)
                    .buttonStyle(.blackBox(.secondary, compact: true))
                Button("Try again", action: onRetry)
                    .buttonStyle(.blackBox(.primary, compact: true))
            }
        }
    }
}
