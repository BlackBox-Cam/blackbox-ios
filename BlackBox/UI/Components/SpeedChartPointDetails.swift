import SwiftUI

/// What a saved GPS point recorded, under the Speed over time chart: its time and speed,
/// "Point N of M", coordinates with Copy, then GPS accuracy and altitude, or a warning that the
/// point is estimated. With nothing chosen, it explains how to use the chart.
struct SpeedChartPointDetails: View {
    let data: SpeedChartData
    let selectedIndex: Int?
    let copied: Bool
    let onCopy: () -> Void

    /// Fixed so the card doesn't change height as points are chosen.
    static let height: CGFloat = 150

    var body: some View {
        Group {
            if let selectedIndex, data.samples.indices.contains(selectedIndex) {
                details(data.samples[selectedIndex], number: selectedIndex + 1)
            } else {
                hint
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .top)
    }

    private var hint: some View {
        VStack(spacing: Spacing.s8) {
            Image(systemName: "hand.tap")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
                .frame(width: 40, height: 40)
                .background(Palette.surfaceControl, in: .circle)
                .accessibilityHidden(true)
            Text("Tap or drag the chart")
                .textStyle(.body, weight: .semibold)
                .foregroundStyle(Palette.ink)
            Text("See the speed, place and GPS details saved at each point. Pinch or use + to zoom.")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
                .lineSpacing(2)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 18)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func details(_ sample: SpeedChartData.Sample, number: Int) -> some View {
        let point = sample.point
        return VStack(alignment: .leading, spacing: Spacing.s10) {
            header(sample, number: number)
            coordinatesRow(point)
            if point.isEstimated {
                estimatedNotice(before: number - 1)
            } else {
                HStack(spacing: Spacing.s8) {
                    figure("GPS accuracy", value: "±\(point.accuracyMetres.formatted(.number.precision(.fractionLength(0)))) m")
                    figure(
                        "Altitude",
                        value: point.altitudeMetres.map { "\($0.formatted(.number.precision(.fractionLength(0)))) m" } ?? "Not saved",
                        muted: point.altitudeMetres == nil
                    )
                }
            }
        }
    }

    private func header(_ sample: SpeedChartData.Sample, number: Int) -> some View {
        HStack(alignment: .top, spacing: Spacing.s8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(DisplayFormatting.timeWithSeconds(sample.time))
                    .font(.custom(FontName.numericMedium, size: 13, relativeTo: .footnote))
                    .foregroundStyle(Palette.inkMuted)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s4) {
                    Text(sample.speed.formatted(.number.precision(.fractionLength(0))))
                        .font(.custom(FontName.numericSemiBold, size: 28, relativeTo: .title))
                        .foregroundStyle(Palette.ink)
                    Text(data.unitLabel)
                        .font(.custom(FontName.sansMedium, size: 14, relativeTo: .subheadline))
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 0)

            Text("Point \(number) of \(data.samples.count)")
                .font(.custom(FontName.numericSemiBold, size: 12, relativeTo: .caption))
                .foregroundStyle(Palette.inkMuted)
                .lineLimit(1)
                .padding(.vertical, 5)
                .padding(.horizontal, Spacing.s10)
                .background(Palette.surfaceControl, in: .capsule)
        }
    }

    private func coordinatesRow(_ point: LocationPoint) -> some View {
        HStack(spacing: Spacing.s8) {
            VStack(alignment: .leading, spacing: 2) {
                caption("Coordinates")
                Text(coordinates(point))
                    .font(.custom(FontName.numericSemiBold, size: 14, relativeTo: .subheadline))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button(action: onCopy) {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? Icon.check.systemName : "doc.on.doc")
                    .textStyle(.label, weight: .semibold)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, Spacing.s12)
                    .frame(height: 36)
                    .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.sm))
                    .frame(minHeight: Metrics.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copied ? "Coordinates copied" : "Copy coordinates")
        }
        .padding(.vertical, 4)
        .padding(.leading, Spacing.s12)
        .padding(.trailing, 4)
        .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.md))
    }

    private func estimatedNotice(before index: Int) -> some View {
        HStack(alignment: .top, spacing: Spacing.s8) {
            Image(systemName: Icon.warning.systemName)
                .font(.system(size: 12, weight: .semibold))
                .accessibilityHidden(true)
            Group {
                if let fix = data.lastGoodFix(before: index) {
                    Text("\(Text("Estimated GPS point.").bold()) Signal was lost, so this repeats the last good fix from \(DisplayFormatting.timeWithSeconds(fix.time)).")
                } else {
                    Text("\(Text("Estimated GPS point.").bold()) Signal was lost, so this repeats the last good fix.")
                }
            }
            .textStyle(.label)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Palette.warning)
        .padding(.vertical, Spacing.s8)
        .padding(.horizontal, Spacing.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.warningSoft, in: .rect(cornerRadius: Radius.sm + 2))
        .accessibilityElement(children: .combine)
    }

    private func figure(_ title: String, value: String, muted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            caption(title)
            Text(value)
                .font(.custom(FontName.numericSemiBold, size: 14, relativeTo: .subheadline))
                .foregroundStyle(muted ? Palette.inkMuted : Palette.ink)
        }
        .padding(.horizontal, Spacing.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.custom(FontName.sansMedium, size: 11, relativeTo: .caption2))
            .foregroundStyle(Palette.inkMuted)
    }

    private func coordinates(_ point: LocationPoint) -> String {
        DisplayFormatting.coordinate(latitude: point.latitude, longitude: point.longitude)
    }
}
