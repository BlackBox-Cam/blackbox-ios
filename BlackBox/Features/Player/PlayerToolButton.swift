import SwiftUI

/// An editing tool under the player (Trim, Keep a clip, Merge, Share, Delete): a 60pt
/// button with its icon above its caption.
struct PlayerToolButton: View {
    enum Tone {
        /// `ink` on `surfaceRaised`.
        case standard
        /// The main action of the row: `onAccent` on `accent`.
        case accent
        /// Delete: `record` on `recordSoft`, caption in `record`.
        case destructive
    }

    let title: String
    let icon: Icon
    var tone: Tone = .standard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon.systemName)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(glyphColor)
                    .frame(height: 24)
                Text(title)
                    .textStyle(.label, weight: .semibold)
                    .foregroundStyle(glyphColor)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background(tileColor, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var glyphColor: Color {
        switch tone {
        case .standard: Palette.ink
        case .accent: Palette.onAccent
        case .destructive: Palette.record
        }
    }

    private var tileColor: Color {
        switch tone {
        case .standard: Palette.surfaceControl
        case .accent: Palette.accent
        case .destructive: Palette.recordSoft
        }
    }
}
