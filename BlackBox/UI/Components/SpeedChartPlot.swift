import SwiftUI

/// Draws the Speed over time chart for one time window: speed gridlines labelled on the left,
/// the dashed average, the `accent` line with a soft fill, a dot per saved point (estimated
/// points hollow in `warning`, the top speed larger), and the selected point with its speed.
struct SpeedChartPlot: View {
    let data: SpeedChartData
    /// Seconds from the start of the drive shown, left to right.
    let window: ClosedRange<TimeInterval>
    let zoom: Int
    let selectedIndex: Int?

    /// Room on the left for the speed labels.
    static let gutter: CGFloat = 28
    private static let plotTop: CGFloat = 24
    private static let plotBottomInset: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            draw(in: context, size: size)
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
    }

    // MARK: Scale

    /// 25 per gridline, or 50 once the top speed is over 80.
    private var gridStep: Double { data.peak.speed > 80 ? 50 : 25 }

    private var maximumSpeed: Double {
        (data.peak.speed / gridStep).rounded(.up) * gridStep + gridStep * 0.25
    }

    private func x(_ point: SpeedChartData.Point, width: CGFloat) -> CGFloat {
        let span = max(window.upperBound - window.lowerBound, 1)
        return Self.gutter + (data.offset(of: point) - window.lowerBound) / span * (width - Self.gutter)
    }

    private func y(_ speed: Double, height: CGFloat) -> CGFloat {
        let bottom = height - Self.plotBottomInset
        return bottom - speed / maximumSpeed * (bottom - Self.plotTop)
    }

    /// The points inside the window, plus one either side so the line runs to the edges.
    private var visiblePoints: ArraySlice<SpeedChartData.Point> {
        let points = data.points
        var first = 0
        var last = points.count - 1
        while first < points.count - 1 && data.offset(of: points[first + 1]) < window.lowerBound { first += 1 }
        while last > 0 && data.offset(of: points[last - 1]) > window.upperBound { last -= 1 }
        return points[first...last]
    }

    // MARK: Drawing

    private func draw(in context: GraphicsContext, size: CGSize) {
        let width = size.width
        let height = size.height
        let bottom = height - Self.plotBottomInset

        // Gridlines and their speed labels.
        for speed in stride(from: 0, through: maximumSpeed, by: gridStep) {
            let lineY = y(speed, height: height)
            var line = Path()
            line.move(to: CGPoint(x: Self.gutter, y: lineY))
            line.addLine(to: CGPoint(x: width, y: lineY))
            context.stroke(line, with: .color(Palette.line), lineWidth: 1)
            context.draw(
                Text(speed.formatted(.number.precision(.fractionLength(0))))
                    .font(.custom(FontName.numericMedium, size: 10))
                    .foregroundStyle(Palette.inkMuted),
                at: CGPoint(x: 0, y: lineY),
                anchor: .leading
            )
        }

        var plot = context
        plot.clip(to: Path(CGRect(x: Self.gutter - 6, y: 0, width: width - Self.gutter + 12, height: height)))

        // Average.
        var average = Path()
        let averageY = y(data.averageSpeed, height: height)
        average.move(to: CGPoint(x: Self.gutter, y: averageY))
        average.addLine(to: CGPoint(x: width, y: averageY))
        plot.stroke(average, with: .color(Palette.inkMuted.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

        // Line and fill.
        let visible = visiblePoints
        var line = Path()
        for point in visible {
            let location = CGPoint(x: x(point, width: width), y: y(point.speed, height: height))
            if point.id == visible.first?.id { line.move(to: location) } else { line.addLine(to: location) }
        }
        if let first = visible.first, let last = visible.last {
            var area = line
            area.addLine(to: CGPoint(x: x(last, width: width), y: bottom))
            area.addLine(to: CGPoint(x: x(first, width: width), y: bottom))
            area.closeSubpath()
            plot.fill(area, with: .color(Palette.accent.opacity(0.1)))
        }
        plot.stroke(line, with: .color(Palette.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

        // A dot per saved point.
        for point in visible where point.id != selectedIndex {
            let center = CGPoint(x: x(point, width: width), y: y(point.speed, height: height))
            if point.isEstimated {
                let dot = circle(at: center, radius: 3.4)
                plot.fill(dot, with: .color(Palette.surfaceRaised))
                plot.stroke(dot, with: .color(Palette.warning), lineWidth: 1.6)
            } else if point.id == data.peakIndex {
                let dot = circle(at: center, radius: 4.5)
                plot.fill(dot, with: .color(Palette.accent))
                plot.stroke(dot, with: .color(Palette.surfaceRaised), lineWidth: 1.6)
            } else {
                plot.fill(circle(at: center, radius: zoom >= 2 ? 3 : 2.2), with: .color(Palette.accent))
            }
        }

        if let selectedIndex, data.points.indices.contains(selectedIndex) {
            drawSelection(data.points[selectedIndex], in: plot, width: width, height: height)
        }
    }

    /// A dashed rule, a ring on the point, and its speed in an `ink` tag at the top.
    private func drawSelection(_ point: SpeedChartData.Point, in context: GraphicsContext, width: CGFloat, height: CGFloat) {
        let pointX = x(point, width: width)
        let pointY = y(point.speed, height: height)

        var rule = Path()
        rule.move(to: CGPoint(x: pointX, y: 18))
        rule.addLine(to: CGPoint(x: pointX, y: height - Self.plotBottomInset))
        context.stroke(rule, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 1.2, dash: [2, 3]))

        let ring = circle(at: CGPoint(x: pointX, y: pointY), radius: 6.5)
        context.fill(ring, with: .color(Palette.surfaceRaised))
        context.stroke(ring, with: .color(Palette.ink), lineWidth: 2.4)

        let label = context.resolve(
            Text("\(point.speed.formatted(.number.precision(.fractionLength(0)))) \(data.unitLabel)")
                .font(.custom(FontName.numericSemiBold, size: 11))
                .foregroundStyle(Palette.surfaceRaised)
        )
        let labelSize = label.measure(in: CGSize(width: 200, height: 20))
        let tagWidth = max(58, labelSize.width + 16)
        let tagX = min(max(Self.gutter, pointX - tagWidth / 2), width - tagWidth)
        let tag = CGRect(x: tagX, y: 1, width: tagWidth, height: 17)
        context.fill(Path(roundedRect: tag, cornerRadius: 8.5), with: .color(Palette.ink))
        context.draw(label, at: CGPoint(x: tag.midX, y: tag.midY), anchor: .center)
    }

    private func circle(at center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private var accessibilityLabel: String {
        let speed = { (value: Double) in value.formatted(.number.precision(.fractionLength(0))) }
        let from = DisplayFormatting.timeOfDay(data.start.addingTimeInterval(window.lowerBound))
        let to = DisplayFormatting.timeOfDay(data.start.addingTimeInterval(window.upperBound))
        return "Speed over time, peak \(speed(data.peak.speed)) \(data.unitLabel), "
            + "average \(speed(data.averageSpeed)) \(data.unitLabel), showing \(from) to \(to)"
    }
}
