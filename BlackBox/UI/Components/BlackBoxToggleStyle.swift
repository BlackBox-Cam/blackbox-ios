import SwiftUI

/// The design system's Toggle. On: `accent` track with an `onAccent` knob on the right.
/// Off: `surfaceControl` track with a `line` outline and an `inkMuted` knob on the left,
/// so the states differ in shape and lightness, not hue alone.
struct BlackBoxToggleStyle: ToggleStyle {
    /// Honours `.labelsHidden()`; a custom style otherwise always draws its label.
    @Environment(\.labelsVisibility) private var labelsVisibility

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: Spacing.s12) {
                if labelsVisibility != .hidden {
                    configuration.label
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Capsule()
                    .fill(configuration.isOn ? Palette.accent : Palette.surfaceControl)
                    .strokeBorder(configuration.isOn ? .clear : Palette.line, lineWidth: 1)
                    .frame(width: 50, height: 30)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? Palette.onAccent : Palette.inkMuted)
                            .frame(width: 24, height: 24)
                            .padding(3)
                    }
                    .animation(.snappy(duration: 0.2), value: configuration.isOn)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
        }
    }
}

extension ToggleStyle where Self == BlackBoxToggleStyle {
    static var blackBox: Self { BlackBoxToggleStyle() }
}
