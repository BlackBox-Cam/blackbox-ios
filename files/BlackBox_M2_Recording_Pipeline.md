# IMPLEMENTATION GUIDE

**BlackBox**

M2 — Core Recording and Compression Pipeline

Weeks 2–6 • 22 Tasks • ~40 Hours

## Before You Start

This milestone builds the complete video recording pipeline using a two-layer architecture for concurrency safety. By the end, a user can tap Start, record video with audio, see a HUD overlay, and have the video automatically split into five-minute compressed chunks saved to disk.

**Prerequisites:** M1 complete. Physical iPhone available (camera does not work in simulator).

**⚠️ All recording features must be tested on a real iPhone.**

### Local Decisions (This Repo)

These choices are locked in for M2 so the implementation and docs stay consistent:

- **Background behavior:** “Best possible” on iOS — recording is supported while the app is in the foreground. The app should prevent auto-lock during an active session. If the app is backgrounded, iOS may interrupt camera capture; handle interruptions gracefully.
- **HUD overlay:** Must be **burned into the recorded video** (timestamp + speed), not just drawn as a SwiftUI overlay.
- **Speed source:** Use a placeholder speed of `0` for M2 (real GPS speed comes in M3).
- **Capture defaults:** **Compact preset by default: 720p / 24fps**, HEVC primary with H.264 fallback.
- **Quality presets (pre-Settings):**
  - **High:** 1080p / 30fps (cap 5.5 Mbps, avg target 0.75×cap)
  - **Standard:** 720p / 30fps (cap 2.2 Mbps, avg target 0.75×cap)
  - **Compact (default):** 720p / 24fps (cap 0.9 Mbps, avg target 0.6×cap)
- **Chunk duration:** Default **5 minutes**, with a developer testing override (shorter interval) to speed up iteration.

## Week 2: Camera Service Foundation

### Task 2.1 — Create CaptureEngine

`CaptureEngine` is `@unchecked Sendable` because AVFoundation requires a dedicated serial GCD queue — you cannot use an actor because `AVCaptureSession.startRunning()` blocks the calling thread.

**Safety invariant:** All mutable state is accessed exclusively on `sessionQueue`. This invariant must hold for the `@unchecked Sendable` conformance to be correct.

```swift
// Services/CaptureEngine.swift
import AVFoundation
import Synchronization

final class CaptureEngine: NSObject, @unchecked Sendable {
    // Safety invariant: all mutable state accessed exclusively on sessionQueue.
    
    let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private let dataOutputQueue = DispatchQueue(label: "camera.data.queue")
    private var currentPosition: AVCaptureDevice.Position = .back
    private var videoInput: AVCaptureDeviceInput?

    private let currentEngine = Mutex<RecordingEngine?>(nil)

    func setRecordingEngine(_ engine: RecordingEngine?) {
        currentEngine.withLock { $0 = engine }
    }

    func configure(defaultPosition: AVCaptureDevice.Position) {
        sessionQueue.async { [self] in
            captureSession.beginConfiguration()
            captureSession.sessionPreset = .high
            currentPosition = defaultPosition

            guard let camera = AVCaptureDevice.default(
                .builtInWideAngleCamera, for: .video, position: defaultPosition
            ), let input = try? AVCaptureDeviceInput(device: camera),
              captureSession.canAddInput(input) else { return }

            captureSession.addInput(input)
            videoInput = input

            let videoOutput = AVCaptureVideoDataOutput()
            if captureSession.canAddOutput(videoOutput) {
                captureSession.addOutput(videoOutput)
                videoOutput.setSampleBufferDelegate(self, queue: dataOutputQueue)
            }

            let audioOutput = AVCaptureAudioDataOutput()
            if captureSession.canAddOutput(audioOutput) {
                captureSession.addOutput(audioOutput)
                audioOutput.setSampleBufferDelegate(self, queue: dataOutputQueue)
            }

            captureSession.commitConfiguration()
        }
    }

    func start(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if !captureSession.isRunning {
                captureSession.startRunning()
                completion()
            }
        }
    }

    func stop(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if captureSession.isRunning {
                captureSession.stopRunning()
                completion()
            }
        }
    }

    func toggleCamera(completion: @escaping @Sendable (AVCaptureDevice.Position) -> Void) {
        sessionQueue.async { [self] in
            let newPosition: AVCaptureDevice.Position =
                (currentPosition == .back) ? .front : .back

            guard let newCamera = AVCaptureDevice.default(
                .builtInWideAngleCamera, for: .video, position: newPosition
            ), let newInput = try? AVCaptureDeviceInput(device: newCamera) else { return }

            captureSession.beginConfiguration()
            if let old = videoInput { captureSession.removeInput(old) }
            if captureSession.canAddInput(newInput) {
                captureSession.addInput(newInput)
                videoInput = newInput
                currentPosition = newPosition
            }
            captureSession.commitConfiguration()
            completion(newPosition)
        }
    }
}

extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let engine = currentEngine.withLock { $0 }
        guard let engine else { return }

        if output is AVCaptureVideoDataOutput {
            engine.appendVideoSample(sampleBuffer)
        } else {
            engine.appendAudioSample(sampleBuffer)
        }
    }
}
```

