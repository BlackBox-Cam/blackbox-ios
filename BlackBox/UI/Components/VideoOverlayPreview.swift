import SwiftUI

/// A sample frame showing what a recording carries in the picture: the time and speed plate,
/// and with location on, the place and coordinates plate. Used where the app explains
/// location on video (first run, the one-time notice before the first recording).
struct VideoOverlayPreview: View {
    var showsLocation = true

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Palette.cameraSky, Palette.camera], startPoint: .top, endPoint: .bottom)
            RoadShape()
                .fill(Color.black.opacity(0.28))

            HStack(alignment: .bottom, spacing: Spacing.s8) {
                plate(alignment: .leading) {
                    Text("16 DEC 2026 08:36:51")
                    Text("62 km/h")
                }
                Spacer(minLength: 0)
                if showsLocation {
                    plate(alignment: .trailing) {
                        Text("Ring Road East, Osu")
                            .font(.custom(FontName.sansSemiBold, size: 10, relativeTo: .caption2))
                        Text("5.5613° N, 0.1792° W")
                    }
                    .transition(.opacity)
                }
            }
            .padding(Spacing.s8)
        }
        .frame(height: 150)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .animation(.easeInOut(duration: 0.2), value: showsLocation)
        .accessibilityHidden(true)
    }

    private func plate<Content: View>(alignment: HorizontalAlignment, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            content()
        }
        .font(.custom(FontName.numericSemiBold, size: 10, relativeTo: .caption2).monospacedDigit())
        .foregroundStyle(Palette.onFootage)
        .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        .padding(.vertical, Spacing.s4)
        .padding(.horizontal, 7)
        .background(Color(red: 10 / 255, green: 12 / 255, blue: 14 / 255).opacity(0.72), in: .rect(cornerRadius: 5))
    }
}

/// The road narrowing towards the horizon, so the sample reads as a dashcam frame.
private nonisolated struct RoadShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - rect.width * 0.04, y: rect.height * 0.42))
        path.addLine(to: CGPoint(x: rect.midX + rect.width * 0.04, y: rect.height * 0.42))
        path.addLine(to: CGPoint(x: rect.maxX * 0.95, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX * 0.05, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview {
    VStack {
        VideoOverlayPreview()
        VideoOverlayPreview(showsLocation: false)
    }
    .padding()
    .background(Palette.surface)
}
