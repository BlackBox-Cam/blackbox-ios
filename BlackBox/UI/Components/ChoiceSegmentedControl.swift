import SwiftUI

/// The design system's SegmentedControl: switches between two or three views or values in place.
/// The chosen segment is a `surfaceRaised` slab with `ink` text on a `surfaceControl` track.
/// Switching applies at once; there is no Save button.
struct ChoiceSegmentedControl<Value: Hashable>: View {
    enum Density {
        /// Full width, for list filters (All / Trimmed / Merged).
        case regular
        /// Inside a settings row (720p / 1080p, km/h / mph).
        case compact
    }

    let accessibilityLabel: String
    let options: [Value]
    @Binding var selection: Value
    var density: Density = .regular
    let title: (Value) -> String

    var body: some View {
        HStack(spacing: density == .regular ? Spacing.s4 : 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection

                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .textStyle(.caption, weight: .semibold)
                        .foregroundStyle(isSelected ? Palette.ink : Palette.inkMuted)
                        .padding(.horizontal, density == .compact ? 11 : 0)
                        .padding(.vertical, density == .compact ? Spacing.s6 : Spacing.s8)
                        .frame(maxWidth: density == .regular ? .infinity : nil)
                        .background(
                            isSelected ? Palette.surfaceRaised : .clear,
                            in: .rect(cornerRadius: density == .regular ? Radius.sm : 8)
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(density == .regular ? Spacing.s4 : 3)
        .background(Palette.surfaceControl, in: .rect(cornerRadius: density == .regular ? Radius.md : Radius.sm))
        .frame(minHeight: density == .regular ? Metrics.touch : nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
    }
}

#Preview {
    @Previewable @State var unit = "km/h"

    ChoiceSegmentedControl(
        accessibilityLabel: "Speed unit",
        options: ["km/h", "mph"],
        selection: $unit,
        density: .compact,
        title: { $0 }
    )
    .padding()
    .background(Palette.surfaceRaised)
}
