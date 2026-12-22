internal import AVFoundation
import Foundation
import Synchronization

/// The serial queue owns the capture graph and delegates. UIKit uses the session reference
/// only to attach its preview layer. Delegate timestamps use the same host clock as the trip.
nonisolated final class TripAttachmentCamera: NSObject, @unchecked Sendable {
    static let maximumClipSeconds: TimeInterval = 30
    enum CameraError: LocalizedError {
        case unavailable

        var errorDescription: String? { "The camera is unavailable. Your trip is still recording." }
    }

    enum Event: Sendable {
        case started(Date)
        case photo(Date, Data)
    }

    nonisolated(unsafe) let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "blackbox.trip-attachment-camera")
    private let clock = Mutex<CMClock?>(nil)
    private var photoOutput: AVCapturePhotoOutput?
    private var movieOutput: AVCaptureMovieFileOutput?
    private var microphone: AVCaptureDeviceInput?
    private var photoDelegate: TripAttachmentPhotoDelegate?
    private var movieDelegate: TripAttachmentMovieDelegate?
    private var stopRequested = false
    private var movieStarted = false

    func prepare(kind: TripAttachment.Kind) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                do {
                    try configure(kind: kind)
                    session.startRunning()
                    clock.withLock { $0 = session.synchronizationClock }
                    guard session.isRunning else { throw CameraError.unavailable }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func configure(kind: TripAttachment.Kind) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.usesApplicationAudioSession = true
        session.automaticallyConfiguresApplicationAudioSession = false
        let preset: AVCaptureSession.Preset = kind == .photo ? .photo : .hd1280x720
        if session.canSetSessionPreset(preset) { session.sessionPreset = preset }

        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        else { throw CameraError.unavailable }
        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else { throw CameraError.unavailable }
        session.addInput(input)

        switch kind {
        case .photo:
            let output = AVCapturePhotoOutput()
            guard session.canAddOutput(output) else { throw CameraError.unavailable }
            session.addOutput(output)
            photoOutput = output
        case .video:
            let output = AVCaptureMovieFileOutput()
            guard session.canAddOutput(output) else { throw CameraError.unavailable }
            session.addOutput(output)
            output.maxRecordedDuration = CMTime(seconds: Self.maximumClipSeconds, preferredTimescale: 600)
            output.minFreeDiskSpaceLimit = 100_000_000
            output.movieFragmentInterval = CMTime(value: 1, timescale: 1)
            movieOutput = output
        }
    }

    func capturePhoto(rotation: CGFloat) -> AsyncStream<Event> {
        let events = AsyncStream<Event>.makeStream()
        queue.async { [self] in
            guard let output = photoOutput, session.isRunning, output.availablePhotoCodecTypes.contains(.jpeg) else {
                events.continuation.finish()
                return
            }
            applyRotation(rotation, to: output)
            let delegate = TripAttachmentPhotoDelegate { [weak self] data, pts in
                if let data { events.continuation.yield(.photo(self?.captureDate(pts) ?? .now, data)) }
                events.continuation.finish()
                self?.queue.async { [weak self] in self?.photoDelegate = nil }
            }
            photoDelegate = delegate
            output.capturePhoto(with: AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg]), delegate: delegate)
        }
        return events.stream
    }

    func configureMicrophone(enabled: Bool) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                session.beginConfiguration()
                if let microphone {
                    session.removeInput(microphone)
                    self.microphone = nil
                }
                if enabled, let device = AVCaptureDevice.default(for: .audio),
                   let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                    session.addInput(input)
                    microphone = input
                }
                session.commitConfiguration()
                continuation.resume(returning: microphone != nil && movieOutput?.connection(with: .audio) != nil)
            }
        }
    }

    func captureMovie(to url: URL, rotation: CGFloat) -> AsyncStream<Event> {
        let events = AsyncStream<Event>.makeStream()
        queue.async { [self] in
            guard let output = movieOutput, session.isRunning else {
                events.continuation.finish()
                return
            }
            applyRotation(rotation, to: output)
            stopRequested = false
            movieStarted = false
            let delegate = TripAttachmentMovieDelegate(
                onStart: { [weak self] pts in
                    events.continuation.yield(.started(self?.captureDate(pts) ?? .now))
                    self?.queue.async { [weak self] in
                        guard let self else { return }
                        movieStarted = true
                        if stopRequested, movieOutput?.isRecording == true { movieOutput?.stopRecording() }
                    }
                },
                onFinish: { [weak self] in
                    events.continuation.finish()
                    self?.queue.async { [weak self] in
                        self?.movieStarted = false
                        self?.movieDelegate = nil
                    }
                }
            )
            movieDelegate = delegate
            output.startRecording(to: url, recordingDelegate: delegate)
        }
        return events.stream
    }

    func requestStop() {
        queue.async { [self] in
            guard !stopRequested else { return }
            stopRequested = true
            if movieStarted, movieOutput?.isRecording == true { movieOutput?.stopRecording() }
        }
    }

    func shutdown() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                if session.isRunning { session.stopRunning() }
                clock.withLock { $0 = nil }
                continuation.resume()
            }
        }
    }

    private func applyRotation(_ rotation: CGFloat, to output: AVCaptureOutput) {
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(rotation) {
            connection.videoRotationAngle = rotation
        }
    }

    private func captureDate(_ pts: CMTime) -> Date {
        let host = CMClockGetHostTimeClock()
        guard pts.isNumeric, let source = clock.withLock({ $0 }) else { return .now }
        let offset = (CMSyncConvertTime(pts, from: source, to: host) - CMClockGetTime(host)).seconds
        return offset.isFinite && abs(offset) < 10 ? .now.addingTimeInterval(offset) : .now
    }
}

private nonisolated final class TripAttachmentPhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    let completion: @Sendable (Data?, CMTime) -> Void

    init(completion: @escaping @Sendable (Data?, CMTime) -> Void) {
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        completion(error == nil ? photo.fileDataRepresentation() : nil, photo.timestamp)
    }
}

private nonisolated final class TripAttachmentMovieDelegate: NSObject, AVCaptureFileOutputRecordingDelegate {
    let onStart: @Sendable (CMTime) -> Void
    let onFinish: @Sendable () -> Void

    init(onStart: @escaping @Sendable (CMTime) -> Void, onFinish: @escaping @Sendable () -> Void) {
        self.onStart = onStart
        self.onFinish = onFinish
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        onStart(.invalid)
    }

    @available(iOS 18.2, *)
    func fileOutput(
        _ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, startPTS: CMTime, from connections: [AVCaptureConnection]
    ) {
        onStart(startPTS)
    }

    func fileOutput(
        _ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection], error: Error?
    ) {
        // AVFoundation can report an interruption with a playable partial movie.
        onFinish()
    }
}
