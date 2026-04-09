import SwiftUI

enum TouchTarget {
    static let minimum: CGFloat = 48
    static let recording: CGFloat = 56
}

private struct TouchTargetModifier: ViewModifier {
    let minimumWidth: CGFloat
    let minimumHeight: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(minWidth: minimumWidth, minHeight: minimumHeight)
    }
}

extension View {
    func minimumTouchTarget(
        width: CGFloat = TouchTarget.minimum,
        height: CGFloat = TouchTarget.minimum
    ) -> some View {
        modifier(TouchTargetModifier(minimumWidth: width, minimumHeight: height))
    }

    func recordingTouchTarget() -> some View {
        minimumTouchTarget(width: TouchTarget.recording, height: TouchTarget.recording)
    }
}
