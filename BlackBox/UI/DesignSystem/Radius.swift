import CoreGraphics

/// Corner-radius tokens. `lg` for buttons, rows and tiles; `xl` for cards;
/// `xxl` for hero cards, sheets, dialogs and the recording panel; `sm` for thumbnails.
/// Pills and round controls use `Capsule` / `Circle` shapes instead of a radius.
enum Radius {
    static let xs: CGFloat = 6
    static let sm: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 18
    static let xl: CGFloat = 22
    static let xxl: CGFloat = 28
}
