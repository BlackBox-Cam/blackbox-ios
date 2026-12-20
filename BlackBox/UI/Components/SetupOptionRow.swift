import SwiftUI

/// A card row on setup and permission screens: what something is for, with an optional tag
/// ("NEEDED", "OPTIONAL", "FOR PLANS"). With an icon the tag follows the title; without one
/// the tag leads the row, as the location primer shows it.
struct SetupOptionRow: View {
    enum TagTone {
        case neutral
        case accent
    }

    var icon: String?
    let title: String
    var tag: String?
    var tagTone: TagTone = .neutral
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: icon == nil ? Spacing.s14 : Spacing.s12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 36, height: 36)
                    .background(Palette.surfaceControl, in: .rect(cornerRadius: 11))
                    .accessibilityHidden(true)
            } else if let tag {
                tagView(tag, size: 11)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: Spacing.s8) {
                    Text(title)
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                    if icon != nil, let tag {
                        tagView(tag, size: 10)
                    }
                }
                Text(detail)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.s14)
        .padding(.horizontal, icon == nil ? Spacing.s16 : Spacing.s14)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
    }

    private func tagView(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.custom(FontName.sansBold, size: size, relativeTo: .caption2))
            .tracking(size == 10 ? 0.6 : 0)
            .foregroundStyle(tagTone == .accent ? Palette.accent : Palette.inkMuted)
            .padding(.vertical, size == 10 ? 3 : Spacing.s4)
            .padding(.horizontal, size == 10 ? 7 : Spacing.s8)
            .background(tagTone == .accent ? Palette.accentSoft : Palette.surfaceControl, in: .rect(cornerRadius: Radius.xs))
    }
}
