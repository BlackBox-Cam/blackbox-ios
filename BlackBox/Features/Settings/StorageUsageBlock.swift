import SwiftUI

/// Top of Settings' Storage group: "Used 9.4 of 20 GB", a bar split into drives, kept clips,
/// other clips, Trip captures and videos being made, a key with each size, and a note. When
/// kept clips fill most of the limit, a warning offers to review them.
struct StorageUsageBlock: View {
    let breakdown: StorageBreakdown?
    /// The storage limit in GB; 0 means no limit.
    let capGB: Int
    var onReviewKeptClips: (() -> Void)?

    private struct Part: Identifiable {
        let id: String
        let bytes: Int64
        let color: Color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            VStack(alignment: .leading, spacing: Spacing.s10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Used")
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)

                    Spacer()

                    if let breakdown {
                        usedText(breakdown.totalBytes)
                            .font(Typography.bodyStrong.font(weight: .semibold))
                            .foregroundStyle(Palette.ink)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if let breakdown {
                    let parts = parts(breakdown)
                    bar(parts, total: barTotal(breakdown))
                    key(parts)
                    Text("Drives with both cameras keep three videos. Combined videos still being made need extra space until they finish.")
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.vertical, Spacing.s14)
            .accessibilityElement(children: .combine)

            if let breakdown, keptClipsFillSpace(breakdown) {
                keptWarning(breakdown)
                    .padding(.horizontal, Spacing.s12)
                    .padding(.bottom, Spacing.s12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func parts(_ breakdown: StorageBreakdown) -> [Part] {
        [
            Part(id: "Drives", bytes: breakdown.driveVideoBytes, color: Palette.accent),
            Part(id: "Kept clips", bytes: breakdown.protectedClipBytes, color: Palette.warning),
            Part(id: "Other clips", bytes: breakdown.otherClipBytes, color: Palette.part3),
            Part(id: "Trip captures", bytes: breakdown.captureBytes, color: Palette.part2),
            Part(id: "Being made", bytes: breakdown.pendingBytes, color: Palette.inkMuted),
        ].filter { $0.id == "Drives" || $0.id == "Kept clips" || $0.bytes > 0 }
    }

    /// The bar fills against the limit, or against what's used with no limit.
    private func barTotal(_ breakdown: StorageBreakdown) -> Double {
        Double(max(capBytes ?? breakdown.totalBytes, breakdown.totalBytes, 1))
    }

    private func bar(_ parts: [Part], total: Double) -> some View {
        GeometryReader { proxy in
            let visible = parts.filter { $0.bytes > 0 }
            let spacing: CGFloat = 2
            let available = max(proxy.size.width - spacing * CGFloat(max(visible.count - 1, 0)), 0)
            HStack(spacing: spacing) {
                ForEach(visible) { part in
                    part.color
                        .frame(width: max(available * Double(part.bytes) / total, 2))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 10)
        .background(Palette.surfaceControl)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }

    private func key(_ parts: [Part]) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: Spacing.s12, alignment: .leading),
                      GridItem(.flexible(), alignment: .leading)],
            alignment: .leading,
            spacing: Spacing.s6
        ) {
            ForEach(parts) { part in
                HStack(spacing: Spacing.s6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(part.color)
                        .frame(width: 8, height: 8)
                    Text(part.id)
                        .foregroundStyle(Palette.inkMuted)
                    Text(DisplayFormatting.fileSize(part.bytes))
                        .font(Typography.numericLabel.font(weight: .semibold))
                        .foregroundStyle(Palette.ink)
                }
                .textStyle(.label)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
        }
    }

    /// Kept clips take more than half the limit while it's nearly full.
    private func keptClipsFillSpace(_ breakdown: StorageBreakdown) -> Bool {
        guard let capBytes, isNearlyFull(breakdown.totalBytes) else { return false }
        return breakdown.protectedClipBytes * 2 > capBytes
    }

    private func keptWarning(_ breakdown: StorageBreakdown) -> some View {
        let freeable = breakdown.driveVideoBytes + breakdown.otherClipBytes
        return HStack(alignment: .top, spacing: Spacing.s10) {
            Image(systemName: Icon.warning.systemName)
                .font(.system(size: 14, weight: .semibold))
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Kept clips fill most of your space")
                    .textStyle(.caption, weight: .bold)
                Text("Automatic cleanup can only free \(DisplayFormatting.fileSize(freeable)). Stop keeping clips you don’t need, or raise the limit.")
                    .textStyle(.caption)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let onReviewKeptClips {
                    Button("Review kept clips", action: onReviewKeptClips)
                        .textStyle(.caption, weight: .bold)
                        .foregroundStyle(Palette.surface)
                        .padding(.horizontal, Spacing.s12)
                        .padding(.vertical, Spacing.s8)
                        .background(Palette.warning, in: .capsule)
                        .buttonStyle(.plain)
                        .frame(minHeight: Metrics.touch)
                        .padding(.top, Spacing.s4)
                }
            }
        }
        .foregroundStyle(Palette.warning)
        .padding(.vertical, Spacing.s12)
        .padding(.horizontal, Spacing.s14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.warningSoft, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
    }

    /// "9.4 of 20 GB", with "of 20 GB" muted; "9.4 GB" with no limit.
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

    /// Matches the recording screen's "Storage almost full" point.
    private func isNearlyFull(_ bytes: Int64) -> Bool {
        guard let capBytes else { return false }
        return capBytes - bytes < StorageWarningState.warningThresholdBytes
    }
}
