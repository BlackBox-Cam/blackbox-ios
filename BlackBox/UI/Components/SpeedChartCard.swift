import Charts
import SwiftUI

/// "Speed over time": the drive's speed as an `accent` line, a dashed average and a dot on the
/// top speed, with start time, average and end time below.
struct SpeedChartCard: View {
    let data: SpeedChartData
    @State private var zoom = 1.0
    @State private var center: Date?
    @State private var selectedIndex: Int?
    @GestureState private var magnification = 1.0

    private let maximumZoom = 16.0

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
                ForEach(data.plottedSamples(in: domain, selectedIndex: selectedIndex)) { sample in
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

                if domain.contains(data.peak.time) {
                    PointMark(
                        x: .value("Time", data.peak.time),
                        y: .value("Speed", data.peak.speed)
                    )
                    .foregroundStyle(Palette.accent)
                    .symbolSize(80)
                }

                if let selected, domain.contains(selected.time) {
                    RuleMark(x: .value("Selected time", selected.time))
                        .foregroundStyle(Palette.inkMuted)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    PointMark(x: .value("Time", selected.time), y: .value("Speed", selected.speed))
                        .foregroundStyle(Palette.ink)
                        .symbolSize(64)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXScale(domain: domain)
            .chartYScale(domain: 0...max(data.peak.speed * 1.06, data.averageSpeed, 1))
            .chartPlotStyle { $0.clipped() }
            .chartXSelection(value: chartSelection)
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($magnification) { value, scale, _ in scale = value.magnification }
                    .onEnded { value in zoom = boundedZoom(zoom * value.magnification) }
            )
            .frame(height: 120)
            .accessibilityLabel("Speed chart")
            .accessibilityValue(accessibilitySummary)

            HStack {
                Text(DisplayFormatting.timeWithSeconds(domain.lowerBound))
                Spacer()
                Text("avg \(formatted(data.averageSpeed)) – – –")
                    .accessibilityHidden(true)
                Spacer()
                Text(DisplayFormatting.timeWithSeconds(domain.upperBound))
            }
            .textStyle(.timestamp)
            .foregroundStyle(Palette.inkMuted)

            chartControls
            if let selected { SpeedChartPointDetails(sample: selected, unit: data.unitLabel) }
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.top, Spacing.s16)
        .padding(.bottom, Spacing.s12)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
    }

    private var selected: SpeedChartData.Sample? {
        guard let selectedIndex, data.samples.indices.contains(selectedIndex) else { return nil }
        return data.samples[selectedIndex]
    }

    private var domain: ClosedRange<Date> {
        data.window(
            zoom: boundedZoom(zoom * magnification),
            center: center ?? data.start.addingTimeInterval(data.duration / 2)
        )
    }

    private var chartSelection: Binding<Date?> {
        Binding {
            selected?.time
        } set: { time in
            guard magnification == 1, let time, let index = data.nearestIndex(to: time, in: domain) else { return }
            selectedIndex = index
        }
    }

    private var chartControls: some View {
        VStack(alignment: .leading, spacing: Spacing.s4) {
            HStack {
                Button("Zoom out", systemImage: "minus.magnifyingglass") { applyZoom(zoom / 2) }
                    .buttonStyle(.icon)
                    .disabled(zoom == 1)
                Button("Zoom in", systemImage: "plus.magnifyingglass") { applyZoom(zoom * 2) }
                    .buttonStyle(.icon)
                    .disabled(zoom == maximumZoom)
                Spacer()
                if zoom > 1 {
                    Button("Reset zoom") { applyZoom(1) }
                        .buttonStyle(.blackBox(.pill))
                }
            }

            Slider(
                value: Binding(
                    get: { Double(selectedIndex ?? 0) },
                    set: { value in
                        let index = Int(value.rounded())
                        guard data.samples.indices.contains(index) else { return }
                        let time = data.samples[index].time
                        selectedIndex = index
                        if !domain.contains(time) { center = time }
                    }
                ),
                in: 0...Double(data.samples.count - 1),
                step: 1
            ) {
                Text("Scrub saved speed points")
            }
            .tint(Palette.accent)
            .accessibilityValue(
                selected.map { "\(DisplayFormatting.timeWithSeconds($0.time)), \(formatted($0.speed)) \(data.unitLabel)" }
                    ?? "No point selected"
            )
        }
    }

    private func applyZoom(_ factor: Double) {
        center = selected?.time ?? domain.lowerBound.addingTimeInterval(
            domain.upperBound.timeIntervalSince(domain.lowerBound) / 2
        )
        zoom = boundedZoom(factor)
    }

    private func boundedZoom(_ factor: Double) -> Double { min(max(factor, 1), maximumZoom) }

    private var accessibilitySummary: String {
        "Peaks at \(formatted(data.peak.speed)) \(data.unitLabel) at \(DisplayFormatting.timeOfDay(data.peak.time)), "
            + "average \(formatted(data.averageSpeed)) \(data.unitLabel)"
    }

    private func formatted(_ speed: Double) -> String {
        speed.formatted(.number.precision(.fractionLength(0)))
    }
}


private struct SpeedChartPointDetails: View {
    let sample: SpeedChartData.Sample
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s6) {
            Text("\(DisplayFormatting.timeWithSeconds(sample.time)) · \(sample.speed.formatted(.number.precision(.fractionLength(1)))) \(unit)")
                .textStyle(.bodyStrong)
                .foregroundStyle(Palette.ink)

            let point = sample.point
            Text(DisplayFormatting.coordinate(latitude: point.latitude, longitude: point.longitude))
                .textStyle(.numericLabel)
                .foregroundStyle(Palette.inkMuted)
            if point.isEstimated {
                Text("Estimated GPS point")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            } else if point.accuracyMetres >= 0 {
                Text("GPS accuracy ±\(point.accuracyMetres.formatted(.number.precision(.fractionLength(0)))) m")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            if let altitude = point.altitudeMetres {
                Text("Altitude \(altitude.formatted(.number.precision(.fractionLength(0)))) m")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.s12)
        .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.sm))
        .accessibilityElement(children: .combine)
    }
}
