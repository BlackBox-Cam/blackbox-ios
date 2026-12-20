internal import AVFAudio
internal import AVFoundation
import CoreLocation
import SwiftUI

/// First-run setup in five steps: welcome, camera and microphone, location, location on video,
/// and ready. Each permission step explains what is needed and what is optional before the
/// system asks; Not now and Skip never block using the app.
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
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s16) {
                    if step != .welcome {
                        topBar
                    }
                    content
                }
                .padding(.horizontal, Spacing.s20)
                .padding(.top, Spacing.s8)
                .frame(minHeight: proxy.size.height, alignment: step == .welcome ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) { buttons }
        .onDisappear { cameraRequest?.cancel() }
        .animation(.easeInOut(duration: 0.2), value: step)
    }

    // MARK: Top bar

    private var topBar: some View {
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
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(minWidth: Metrics.touch, minHeight: Metrics.touch)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .disabled(cameraRequest != nil)
            }
        }
        .frame(height: 40)
    }

    // MARK: Steps

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome:
            VStack(alignment: .leading, spacing: 28) {
                Image("LaunchMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 84, height: 91)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 10) {
                    Text("A dashcam that lives on your phone")
                        .font(.custom(FontName.sansBold, size: 32, relativeTo: .largeTitle))
                        .tracking(-0.6)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    paragraph("Set up takes about a minute.")
                }

                VStack(spacing: Spacing.s10) {
                    SetupOptionRow(icon: Icon.camera.systemName, title: "Video with speed and place", detail: "Records the road ahead, with the time, speed and location in the picture.")
                    SetupOptionRow(icon: Icon.route.systemName, title: "Trip only", detail: "Just the route, speed and distance. No camera or microphone.")
                    SetupOptionRow(icon: "lock", title: "Stays on this phone", detail: "No account. Drives and routes are kept on this iPhone, and routes are encrypted.")
                }
            }
        case .camera:
            hero(Icon.camera.systemName)
            heading("Camera and microphone", "BlackBox needs the camera to record video. Sound is up to you.")
            SetupOptionRow(icon: Icon.camera.systemName, title: "Camera", tag: "NEEDED", detail: "To record video of the road.")
            SetupOptionRow(icon: Icon.mic.systemName, title: "Microphone", tag: "OPTIONAL", detail: "To record sound with your video. You can mute any recording, or turn audio off in Settings.")
            note("Your iPhone will ask next. Without the camera you can still record trips.")
        case .location:
            hero(Icon.gps.systemName)
            heading("Location", "Your location gives every drive its speed, distance and route, and puts the place on your video.")
            SetupOptionRow(icon: Icon.gps.systemName, title: "While using the app", tag: "NEEDED", detail: "For any recording, with or without video.")
            SetupOptionRow(icon: Icon.route.systemName, title: "Always", tag: "FOR PLANS", tagTone: .accent, detail: "Only if you plan trips that start and stop by themselves. BlackBox asks when you first arm one.")
            note("Without location, videos still record, but with no speed, distance or route.")
        case .overlay:
            VideoOverlayPreview(showsLocation: showsLocationOnVideo)
            heading("Location on your videos", "The place name and coordinates become part of the picture, next to the time and speed. Anyone you share a video with can see them.")
            Toggle(isOn: $showsLocationOnVideo) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Location on video")
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                    Text(showsLocationOnVideo ? "On for new videos" : "Off: only the time and speed")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .toggleStyle(.blackBox)
            .padding(Spacing.s14)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            note("You can change this any time in Settings. It applies to new videos only.")
        case .ready:
            hero(Icon.check.systemName, isPositive: true)
            heading("You’re ready to drive", "A few things that help BlackBox record well:")
            SetupOptionRow(icon: "rotate.right", title: "Mount it sideways", detail: "Video records in landscape. Trips work in any position.")
            SetupOptionRow(icon: "battery.100.bolt", title: "Keep it charging", detail: "Recording uses a lot of battery on long drives.")
            SetupOptionRow(icon: "sun.max", title: "Keep it out of the sun", detail: "If your phone gets hot, BlackBox lowers the quality to protect it.")
            permissionSummary
        }
    }

    private func hero(_ symbol: String, isPositive: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(isPositive ? Palette.accent : Palette.ink)
            .frame(width: 72, height: 72)
            .background(isPositive ? Palette.accentSoft : Palette.surfaceRaised, in: .circle)
            .padding(.top, Spacing.s8)
            .accessibilityHidden(true)
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            Text(title)
                .textStyle(.titleLarge)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            paragraph(text)
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .textStyle(.bodyStrong, weight: .medium)
            .foregroundStyle(Palette.inkMuted)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .textStyle(.caption)
            .foregroundStyle(Palette.inkMuted)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// What was allowed: allowed items in `accent` with a tick, the rest muted.
    private var permissionSummary: some View {
        let camera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        let microphone = AVAudioApplication.shared.recordPermission == .granted
        let locationStatus = locationService.authorizationStatus
        let location = locationStatus == .authorizedWhenInUse || locationStatus == .authorizedAlways
        return HStack(spacing: Spacing.s8) {
            permissionChip("Camera", allowed: camera)
            permissionChip("Microphone", allowed: microphone)
            permissionChip("Location", allowed: location)
        }
    }

    private func permissionChip(_ title: String, allowed: Bool) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: allowed ? Icon.check.systemName : Icon.close.systemName)
                .font(.system(size: 11, weight: .bold))
        }
        .labelStyle(ChipLabelStyle())
        .textStyle(.label)
        .foregroundStyle(allowed ? Palette.accent : Palette.inkMuted)
        .padding(.vertical, Spacing.s6)
        .padding(.horizontal, Spacing.s10)
        .background(allowed ? Palette.accentSoft : Palette.surfaceControl, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(allowed ? "allowed" : "not allowed")")
    }

    // MARK: Buttons

    private var buttons: some View {
        VStack(spacing: Spacing.s6) {
            Button(primaryTitle, action: advance)
                .buttonStyle(.blackBox(.primary))
                .disabled(cameraRequest != nil)
            if step == .camera || step == .location {
                Button("Not now") { step = step == .camera ? .location : .overlay }
                    .buttonStyle(.blackBox(.ghost))
                    .disabled(cameraRequest != nil)
            }
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.top, Spacing.s8)
        .padding(.bottom, Spacing.s8)
        .background(Palette.surface)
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
}

/// Icon and title 5pt apart, as the design's summary chips space them.
private struct ChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            configuration.title
        }
    }
}

#Preview {
    FirstRunView(locationService: LocationService(), onFinish: {})
}
