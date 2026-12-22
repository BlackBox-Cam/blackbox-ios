import SwiftUI

/// Top of Settings' Storage group: "Used 6.2 of 20 GB", a meter, and the split
/// "Drives 5.99 GB · Clips 214 MB". With no limit set it shows the total only.
struct StorageUsageBlock: View {
    let breakdown: StorageBreakdown?
    /// The storage limit in GB; 0 means no limit.
    let capGB: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Used")
                    .textStyle(.bodyStrong, weight: .medium)
                    .foregroundStyle(Palette.ink)

                Spacer()

                if let breakdown {
                    usedText(breakdown.totalBytes)
                        .font(Typography.numericLabel.font(weight: .semibold))
                        .foregroundStyle(Palette.ink)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if let breakdown, let fraction = usageFraction(breakdown.totalBytes) {
                MeterBar(
                    fraction: fraction,
                    accessibilityLabel: "Storage used",
                    tint: isNearlyFull(breakdown.totalBytes) ? Palette.warning : Palette.accent
                )
            }

            if let breakdown {
                Text("Drives \(DisplayFormatting.fileSize(breakdown.drivesBytes)) · Clips \(DisplayFormatting.fileSize(breakdown.clipsBytes))")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                if breakdown.protectedClipBytes > 0 {
                    Label("Protected clips use \(DisplayFormatting.fileSize(breakdown.protectedClipBytes))", systemImage: "lock")
                        .textStyle(.label, weight: .medium)
                    if isNearlyFull(breakdown.totalBytes) {
                        Text("Automatic cleanup skips protected clips. Manage protection in Clips.")
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, Spacing.s14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// "6.2 of 20 GB", with "of 20 GB" muted; "6.2 GB" with no limit.
    private func usedText(_ bytes: Int64) -> Text {
        guard capGB > 0 else {
            return Text(DisplayFormatting.fileSize(bytes))
        }

        let usedGB = (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(1)))
        return Text("\(usedGB) \(Text("of \(capGB.formatted(.number)) GB").foregroundStyle(Palette.inkMuted))")
    }

    private var capBytes: Int64? {
        capGB > 0 ? Int64(capGB) * 1_073_741_824 : nil
    }

    private func usageFraction(_ bytes: Int64) -> Double? {
        guard let capBytes else { return nil }
        return min(Double(bytes) / Double(capBytes), 1)
    }

    /// Matches the recording screen's "Storage almost full" point.
    private func isNearlyFull(_ bytes: Int64) -> Bool {
        guard let capBytes else { return false }
        return capBytes - bytes < StorageWarningState.warningThresholdBytes
    }
}
