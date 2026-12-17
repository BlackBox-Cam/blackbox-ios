import SwiftUI

/// Each part of a merge keeps one colour on the timeline, its number and the new clip:
/// `part1` (accent), `part2`, `part3`, then round again.
enum MergePartColor {
    static func fill(forPartAt index: Int) -> Color {
        switch index % 3 {
        case 0: Palette.part1
        case 1: Palette.part2
        default: Palette.part3
        }
    }

    /// Text on the fill: `onAccent` on part 1, the screen colour on the others.
    static func foreground(forPartAt index: Int) -> Color {
        index % 3 == 0 ? Palette.onAccent : Palette.surface
    }
}
