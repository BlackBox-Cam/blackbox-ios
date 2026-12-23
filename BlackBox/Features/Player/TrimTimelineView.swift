import SwiftUI
import UIKit

/// The trim strip: the kept part is framed in `accent` with a 16pt handle on each side;
/// the parts outside it are dimmed.
struct TrimTimelineView: View {
    @Binding var startFraction: Double
    @Binding var endFraction: Double

    let frames: [UIImage]
    let minimumSelectionFraction: Double
    let formattedStartTime: String
    let formattedEndTime: String
    var hint: String? = "Drag the handles to choose the part you want to keep"
    /// A marked moment's place on the strip: a white line with a flag above it.
    var markerFraction: Double?

    private let handleWidth: CGFloat = 16
    private let accessibilityStep = 0.01

    var body: some View {
        VStack(spacing: Spacing.s10) {
            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                let startX = CGFloat(startFraction) * width
                let endX = CGFloat(endFraction) * width

                ZStack(alignment: .leading) {
                    TrimFilmstrip(frames: frames)
                        .clipShape(.rect(cornerRadius: Radius.sm))
                        .padding(.vertical, Spacing.s4)
                        .accessibilityHidden(true)

                    // Dim what will be cut.
                    Palette.camera.opacity(0.6)
                        .frame(width: startX)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.sm, bottomLeadingRadius: Radius.sm))
                        .padding(.vertical, Spacing.s4)

                    Palette.camera.opacity(0.6)
                        .frame(width: max(width - endX, 0))
                        .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: Radius.sm, topTrailingRadius: Radius.sm))
                        .padding(.vertical, Spacing.s4)
                        .offset(x: endX)

                    // The kept part.
                    RoundedRectangle(cornerRadius: Radius.sm)
                        .strokeBorder(Palette.accent, lineWidth: 3)
                        .frame(width: max(endX - startX, handleWidth * 2))
                        .offset(x: startX)
                        .accessibilityHidden(true)

                    TrimHandle(edge: .leading, width: handleWidth)
                        .offset(x: startX)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(from: value.location.x, width: width)
                                    startFraction = min(fraction, endFraction - minimumSelectionFraction)
                                }
                        )
                        .accessibilityLabel("Start")
                        .accessibilityValue(formattedStartTime)
                        .accessibilityAdjustableAction { direction in
                            let delta = direction == .increment ? accessibilityStep : -accessibilityStep
                            startFraction = min(max(startFraction + delta, 0), endFraction - minimumSelectionFraction)
                        }

                    if let markerFraction {
                        let x = CGFloat(markerFraction) * width
                        Rectangle()
                            .fill(.white)
                            .frame(width: 2, height: 72)
                            .offset(x: x - 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        Image(systemName: Icon.moment.systemName)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 16)
                            .offset(x: x - 8, y: -46)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }

                    TrimHandle(edge: .trailing, width: handleWidth)
                        .offset(x: endX - handleWidth)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(from: value.location.x, width: width)
                                    endFraction = max(fraction, startFraction + minimumSelectionFraction)
                                }
                        )
                        .accessibilityLabel("End")
                        .accessibilityValue(formattedEndTime)
                        .accessibilityAdjustableAction { direction in
                            let delta = direction == .increment ? accessibilityStep : -accessibilityStep
                            endFraction = max(min(endFraction + delta, 1), startFraction + minimumSelectionFraction)
                        }
                }
            }
            .frame(height: 60)
            .padding(.top, markerFraction == nil ? 0 : 22)

            if let hint {
                Text(hint)
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func clampedFraction(from locationX: CGFloat, width: CGFloat) -> Double {
        let rawValue = Double(locationX / width)
        return min(max(rawValue, 0), 1)
    }
}