### Task 2.2 — Create CameraService

`@MainActor @Observable` — the thin UI layer. SwiftUI binds to this, never to `CaptureEngine`.

```swift
// Services/CameraService.swift
import AVFoundation

@MainActor
@Observable
final class CameraService: CameraServiceProtocol {
    private(set) var isRunning = false
    private(set) var currentPosition: AVCaptureDevice.Position = .back

    let engine = CaptureEngine()

    func start() {
        engine.start { [weak self] in
            Task { @MainActor in self?.isRunning = true }
        }
    }

    func stop() {
        engine.stop { [weak self] in
            Task { @MainActor in self?.isRunning = false }
        }
    }

    func toggleCamera() {
        engine.toggleCamera { [weak self] newPosition in
            Task { @MainActor in self?.currentPosition = newPosition }
        }
    }
}
```

### Task 2.3 — Build CameraPreviewRepresentable

```swift
// Features/Recording/CameraPreviewRepresentable.swift
import SwiftUI
import AVFoundation

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.previewLayer.session = session
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {}
}

class CameraPreviewUIView: UIView {
    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.videoGravity = .resizeAspectFill
    }
}
```

### Tasks 2.4–2.5 — Camera Toggle and ActiveSessionView

Camera toggle is already implemented in `CaptureEngine.toggleCamera()` (Task 2.1) and exposed via `CameraService.toggleCamera()` (Task 2.2).

The `ActiveSessionView` injects a ViewModel and uses `.task` for lifecycle work:

