import SwiftUI

/// The playback bar: `accent` progress on a `surfaceControl` track, gaps where recorded
/// segments join, a 22pt thumb, and elapsed and remaining time below. Drag anywhere on it
/// to seek; VoiceOver swipes up or down to move 10 seconds.
struct PlayerScrubber: View {
    let progress: Double
    let segmentBoundaries: [Double]
    /// A merged clip's parts, as shares of its length: the track is drawn in each part's
    /// colour in place of the progress fill.
    var partFractions: [Double] = []
    /// Marked moments (ink flags) and suggested ones (warning flags) above the bar. Tapping one
    /// plays from it.
    var moments: [VideoPlayerViewModel.MomentMark] = []
    var onMoment: ((VideoPlayerViewModel.MomentMark) -> Void)?
    /// Where this camera view has no footage, drawn as short hatched marks.
    var gapFractions: [Double] = []
    let elapsed: String
    let remaining: String
    let accessibilityPosition: String
    let onBegin: () -> Void
    let onScrub: (Double) -> Void
    let onEnd: () -> Void
    let onSkip: (Double) -> Void

    @State private var isDragging = false

    private let trackHeight: CGFloat = 6
    private let thumbSize: CGFloat = 22

    var body: some View {
        VStack(spacing: Spacing.s4) {
            if !moments.isEmpty {
                momentRow
            }
            VStack(spacing: Spacing.s4) {
                GeometryReader { proxy in
                    let width = proxy.size.width

                    ZStack(alignment: .leading) {
                        if partFractions.isEmpty {
                            Capsule()
                                .fill(Palette.surfaceControl)
                                .frame(height: trackHeight)

                            Capsule()
                                .fill(Palette.accent)
                                .frame(width: max(width * progress, 0), height: trackHeight)
                        } else {
                            partTrack(width: width)
                        }

                        ForEach(gapFractions, id: \.self) { gap in
                            CameraGapMark()
                                .frame(width: max(width * 0.022, 6), height: 9)
                                .offset(x: width * gap - max(width * 0.022, 6) / 2)
                                .accessibilityHidden(true)
                        }

                        ForEach(segmentBoundaries, id: \.self) { boundary in
                            Rectangle()
                                .fill(Palette.surface)
                                .frame(width: 2, height: trackHeight)
                                .offset(x: width * boundary - 1)
                        }

                        Circle()
                            .fill(Palette.ink)
                            .frame(width: thumbSize, height: thumbSize)
                            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
                            .offset(x: width * progress - thumbSize / 2)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if !isDragging {
                                    isDragging = true
                                    onBegin()
                                }
                                onScrub(value.location.x / max(width, 1))
                            }
                            .onEnded { value in
                                onScrub(value.location.x / max(width, 1))
                                isDragging = false
                                onEnd()
                            }
                    )
                }
                .frame(height: Metrics.touch)

                HStack {
                    Text(elapsed)
                    Spacer()
                    Text(remaining)
                }
                .textStyle(.numericLabel)
                .foregroundStyle(Palette.inkMuted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue(accessibilityPosition)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onSkip(VideoPlayerViewModel.skipInterval)
                case .decrement: onSkip(-VideoPlayerViewModel.skipInterval)
                @unknown default: break
                }
            }
        }
    }

    /// The flags above the bar, each a 28pt-wide button centred on its moment.
    private var momentRow: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                ForEach(moments) { moment in
                    Button {
                        onMoment?(moment)
                    } label: {
                        Image(systemName: Icon.moment.systemName)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(moment.isSuggested ? Palette.warning : Palette.ink)
                            .frame(width: 28, height: 22)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .offset(x: proxy.size.width * moment.fraction - 14)
                    .accessibilityLabel(moment.isSuggested ? "Suggested moment" : "Marked moment")
                    .accessibilityValue(DisplayFormatting.timeWithSeconds(moment.id))
                }
            }
        }
        .frame(height: 22)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Moments")
    }

    /// One coloured piece per part, 3pt apart, rounded only at the ends.
    private func partTrack(width: CGFloat) -> some View {
        let gap: CGFloat = 3
        let available = max(width - gap * CGFloat(max(partFractions.count - 1, 0)), 0)
        let lastIndex = partFractions.count - 1

        return HStack(spacing: gap) {
            ForEach(Array(partFractions.enumerated()), id: \.offset) { index, fraction in
                UnevenRoundedRectangle(
                    topLeadingRadius: index == 0 ? trackHeight / 2 : 2,
                    bottomLeadingRadius: index == 0 ? trackHeight / 2 : 2,
                    bottomTrailingRadius: index == lastIndex ? trackHeight / 2 : 2,
                    topTrailingRadius: index == lastIndex ? trackHeight / 2 : 2
                )
                .fill(MergePartColor.fill(forPartAt: index))
                .frame(width: available * fraction, height: trackHeight)
            }
        }
    }
}

/// Warning stripes on a short rounded bar: no footage from this camera here.
private struct CameraGapMark: View {
    var body: some View {
        Canvas { context, size in
            var stripes = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                stripes.move(to: CGPoint(x: x, y: size.height))
                stripes.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 4
            }
            context.stroke(stripes, with: .color(Palette.warning), lineWidth: 2)
        }
        .clipShape(.rect(cornerRadius: 2))
    }
}
