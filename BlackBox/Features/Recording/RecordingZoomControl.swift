import SwiftUI

struct RecordingZoomControl: View {
    let zoomFactors: [CGFloat]
    let selectedZoomFactor: CGFloat
    let labelForZoomFactor: (CGFloat) -> String
    let onSelectZoomFactor: (CGFloat) -> Void

    var body: some View {
        if zoomFactors.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(zoomFactors, id: \.self) { factor in
                        Button(labelForZoomFactor(factor)) {
                            onSelectZoomFactor(factor)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                        .frame(minHeight: TouchTarget.recording)
                        .background(backgroundStyle(for: factor))
                        .foregroundStyle(foregroundStyle(for: factor))
                        .clipShape(.capsule)
                        .minimumTouchTarget(height: TouchTarget.recording)
                        .accessibilityLabel("Set zoom to \(labelForZoomFactor(factor))")
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 12)
        }
    }

    private func backgroundStyle(for factor: CGFloat) -> AnyShapeStyle {
        if abs(selectedZoomFactor - factor) < 0.05 {
            return AnyShapeStyle(.white.opacity(0.9))
        }

        return AnyShapeStyle(.black.opacity(0.45))
    }

    private func foregroundStyle(for factor: CGFloat) -> AnyShapeStyle {
        if abs(selectedZoomFactor - factor) < 0.05 {
            return AnyShapeStyle(.black)
        }

        return AnyShapeStyle(.white)
    }
}
