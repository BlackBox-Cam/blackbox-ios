import SwiftUI

enum AppTheme {
    static let accentColor: Color = .gray
    static let warningColor: Color = .yellow
    static let cardMaterial: Material = .ultraThinMaterial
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
