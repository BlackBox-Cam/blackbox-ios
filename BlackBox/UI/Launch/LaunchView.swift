import SwiftUI

/// What BlackBox shows while it starts, and if it can't.
///
/// It takes over from the system launch screen (`LaunchMark` on `surface`) without a jump:
/// the logo's mark sits exactly where the launch image put it, then the wordmark draws in.
/// If starting takes longer than the logo, the steps appear under it; if starting fails,
/// a message and Try again replace them.
struct LaunchView: View {
    /// The step under way, or `nil` when every step is done.
    let step: LaunchStep?
    let isFailed: Bool
    var failure: LaunchFailure = .general
    let onRetry: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date.now
    @State private var isSettled = false

    /// The launch image is 306pt tall and centred on the screen, with the mark in its top
    /// 173pt; the drawn logo's canvas starts 0.27pt lower (the image's viewBox starts at y -1).
    private static let logoTopAboveCenter: CGFloat = 152.73
    /// Centres the mark, rather than the whole logo, on the screen, as the launch image does.
    private static let logoNudgeX: CGFloat = 0.67
    /// The steps and the error message start 251pt below the logo's top.
    private static let contentTopBelowLogo: CGFloat = 251

    /// The steps fade and rise in once the logo has finished drawing.
    private static let revealDelay: TimeInterval = 2.05
    private static let revealDuration: TimeInterval = 0.45

    var body: some View {
        ZStack {
            Palette.surface
                .ignoresSafeArea()

            GeometryReader { proxy in
                TimelineView(.animation(paused: isSettled)) { timeline in
                    let time = elapsed(at: timeline.date)

                    VStack(spacing: 0) {
                        LaunchLogoView(elapsed: time)
                            .offset(x: Self.logoNudgeX)
                            .padding(.bottom, Self.contentTopBelowLogo - LaunchLogoView.size.height)

                        if isFailed {
                            failureMessage
                        } else {
                            let reveal = revealProgress(at: time)
                            stepList
                                .opacity(reveal)
                                .offset(y: (1 - reveal) * 6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, max(proxy.size.height / 2 - Self.logoTopAboveCenter, 0))
                    .padding(.horizontal, Spacing.s20)
                }
            }
            .ignoresSafeArea()

            if isFailed {
                VStack {
                    Spacer()
                    Button("Try again", action: onRetry)
                        .buttonStyle(.blackBox(.primary))
                }
                .padding(.horizontal, Spacing.s20)
                .padding(.bottom, Spacing.s16)
            }
        }
        .task {
            // Stop redrawing once the logo and the steps have finished arriving.
            guard !reduceMotion else {
                isSettled = true
                return
            }
            try? await Task.sleep(for: .seconds(Self.revealDelay + Self.revealDuration))
            isSettled = true
        }
    }

    private var stepList: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            ForEach(LaunchStep.allCases) { launchStep in
                LaunchStepRow(title: launchStep.title, status: status(of: launchStep))
            }
        }
        .frame(width: 260, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var failureMessage: some View {
        VStack(spacing: Spacing.s10) {
            Image(systemName: failure.systemImage)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Palette.warning)
                .frame(width: 60, height: 60)
                .background(Palette.warningSoft, in: .circle)
                .accessibilityHidden(true)

            Text(failure.title)
                .textStyle(.headline)
                .foregroundStyle(Palette.ink)
                .padding(.top, Spacing.s6)

            Text(failure.message)
                .textStyle(.body)
                .foregroundStyle(Palette.inkMuted)
                .lineSpacing(Spacing.s4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 310)
        .accessibilityElement(children: .combine)
    }

    private func status(of launchStep: LaunchStep) -> LaunchStepRow.Status {
        guard let step else { return .done }
        if launchStep.rawValue < step.rawValue { return .done }
        return launchStep == step ? .active : .waiting
    }

    /// Time into the launch animation; past the end with Reduce Motion on or after a failure,
    /// so the logo shows finished.
    private func elapsed(at date: Date) -> TimeInterval {
        if reduceMotion || isFailed { return .infinity }
        return date.timeIntervalSince(startDate)
    }

    private func revealProgress(at elapsed: TimeInterval) -> Double {
        let local = (elapsed - Self.revealDelay) / Self.revealDuration
        return UnitCurve.easeOut.value(at: min(max(local, 0), 1))
    }
}

#Preview("Loading") {
    LaunchView(step: .loadingSettings, isFailed: false, onRetry: {})
}

#Preview("Couldn't start") {
    LaunchView(step: nil, isFailed: true, onRetry: {})
}

#Preview("Phone locked") {
    LaunchView(step: nil, isFailed: true, failure: .locked, onRetry: {})
}

#Preview("Key missing") {
    LaunchView(step: nil, isFailed: true, failure: .keyMissing, onRetry: {})
}

#Preview("Light") {
    LaunchView(step: .checkingStorage, isFailed: false, onRetry: {})
        .preferredColorScheme(.light)
}
