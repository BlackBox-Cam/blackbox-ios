import SwiftUI

/// One line of the loading screen's step list: a status glyph and the step's name.
struct LaunchStepRow: View {
    enum Status {
        case done
        case active
        case waiting
    }

    let title: String
    let status: Status

    var body: some View {
        HStack(spacing: Spacing.s12) {
            glyph
                .frame(width: 24, height: 24)

            Text(title)
                .textStyle(.bodyStrong, weight: .medium)
                .foregroundStyle(status == .active ? Palette.ink : Palette.inkMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(statusDescription)
    }

    @ViewBuilder
    private var glyph: some View {
        switch status {
        case .done:
            Image(systemName: Icon.check.systemName)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(Palette.accent)
                .frame(width: 24, height: 24)
                .background(Palette.accentSoft, in: .circle)
        case .active:
            LaunchStepSpinner()
        case .waiting:
            Circle()
                .strokeBorder(Palette.line, lineWidth: 2)
        }
    }

    private var statusDescription: String {
        switch status {
        case .done: "Done"
        case .active: "In progress"
        case .waiting: "Waiting"
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.s12) {
        LaunchStepRow(title: "Opening your drives", status: .done)
        LaunchStepRow(title: "Checking storage", status: .active)
        LaunchStepRow(title: "Getting the camera ready", status: .waiting)
    }
    .padding()
    .background(Palette.surface)
}
