import SwiftUI

/// The one hint allowed in the centre of the frame. It sits on a solid `surfaceRaised`
/// pill so road markings can't show through it.
struct CameraSwitchHint: View {
    var body: some View {
        Label("Double-tap to switch camera", systemImage: Icon.cameraSwitch.systemName)
            .textStyle(.label, weight: .medium)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Spacing.s12)
            .padding(.vertical, Spacing.s8)
            .background(Palette.surfaceRaised, in: .capsule)
            .accessibilityHidden(true)
    }
}
