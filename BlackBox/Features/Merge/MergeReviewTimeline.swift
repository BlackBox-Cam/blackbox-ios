import SwiftUI

/// The merge laid out end to end: one block per part in its colour, as wide as its share of
/// the length, scissors on trimmed parts, and the playhead. Drag along it to look through.
struct MergeReviewTimeline: View {
    struct Block: Identifiable {
        let id: String
        let number: Int
        let fraction: Double
        let isTrimmed: Bool
    }

    let blocks: [Block]
    let progress: Double
    let position: String
    let total: String
    let onSeek: (Double) -> Void

    private let gap: CGFloat = 3
    private let height: CGFloat = 36

    var body: some View {
        VStack(spacing: Spacing.s8) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let available = max(width - gap * CGFloat(max(blocks.count - 1, 0)), 0)

                ZStack(alignment: .leading) {
                    HStack(spacing: gap) {
                        ForEach(blocks) { block in
                            blockView(block, isFirst: block.number == 1, isLast: block.number == blocks.count)
                                .frame(width: available * block.fraction)
                        }
                    }

                    RoundedRectangle(cornerRadius: 2)
                        .fill(Palette.ink)
                        .frame(width: 3, height: height + 8)
                        .offset(x: min(max(width * progress - 1.5, 0), max(width - 3, 0)))
                }
                .frame(height: height)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            onSeek(value.location.x / max(width, 1))
                        }
                )
            }
            .frame(height: Metrics.touch)

            HStack {
                Text(position)
                Spacer()
                Text(total)
            }
            .textStyle(.numericLabel, weight: .medium)
            .foregroundStyle(Palette.inkMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Merge timeline, \(blocks.count.formatted(.number)) parts")
        .accessibilityValue("\(position) of \(total)")
        .accessibilityAdjustableAction { direction in
            let step = 0.05
            switch direction {
            case .increment: onSeek(progress + step)
            case .decrement: onSeek(progress - step)
            @unknown default: break
            }
        }
    }

    private func blockView(_ block: Block, isFirst: Bool, isLast: Bool) -> some View {
        let index = block.number - 1

        return HStack(spacing: 5) {
            Text(block.number.formatted(.number))
                .textStyle(.label, weight: .bold)

            if block.isTrimmed {
                Image(systemName: Icon.scissors.systemName)
                    .font(.system(size: 11, weight: .bold))
            }
        }
        .foregroundStyle(MergePartColor.foreground(forPartAt: index))
        .lineLimit(1)
        .padding(.leading, Spacing.s8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            MergePartColor.fill(forPartAt: index),
            in: UnevenRoundedRectangle(
                topLeadingRadius: isFirst ? 8 : 4,
                bottomLeadingRadius: isFirst ? 8 : 4,
                bottomTrailingRadius: isLast ? 8 : 4,
                topTrailingRadius: isLast ? 8 : 4
            )
        )
        .clipped()
    }
}
