import SwiftUI

enum AppTheme {
    static let accentColor: Color = Palette.accent
    static let warningColor: Color = Palette.warning
    static let defaultAppearance = "dark"

    static func preferredColorScheme(for appearance: String) -> ColorScheme {
        switch appearance {
        case "light":
            return .light
        default:
            return .dark
        }
    }
}
