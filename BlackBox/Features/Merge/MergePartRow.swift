import SwiftUI

/// One part on Review (60pt on `surfaceRaised`): drag handle, coloured number, when it was
/// recorded, its length or trim, then Trim and Remove.
struct MergePartRow: View {
    let number: Int
    let title: String
    let detail: String
    let isTrimmed: Bool
    let onTrim: () -> Void
    let onRemove: () -> Void
    /// VoiceOver's way to reorder; `nil` at the ends.
    var onMoveUp: (() -> Void)?
    var onMoveDown: (() -> Void)?

    var body: some View {
        HStack(spacing: Spacing.s10) {
            Image(systemName: Icon.dragHandle.systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Palette.inkMuted)
                .frame(width: 20)
                .accessibilityHidden(true)

            Text(number.formatted(.number))
                .textStyle(.label, weight: .bold)
                .foregroundStyle(MergePartColor.foreground(forPartAt: number - 1))
                .frame(width: 24, height: 24)
                .background(MergePartColor.fill(forPartAt: number - 1), in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .textStyle(.body, weight: .semibold)
                    .foregroundStyle(Palette.ink)

                Text(detail)
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Part \(number.formatted(.number)), \(title), \(detail)")
            .accessibilityActions {
                if let onMoveUp {
                    Button("Move up", action: onMoveUp)
                }
                if let onMoveDown {
                    Button("Move down", action: onMoveDown)
                }
            }

            Button("Trim part \(number.formatted(.number))", systemImage: Icon.scissors.systemName, action: onTrim)
                .labelStyle(.iconOnly)
                .buttonStyle(.icon(isTrimmed ? .active : .plain(emphasised: false)))

            Button("Remove part \(number.formatted(.number))", systemImage: Icon.close.systemName, action: onRemove)
                .labelStyle(.iconOnly)
                .buttonStyle(.icon(.plain(emphasised: false)))
        }
        .padding(.leading, Spacing.s6)
        .padding(.trailing, 2)
        .frame(height: 60)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: 16))
    }
}
