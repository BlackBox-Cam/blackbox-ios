import SwiftUI
import UIKit

/// The design system's ListRow: one drive or clip with a thumbnail, two lines of text and a
/// trailing value or control. 68pt tall on `surfaceRaised`; the whole row is one target.
struct MediaRow<Trailing: View>: View {
    let title: String
    let subtitle: String
    /// The footage frame; a placeholder is drawn until it loads.
    var thumbnail: UIImage?
    /// Merge selection: draws the `accent` ring.
    var isSelected = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Spacing.s12) {
            VideoThumbnail(image: thumbnail)
                .frame(width: Metrics.thumbnailWidth, height: Metrics.thumbnailHeight)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)

                Text(subtitle)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            trailing
        }
        .padding(.leading, Spacing.s10)
        .padding(.trailing, Spacing.s14)
        .frame(minHeight: Metrics.row)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Radius.lg)
                    .strokeBorder(Palette.accent, lineWidth: 2)
            }
        }
        .contentShape(.rect(cornerRadius: Radius.lg))
    }
}

extension MediaRow where Trailing == MediaRowValue {
    /// A row whose trailing item is a muted figure such as the file size.
    init(title: String, subtitle: String, value: String, thumbnail: UIImage? = nil, isSelected: Bool = false) {
        self.init(title: title, subtitle: subtitle, thumbnail: thumbnail, isSelected: isSelected) {
            MediaRowValue(text: value)
        }
    }
}

/// Trailing figure of a `MediaRow` (`numeric-label`, `inkMuted`).
struct MediaRowValue: View {
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.numericLabel)
            .foregroundStyle(Palette.inkMuted)
    }
}

#Preview {
    VStack(spacing: Spacing.s8) {
        MediaRow(title: "08:12 · 42 min", subtitle: "28.4 km · avg 41 km/h", value: "176 MB")
        MediaRow(title: "07:30 · 12 min", subtitle: "6.1 km · avg 30 km/h", value: "49 MB", isSelected: true)
    }
    .padding()
    .background(Palette.surface)
}
