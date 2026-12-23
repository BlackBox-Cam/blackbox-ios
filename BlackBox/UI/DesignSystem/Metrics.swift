import CoreGraphics

/// Fixed component sizes. Touch targets are never under `touch`;
/// driving controls are larger (`control`, `stop`, `start`).
enum Metrics {
    static let touch: CGFloat = 44
    static let button: CGFloat = 56
    static let buttonSecondary: CGFloat = 52
    static let control: CGFloat = 64
    static let stop: CGFloat = 92
    static let start: CGFloat = 156
    static let row: CGFloat = 68
    static let thumbnailWidth: CGFloat = 72
    static let thumbnailHeight: CGFloat = 48
    static let progressHeight: CGFloat = 8
}