```swift
// Features/Recording/ActiveSessionView.swift
import SwiftUI

struct ActiveSessionView: View {
    @State private var viewModel: ActiveSessionViewModel
    @State private var showStopConfirmation = false

    let onSessionEnded: (String) -> Void

    init(viewModel: ActiveSessionViewModel, onSessionEnded: @escaping (String) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onSessionEnded = onSessionEnded
    }

    var body: some View {
        ZStack {
            CameraPreviewRepresentable(
                session: viewModel.cameraService.engine.captureSession
            )
            .ignoresSafeArea()
            .onTapGesture(count: 2) { viewModel.toggleCamera() }
            .accessibilityLabel("Camera preview")
            .accessibilityHint("Double-tap to switch cameras")

            VStack {
                RecordingTopHUD(
                    sessionState: viewModel.sessionState,
                    formattedTime: viewModel.formattedElapsedTime,
                    isMuted: viewModel.isMuted
                )
                Spacer()
            }

            SpeedDisplay(currentSpeed: viewModel.currentSpeed)

            VStack {
                Spacer()
                RecordingBottomControls(
                    isMuted: viewModel.isMuted,
                    sessionState: viewModel.sessionState,
                    onToggleMute: { viewModel.toggleMute() },
                    onTogglePause: { viewModel.togglePause() },
                    onStop: { showStopConfirmation = true }
                )
            }
        }
        .task { await viewModel.onAppear() }
        .alert("End this session?", isPresented: $showStopConfirmation) {
            Button("End Session", role: .destructive) {
                Task {
                    if let sessionId = await viewModel.stopSession() {
                        onSessionEnded(sessionId)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .navigationBarBackButtonHidden()
    }
}

// MARK: - Extracted Subviews
// Each subview receives only the values it needs (narrow dependencies).
// All three are POD views (only let properties, no property wrappers)
// so SwiftUI uses fast memcmp diffing.

/// Displays recording status indicator, elapsed time, and mute icon.
/// Grouped for VoiceOver so the status reads as a single element.
struct RecordingTopHUD: View {
    let sessionState: ActiveSessionViewModel.SessionState
    let formattedTime: String
    let isMuted: Bool

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(sessionState == .paused ? .gray : .red)
                    .frame(width: 12, height: 12)
                Text(formattedTime)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                sessionState == .paused
                    ? "Recording paused, \(formattedTime)"
                    : "Recording, \(formattedTime)"
            )

            Spacer()

            if isMuted {
                Image(systemName: "mic.slash.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityLabel("Audio muted")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 60)
        .padding(.bottom, 12)
        .background(.black.opacity(0.4))
    }
}

/// Large speed readout centred on screen.
/// Grouped for VoiceOver with a descriptive label.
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

/// Recording session controls: mute, pause/resume, and stop.
/// Each button has an explicit accessibility label.
/// Sensory feedback provides haptic confirmation during driving.
struct RecordingBottomControls: View {
    let isMuted: Bool
    let sessionState: ActiveSessionViewModel.SessionState
    let onToggleMute: () -> Void
    let onTogglePause: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 40) {
            Button { onToggleMute() } label: {
                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(isMuted ? .yellow : .white)
                    .frame(width: 56, height: 56)
                    .background(isMuted ? .yellow.opacity(0.2) : Color(.systemGray5))
                    .clipShape(Circle())
            }
            .accessibilityLabel(isMuted ? "Unmute audio" : "Mute audio")
            .sensoryFeedback(.selection, trigger: isMuted)

            Button { onTogglePause() } label: {
                Image(systemName: sessionState == .paused
                    ? "play.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(sessionState == .paused ? .blue : .white)
                    .frame(width: 72, height: 72)
            }
            .accessibilityLabel(sessionState == .paused
                ? "Resume recording" : "Pause recording")
            .sensoryFeedback(.impact, trigger: sessionState)

            Button { onStop() } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(.red)
                    .clipShape(Circle())
            }
            .accessibilityLabel("End session")
        }
        .padding(.bottom, 48)
        .padding(.top, 20)
        .frame(maxWidth: .infinity)
        .background(.black.opacity(0.4))
    }
}
```

## Week 3: RecordingEngine (Task 2.6–2.9)

See Task 2.6 code in the Architecture Review document. Key points:
- `@unchecked Sendable` with `Mutex<Bool>` for `isRecording` and `isMuted`
- `setMuted(_:)` method using Mutex
- `stopWriting() async -> URL?` for clean finalisation

For Task 2.9 validation, the app can create a DEBUG-only test recording that auto-stops after 60 seconds and saves to `Documents/Recordings/` (temporary for easier extraction) so you can inspect file size and playback quality.

Wire the delegate in `CaptureEngine` to route samples through a `Mutex<RecordingEngine?>`:

```swift
// Add to CaptureEngine:
import Synchronization

private let currentEngine = Mutex<RecordingEngine?>(nil)

func setRecordingEngine(_ engine: RecordingEngine?) {
    currentEngine.withLock { $0 = engine }
}

// In the delegate extension on CaptureEngine:
extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate,
                          AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let engine = currentEngine.withLock { $0 }
        guard let engine else { return }

        if output is AVCaptureVideoDataOutput {
            engine.appendVideoSample(sampleBuffer)
        } else {
            engine.appendAudioSample(sampleBuffer)
        }
    }
}
```

## Weeks 4–6: Segmentation, Audio, HUD, Background, Session Management

### Task 2.10 — Five-Minute Segmentation

Use `Mutex` to atomically swap the active engine:

