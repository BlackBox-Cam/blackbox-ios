import SwiftUI

/// BlackBox design-system colour tokens.
///
/// Each token is an asset-catalog colour set (`Assets.xcassets/Palette`) with a light
/// and a dark appearance, so it follows `preferredColorScheme` automatically.
/// `accent` is the catalog's global `AccentColor`, so system controls pick it up as their tint.
///
/// Usage rules (from the design system README):
/// - Screens sit on `surface`; cards, rows, sheets and the tab bar on `surfaceRaised`;
///   secondary buttons, chips and tracks on `surfaceControl`. Layers separate by tone, not borders.
/// - `accent` is the only action colour. `record` means recording or destroying, nothing else.
/// - HUD panels over footage use `hud` with `onHud` text. Video areas sit on `camera`.
enum Palette {
    static let surface = Color("Surface")
    static let surfaceRaised = Color("SurfaceRaised")
    static let surfaceControl = Color("SurfaceControl")
    static let line = Color("Line")

    static let ink = Color("Ink")
    static let inkMuted = Color("InkMuted")

    static let accent = Color.accentColor
    static let onAccent = Color("OnAccent")
    static let accentSoft = Color("AccentSoft")

    static let record = Color("Record")
    static let recordFill = Color("RecordFill")
    static let onRecord = Color("OnRecord")
    static let recordSoft = Color("RecordSoft")

    static let warning = Color("Warning")
    static let warningSoft = Color("WarningSoft")

    static let hud = Color("Hud")
    static let onHud = Color("OnHud")
    static let onHudMuted = Color("OnHudMuted")

    static let part1 = Color.accentColor
    static let part2 = Color("Part2")
    static let part3 = Color("Part3")

    static let camera = Color("Camera")
    static let cameraSky = Color("CameraSky")
    static let scrim = Color("Scrim")

    /// The BlackBox logo: near-black on light, white on dark. Matches the launch screen's
    /// `LaunchMark` image so the hand-off from it is seamless.
    static let logoInk = Color("LogoInk")

    /// Badges over footage and thumbnails (`bb-badge`): fixed dark glass, independent of theme.
    static let footageBadge = Color("Camera").opacity(0.7)
    /// Text on `footageBadge`; matches the dark theme's `onHud`.
    static let onFootage = Color(red: 0xF1 / 255, green: 0xEF / 255, blue: 0xEA / 255)
}
