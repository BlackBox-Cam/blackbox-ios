import SwiftUI

/// Home's storage card: "6.2 of 20 GB", a meter, and what that means for the driver.
struct StorageCard: View {
    let usedBytes: Int64
    let capGB: Int?
    let usageFraction: Double?
    let recordingTimeLeft: String?
    let isWarning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Storage")
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)

                Spacer()

                if let capGB {
                    Text("\(usedGB) \(Text("of \(capGB.formatted(.number)) GB").foregroundStyle(Palette.inkMuted))")
                        .font(Typography.numericLabel.font(weight: .semibold))
                        .foregroundStyle(Palette.ink)
                } else {
                    Text("\(DisplayFormatting.fileSize(usedBytes)) used")
                        .font(Typography.numericLabel.font(weight: .semibold))
                        .foregroundStyle(Palette.ink)
                }
            }

            if let usageFraction {
                MeterBar(
                    fraction: usageFraction,
                    accessibilityLabel: "Storage used",
                    tint: isWarning ? Palette.warning : Palette.accent
                )
            }

            Text(recordingTimeLeft ?? "No storage limit set")
                .textStyle(.label, weight: .medium)
                .foregroundStyle(Palette.inkMuted)
        }
        .cardStyle()
    }

    /// Used space in GB to one decimal, to sit beside the GB limit.
    private var usedGB: String {
        (Double(usedBytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(1)))
    }
}

#Preview {
    StorageCard(
        usedBytes: 6_657_199_308,
        capGB: 20,
        usageFraction: 0.31,
        recordingTimeLeft: "About 55 hours of recording left",
        isWarning: false
    )
    .padding()
    .background(Palette.surface)
}
