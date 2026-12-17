import SwiftUI

/// The design system's SettingsGroup: a section label above related rows stacked in one
/// `surfaceRaised` block, divided by `line` hairlines.
struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            SectionLabel(text: title)

            VStack(spacing: 0) {
                Group(subviews: content) { subviews in
                    ForEach(subviews) { subview in
                        if subview.id != subviews.first?.id {
                            Rectangle()
                                .fill(Palette.line)
                                .frame(height: 1)
                        }

                        subview
                    }
                }
            }
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        }
    }
}

/// One settings row: a plain-language label, an optional second line explaining the current
/// choice, and one control. At least 54pt tall.
struct SettingsRow<Control: View>: View {
    let label: String
    var detail: String?
    var stacksControl = false
    @ViewBuilder var control: Control

    var body: some View {
        Group {
            if stacksControl {
                VStack(alignment: .leading, spacing: Spacing.s10) {
                    labels
                    control
                }
                .padding(.vertical, Spacing.s12)
            } else {
                HStack(spacing: Spacing.s12) {
                    labels
                        .frame(maxWidth: .infinity, alignment: .leading)
                    control
                }
            }
        }
        .padding(.horizontal, Spacing.s16)
        .frame(minHeight: 54)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .textStyle(.bodyStrong, weight: .medium)
                .foregroundStyle(Palette.ink)

            if let detail {
                Text(detail)
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
    }
}

/// A row value that opens a list of choices: the current value and a chevron in `inkMuted`.
struct SettingsMenuValue<Value: Hashable>: View {
    let accessibilityLabel: String
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        Menu {
            Picker(accessibilityLabel, selection: $selection) {
                ForEach(options, id: \.self) { option in
                    Text(title(option)).tag(option)
                }
            }
        } label: {
            HStack(spacing: Spacing.s4) {
                Text(title(selection))
                    .textStyle(.body)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Palette.inkMuted)
            .frame(minHeight: Metrics.touch)
            .contentShape(.rect)
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(title(selection))
    }
}
