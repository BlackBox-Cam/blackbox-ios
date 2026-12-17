import SwiftUI

/// The full BlackBox logo (mark and wordmark) as the loading screen draws it: the mark is
/// there from the first frame, matching the system launch screen, then each wordmark outline
/// is traced in turn and the letters fill in.
///
/// The view draws whatever moment `elapsed` names, so a `TimelineView` drives it and a
/// finished or reduce-motion logo is just `elapsed` past `drawDuration`.
struct LaunchLogoView: View {
    /// Seconds since the logo started drawing.
    let elapsed: TimeInterval

    /// The logo's size on screen (231 × 218 in the design).
    static let size = CGSize(width: 231, height: 218)

    /// How long the wordmark takes to trace and fill. `AppLauncher.logoDuration` matches it.
    static let drawDuration: TimeInterval = fillDelay + fillDuration

    // Timings from the design: each outline traces for 85% of 1.2s and then its stroke fades,
    // starting 0.05s after the one before; the fill eases in over 0.45s from 1.5s.
    private static let strokeDuration: TimeInterval = 1.2
    private static let traceShare = 0.85
    private static let outlineStagger: TimeInterval = 0.05
    private static let fillDelay: TimeInterval = 1.5
    private static let fillDuration: TimeInterval = 0.45
    /// Stroke width in the logo's own 867-wide drawing space.
    private static let strokeWidth: CGFloat = 4

    var body: some View {
        let ink = Palette.logoInk
        let strokes = BlackBoxLogoOutlines.wordmarkOutlinePaths.indices.map { Self.stroke(of: $0, at: elapsed) }
        let fill = Self.fillOpacity(at: elapsed)

        Canvas { context, size in
            let scale = size.width / BlackBoxLogoOutlines.canvasSize.width
            context.scaleBy(x: scale, y: scale)
            let evenOdd = FillStyle(eoFill: true)

            context.fill(BlackBoxLogoOutlines.markPath, with: .color(ink), style: evenOdd)

            for (outline, stroke) in zip(BlackBoxLogoOutlines.wordmarkOutlinePaths, strokes) where stroke.opacity > 0 {
                var layer = context
                layer.opacity = stroke.opacity
                layer.stroke(
                    outline.trimmedPath(from: 0, to: stroke.traced),
                    with: .color(ink),
                    style: StrokeStyle(lineWidth: Self.strokeWidth, lineJoin: .round)
                )
            }

            if fill > 0 {
                var layer = context
                layer.opacity = fill
                layer.fill(BlackBoxLogoOutlines.wordmarkPath, with: .color(ink), style: evenOdd)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement()
        .accessibilityLabel("BlackBox")
        .accessibilityAddTraits(.isImage)
    }

    /// How much of outline `index` is traced, and how visible its stroke is, at `time`.
    private static func stroke(of index: Int, at time: TimeInterval) -> (traced: CGFloat, opacity: Double) {
        let local = (time - Double(index) * outlineStagger) / strokeDuration
        guard local > 0, local < 1 else { return (1, 0) }
        if local < traceShare {
            return (CGFloat(UnitCurve.easeInOut.value(at: local / traceShare)), 1)
        }
        let fade = UnitCurve.easeInOut.value(at: (local - traceShare) / (1 - traceShare))
        return (1, 1 - fade)
    }

    private static func fillOpacity(at time: TimeInterval) -> Double {
        let local = (time - fillDelay) / fillDuration
        return UnitCurve.easeOut.value(at: min(max(local, 0), 1))
    }
}

#Preview("Drawing") {
    TimelineView(.animation) { timeline in
        let elapsed = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3)
        LaunchLogoView(elapsed: elapsed)
    }
    .padding()
    .background(Palette.surface)
}
