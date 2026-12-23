import SwiftUI

/// The design's small `.chip`: an optional 12pt icon and a 12pt semibold label in a capsule,
/// padded 4 × 9. Used for facts about a drive ("3 views", "2 moments") and plan states.
struct InfoChip: View {
    let text: String
    var icon: Icon?
    var tone: StatusChip.Tone = .neutral

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon.systemName)
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(text)
                .lineLimit(1)
        }
        .textStyle(.label, weight: .semibold)
        .foregroundStyle(foreground)
        .padding(.vertical, Spacing.s4)
        .padding(.horizontal, 9)
        .background(background, in: .capsule)
        .fixedSize()
    }

    private var foreground: Color {
        switch tone {
        case .neutral: Palette.inkMuted
        case .positive: Palette.accent
        case .warning: Palette.warning
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: Palette.surfaceControl
        case .positive: Palette.accentSoft
        case .warning: Palette.warningSoft
        }
    }
}

#Preview {
    VStack(spacing: Spacing.s8) {
        InfoChip(text: "3 views", icon: .views)
        InfoChip(text: "Scheduled", icon: .calendar, tone: .positive)
        InfoChip(text: "Missed start", icon: .calendar, tone: .warning)
    }
    .padding()
    .background(Palette.surface)
}
