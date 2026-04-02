import SwiftUI

struct SpeedDisplay: View {
    let currentSpeed: String

    var body: some View {
        VStack(spacing: 4) {
            Text(currentSpeed)
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 8)

            Text("km/h")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current speed: \(currentSpeed) kilometers per hour")
        .offset(y: -80)
    }
}

