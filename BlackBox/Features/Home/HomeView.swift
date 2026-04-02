import SwiftUI

struct HomeView: View {
    let onStartRecording: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Button("Start Recording", action: onStartRecording)
                .font(.title2.bold())
                .frame(width: 200, height: 200)
                .background(.red)
                .foregroundStyle(.white)
                .clipShape(.circle)
                .accessibilityLabel("Start recording")

            Text("Home Screen — placeholder")
                .foregroundStyle(.secondary)

            Spacer()
        }
        .navigationTitle("BlackBox")
    }
}

#Preview {
    NavigationStack {
        HomeView(onStartRecording: {})
    }
}

