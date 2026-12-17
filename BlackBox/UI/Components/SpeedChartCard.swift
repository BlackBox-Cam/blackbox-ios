import Charts
import SwiftUI

/// "Speed over time": the drive's speed as an `accent` line, a dashed average and a dot on the
/// top speed, with start time, average and end time below.
struct SpeedChartCard: View {
    let data: SpeedChartData

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            HStack {
                Text("Speed over time")
                    .textStyle(.caption, weight: .semibold)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                Text(data.unitLabel)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }

            Chart {
                ForEach(data.samples) { sample in
                    LineMark(
                        x: .value("Time", sample.time),
                        y: .value("Speed", sample.speed)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }

                RuleMark(y: .value("Average", data.averageSpeed))
                    .foregroundStyle(Palette.inkMuted.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))

                PointMark(
                    x: .value("Time", data.peak.time),
                    y: .value("Speed", data.peak.speed)
                )
                .foregroundStyle(Palette.accent)
                .symbolSize(80)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXScale(domain: data.start...max(data.end, data.start.addingTimeInterval(1)))
            .chartYScale(domain: 0...max(data.peak.speed * 1.06, 1))
            .frame(height: 96)
            .accessibilityLabel("Speed chart")
            .accessibilityValue(accessibilitySummary)

            HStack {
                Text(DisplayFormatting.timeOfDay(data.start))
                Spacer()
                Text("avg \(formatted(data.averageSpeed)) – – –")
                    .accessibilityHidden(true)
                Spacer()
                Text(DisplayFormatting.timeOfDay(data.end))
            }
            .textStyle(.timestamp)
            .foregroundStyle(Palette.inkMuted)
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.top, Spacing.s16)
        .padding(.bottom, Spacing.s12)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
    }

    private var accessibilitySummary: String {
        "Peaks at \(formatted(data.peak.speed)) \(data.unitLabel) at \(DisplayFormatting.timeOfDay(data.peak.time)), "
            + "average \(formatted(data.averageSpeed)) \(data.unitLabel)"
    }

    private func formatted(_ speed: Double) -> String {
        speed.formatted(.number.precision(.fractionLength(0)))
    }
}
