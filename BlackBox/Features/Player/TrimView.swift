import SwiftUI

struct TrimView: View {
    @Environment(\.dismiss) private var dismiss

    let totalDurationSeconds: Double
    let originalFileSizeBytes: Int64
    let onConfirm: (ClosedRange<Double>) -> Void

    @State private var startFraction: Double = 0
    @State private var endFraction: Double = 1

    private let minimumSelectionFraction: Double = 0.01

    var body: some View {
        NavigationStack {
            VStack {
                TrimTimelineView(
                    startFraction: $startFraction,
                    endFraction: $endFraction,
                    minimumSelectionFraction: minimumSelectionFraction,
                    formattedStartTime: formattedTime(for: selectedStartSeconds),
                    formattedEndTime: formattedTime(for: selectedEndSeconds)
                )

                TrimSelectionDetailsView(
                    formattedDuration: formattedTime(for: selectedDurationSeconds),
                    formattedEstimatedSize: estimatedFileSizeBytes.formatted(.byteCount(style: .file))
                )

                Spacer()

                TrimActionBar(
                    onCancel: { dismiss() },
                    onConfirm: {
                        onConfirm(selectedRange)
                        dismiss()
                    }
                )
            }
            .padding()
            .navigationTitle("Trim Clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var selectedRange: ClosedRange<Double> {
        selectedStartSeconds...selectedEndSeconds
    }

    private var selectedStartSeconds: Double {
        totalDurationSeconds * startFraction
    }

    private var selectedEndSeconds: Double {
        totalDurationSeconds * endFraction
    }

    private var selectedDurationSeconds: Double {
        max(0, selectedEndSeconds - selectedStartSeconds)
    }

    private var estimatedFileSizeBytes: Int64 {
        guard totalDurationSeconds > 0 else { return 0 }
        let ratio = selectedDurationSeconds / totalDurationSeconds
        return Int64(Double(originalFileSizeBytes) * ratio)
    }

    private func formattedTime(for seconds: Double) -> String {
        let totalSeconds = max(Int(seconds.rounded(.down)), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let remainingSeconds = totalSeconds % 60

        if hours > 0 {
            return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(remainingSeconds))"
        }

        return "\(twoDigits(minutes)):\(twoDigits(remainingSeconds))"
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }
}

private struct TrimTimelineView: View {
    @Binding var startFraction: Double
    @Binding var endFraction: Double

    let minimumSelectionFraction: Double
    let formattedStartTime: String
    let formattedEndTime: String

    var body: some View {
        VStack(alignment: .leading) {
            Text("Drag the markers to select a range")
                .font(.caption)
                .foregroundStyle(.secondary)

            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary)
                        .frame(height: 12)

                    Capsule()
                        .fill(.tint)
                        .frame(
                            width: max(CGFloat(endFraction - startFraction) * width, 0),
                            height: 12
                        )
                        .offset(x: CGFloat(startFraction) * width)

                    TrimMarkerView(title: "Start")
                        .offset(x: markerOffset(for: startFraction, width: width))
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(
                                        from: value.location.x,
                                        width: width
                                    )
                                    startFraction = min(fraction, endFraction - minimumSelectionFraction)
                                }
                        )
                        .accessibilityValue(formattedStartTime)

                    TrimMarkerView(title: "End")
                        .offset(x: markerOffset(for: endFraction, width: width))
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(
                                        from: value.location.x,
                                        width: width
                                    )
                                    endFraction = max(fraction, startFraction + minimumSelectionFraction)
                                }
                        )
                        .accessibilityValue(formattedEndTime)
                }
            }
            .frame(height: 56)

            HStack {
                Text(formattedStartTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                Text(formattedEndTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func clampedFraction(from locationX: CGFloat, width: CGFloat) -> Double {
        let rawValue = Double(locationX / width)
        return min(max(rawValue, 0), 1)
    }

    private func markerOffset(for fraction: Double, width: CGFloat) -> CGFloat {
        CGFloat(fraction) * width - 18
    }
}

private struct TrimMarkerView: View {
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4)
                .fill(.background)
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: "line.3.horizontal.decrease")
                        .foregroundStyle(.primary)
                        .accessibilityHidden(true)
                }
                .shadow(radius: 2)

            Capsule()
                .fill(.tint)
                .frame(width: 4, height: 18)
        }
        .frame(width: 36)
        .accessibilityLabel(title)
        .accessibilityHint("Drag to adjust the trim range")
    }
}

private struct TrimSelectionDetailsView: View {
    let formattedDuration: String
    let formattedEstimatedSize: String

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Duration")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(formattedDuration)
                    .font(.title3.bold())
            }

            Spacer()

            VStack(alignment: .trailing) {
                Text("Estimated Size")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(formattedEstimatedSize)
                    .font(.title3.bold())
            }
        }
        .padding(.top)
    }
}

private struct TrimActionBar: View {
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        HStack {
            Button("Cancel", action: onCancel)
                .buttonStyle(.bordered)

            Spacer()

            Button("Save Clip", systemImage: "checkmark", action: onConfirm)
                .buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    TrimView(
        totalDurationSeconds: 245,
        originalFileSizeBytes: 128_000_000,
        onConfirm: { _ in }
    )
}