```swift
// Add to CaptureEngine:
func rotateChunk(newChunkURL: URL, width: Int, height: Int, useHEVC: Bool) async -> URL? {
    let newEngine = RecordingEngine()
    try? newEngine.startWriting(to: newChunkURL, width: width, height: height, useHEVC: useHEVC)

    let oldEngine = currentEngine.withLock { engine in
        let old = engine
        engine = newEngine
        return old
    }

    return await oldEngine?.stopWriting()
}
```

### Task 2.16 — Audio Session (Background + Phone Calls)

```swift
// In CaptureEngine.configure(), before capture session setup:
do {
    let audioSession = AVAudioSession.sharedInstance()
    try audioSession.setCategory(.playAndRecord, options: [.mixWithOthers, .defaultToSpeaker])
    try audioSession.setActive(true)
} catch {
    print("Audio session error: \(error)")
}

// Register for interruptions — dispatch state change to @MainActor:
NotificationCenter.default.addObserver(
    forName: AVAudioSession.interruptionNotification,
    object: nil, queue: nil
) { [weak self] notification in
    guard let info = notification.userInfo,
          let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

    switch type {
    case .began:
        self?.currentEngine.withLock { $0?.setMuted(true) }
    case .ended:
        self?.currentEngine.withLock { $0?.setMuted(false) }
    @unknown default: break
    }
}
```

### Task 2.20 — ActiveSessionViewModel

```swift
// Features/Recording/ActiveSessionViewModel.swift
import Foundation

@MainActor
@Observable
final class ActiveSessionViewModel {
    enum SessionState: Equatable {
        case idle, recording, paused
    }

    private(set) var sessionState: SessionState = .idle
    private(set) var elapsedSeconds: Int = 0
    private(set) var isMuted = false
    private(set) var currentSpeed: String = "0"

    let cameraService: CameraService
    private let database: DatabaseManagerProtocol

    private var timerTask: Task<Void, Never>?
    private var currentSessionId: String?

    init(cameraService: CameraService, database: DatabaseManagerProtocol) {
        self.cameraService = cameraService
        self.database = database
    }

    func onAppear() async {
        cameraService.start()
    }

    func startRecording() {
        sessionState = .recording
        startElapsedTimer()
        // Create session record, start recording engine...
    }

    func togglePause() {
        if sessionState == .paused {
            sessionState = .recording
            startElapsedTimer()
        } else {
            sessionState = .paused
            timerTask?.cancel()
        }
    }

    func stopSession() async -> String? {
        timerTask?.cancel()
        cameraService.stop()
        // Finalise chunks, calculate totals, update DB...
        return currentSessionId
    }

    func toggleMute() {
        isMuted.toggle()
        cameraService.engine.currentEngine.withLock { $0?.setMuted(isMuted) }
    }

    func toggleCamera() {
        cameraService.toggleCamera()
    }

    var formattedElapsedTime: String {
        let h = elapsedSeconds / 3600
        let m = (elapsedSeconds % 3600) / 60
        let s = elapsedSeconds % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    private func startElapsedTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                self.elapsedSeconds += 1
            }
        }
    }

    deinit {
        timerTask?.cancel()
    }
}
```

## Milestone 2 Complete — Checkpoint

- [ ] Start → camera preview → record → chunks on disk → stop → session saved
- [ ] Recording continues in background
- [ ] Mute stops audio without stopping video
- [ ] Double-tap switches cameras
- [ ] Five-minute chunks created automatically (test with shorter interval)
- [ ] HUD overlay visible in playback
- [ ] Crash recovery marks partial sessions as completed
- [ ] Zero strict concurrency warnings
- [ ] `CaptureEngine` and `RecordingEngine` both `@unchecked Sendable` with documented invariants
- [ ] All `@State` in views marked `private`
- [ ] `ActiveSessionView` uses extracted subviews: `RecordingTopHUD`, `SpeedDisplay`, `RecordingBottomControls`
- [ ] All recording control buttons have `accessibilityLabel`
- [ ] Recording status HUD grouped with `accessibilityElement(children: .ignore)`
- [ ] Speed display has combined accessibility label
- [ ] Camera preview has accessibility hint for double-tap
- [ ] Mute, pause, and stop buttons use `sensoryFeedback` for haptic confirmation
