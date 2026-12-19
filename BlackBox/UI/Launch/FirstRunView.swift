internal import AVFAudio
internal import AVFoundation
import SwiftUI

struct FirstRunView: View {
    private enum Step: Int {
        case welcome = 0, camera, location, overlay, ready
    }

    let locationService: LocationServiceProtocol
    let onFinish: () -> Void

    @AppStorage(AppSettings.videoLocationKey) private var showsLocationOnVideo = true
    @AppStorage("hasAcknowledgedVideoLocation") private var hasAcknowledgedVideoLocation = false
    @State private var step: Step = .welcome
    @State private var cameraRequest: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s16) {
                if step != .welcome {
                    HStack {
                        HStack(spacing: Spacing.s6) {
                            ForEach(1...4, id: \.self) { number in
                                Capsule()
                                    .fill(number <= step.rawValue ? Palette.accent : Palette.line)
                                    .frame(width: number == step.rawValue ? 22 : 6, height: 6)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Step \(step.rawValue) of 4")
                        Spacer()
                        if step != .ready {
                            Button("Skip", action: onFinish)
                                .buttonStyle(.blackBox(.pill))
                                .disabled(cameraRequest != nil)
                        }
                    }
                }

                switch step {
                case .welcome:
                    Image("LaunchMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 84, height: 91)
                        .accessibilityHidden(true)
                    ScreenHeader(title: "A dashcam that lives on your phone", subtitle: "Set up takes about a minute.")
                    FirstRunRow(icon: "video", title: "Record video", detail: "Save a drive with speed and time.")
                    FirstRunRow(icon: Icon.route.systemName, title: "Record a trip", detail: "Track your drive without camera or microphone.")
                    FirstRunRow(icon: "lock", title: "Keep drives on this phone", detail: "Share videos when you choose.")
                case .camera:
                    illustration("video")
                    ScreenHeader(title: "Camera and microphone", subtitle: "BlackBox needs the camera to record video. Sound is up to you.")
                    FirstRunRow(icon: "video", title: "Camera", detail: "Records the road ahead.")
                    FirstRunRow(icon: Icon.mic.systemName, title: "Microphone", detail: "Adds sound when you allow it.")
                case .location:
                    illustration(Icon.gps.systemName)
                    ScreenHeader(title: "Location", subtitle: "Location gives each drive its speed, distance and route.")
                    FirstRunRow(icon: Icon.gps.systemName, title: "Location access", detail: "Record routes and see your speed.")
                    FirstRunRow(icon: Icon.route.systemName, title: "Planned trips", detail: "Allow Always access if you want background auto-start.")
                case .overlay:
                    overlayPreview
                    ScreenHeader(title: "Location on your videos", subtitle: "Place names and coordinates become part of the picture. Anyone you share the video with can see them.")
                    Toggle("Location on video", isOn: $showsLocationOnVideo)
                        .toggleStyle(.blackBox)
                        .cardStyle()
                    Text("You can change this in Settings for future recordings.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                case .ready:
                    illustration(Icon.check.systemName)
                    ScreenHeader(title: "You’re ready to drive", subtitle: "A few things that help BlackBox record well.")
                    FirstRunRow(icon: "iphone", title: "Mount your phone securely", detail: "Keep the road and the camera clear.")
                    FirstRunRow(icon: "cable.connector", title: "Plug in for long drives", detail: "Video and GPS use battery while recording.")
                    FirstRunRow(icon: "record.circle", title: "Start before you set off", detail: "Choose Video or Trip only from Home.")
                }
            }
            .padding(Spacing.s20)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.s6) {
                Button(primaryTitle, action: advance)
                    .buttonStyle(.blackBox(.primary))
                    .disabled(cameraRequest != nil)
                if step == .camera || step == .location {
                    Button("Not now") { step = step == .camera ? .location : .overlay }
                        .buttonStyle(.blackBox(.secondary))
                        .disabled(cameraRequest != nil)
                }
            }
            .padding(Spacing.s20)
            .background(Palette.surface)
        }
        .onDisappear { cameraRequest?.cancel() }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Get started"
        case .ready: "Go to BlackBox"
        default: "Continue"
        }
    }

    private func advance() {
        switch step {
        case .welcome: step = .camera
        case .camera:
            cameraRequest = Task {
                defer { cameraRequest = nil }
                let cameraAllowed = await AVCaptureDevice.requestAccess(for: .video)
                guard !Task.isCancelled else { return }
                if cameraAllowed { _ = await AVAudioApplication.requestRecordPermission() }
                guard !Task.isCancelled else { return }
                step = .location
            }
        case .location:
            locationService.requestPermission()
            step = .overlay
        case .overlay:
            hasAcknowledgedVideoLocation = true
            step = .ready
        case .ready: onFinish()
        }
    }

    private func illustration(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.largeTitle)
            .foregroundStyle(step == .ready ? Palette.accent : Palette.ink)
            .frame(width: 72, height: 72)
            .background(step == .ready ? Palette.accentSoft : Palette.surfaceRaised, in: .circle)
            .accessibilityHidden(true)
    }

    private var overlayPreview: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Palette.cameraSky, Palette.camera], startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom) {
                Text("08:36:51\n62 km/h")
                    .textStyle(.timestamp)
                Spacer()
                if showsLocationOnVideo {
                    Text("Ring Road East, Osu\n5.5561°, −0.1802°")
                        .textStyle(.timestamp)
                        .multilineTextAlignment(.trailing)
                }
            }
            .foregroundStyle(Palette.onHud)
            .padding(Spacing.s12)
            .background(Palette.hud)
        }
        .frame(height: 150)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .accessibilityHidden(true)
    }
}

private struct FirstRunRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: icon)
                .foregroundStyle(Palette.accent)
                .frame(width: 40, height: 40)
                .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.sm))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.s4) {
                Text(title).textStyle(.bodyStrong).foregroundStyle(Palette.ink)
                Text(detail).textStyle(.caption).foregroundStyle(Palette.inkMuted)
            }
        }
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    FirstRunView(locationService: LocationService(), onFinish: {})
}
