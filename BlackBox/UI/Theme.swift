import SwiftUI

enum AppTheme {
    static let accentColor: Color = Palette.accent
    static let warningColor: Color = Palette.warning
    /// Stored values for the `appearance` setting: "system", "dark" or "light".
    static let defaultAppearance = "system"

    /// `nil` follows the phone's own light or dark setting.
    static func preferredColorScheme(for appearance: String) -> ColorScheme? {
        switch appearance {
        case "light":
            return .light
        case "dark":
            return .dark
        default:
            return nil
        }
    }
}
