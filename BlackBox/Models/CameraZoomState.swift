import CoreGraphics
import Foundation

struct CameraZoomState: Equatable, Sendable {
    let availableFactors: [CGFloat]
    let currentFactor: CGFloat
    let displayMultiplier: CGFloat

    static let fallback = CameraZoomState(
        availableFactors: [1],
        currentFactor: 1,
        displayMultiplier: 1
    )
}
