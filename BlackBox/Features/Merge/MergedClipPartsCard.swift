import SwiftUI

/// "Made from 3 parts" under a newly merged clip: each part's colour, when it was recorded and
/// how long it runs in the clip.
struct MergedClipPartsCard: View {
    let summary: MergedClipSummary

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            Text("Made from \(summary.parts.count.formatted(.number)) parts")
                .textStyle(.caption, weight: .semibold)
                .foregroundStyle(Palette.inkMuted)
                .accessibilityAddTraits(.isHeader)

            ForEach(summary.parts) { part in
                HStack(spacing: Spacing.s10) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(MergePartColor.fill(forPartAt: part.index))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)

                    HStack(spacing: Spacing.s4) {
                        Text(part.title)
                            .foregroundStyle(Palette.ink)

                        if part.isTrimmed {
                            Text("(trimmed)")
                                .foregroundStyle(Palette.inkMuted)
                        }
                    }
                    .textStyle(.body)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(DisplayFormatting.playbackTime(part.durationSeconds))
                        .textStyle(.numericLabel)
                        .foregroundStyle(Palette.inkMuted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, Spacing.s14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
    }
}
