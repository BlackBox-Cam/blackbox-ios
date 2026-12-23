internal import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class TripAttachmentCaptureViewModel: Identifiable {
    enum State {
        case opening
        case ready
        case capturing
        case recording(Date)
        case finishing
        case draft(TripAttachment)
        case failed(String)
    }

    let id = UUID()
    let kind: TripAttachment.Kind
    let sessionID: String
    let camera = TripAttachmentCamera()
    let store: TripAttachmentStore
    private(set) var state: State = .opening
    private(set) var silentReason: String?
    private(set) var actionError: String?
    private(set) var isResolvingDraft = false
    var includesAudio = true
    /// False for a draft reopened from the trip screen: its camera was never opened here.
    let canRetake: Bool

    private let fixes: @MainActor () -> [TripTraceFix]
    @ObservationIgnored private var ended = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var audioSession: AudioSessionService?

    init(
        kind: TripAttachment.Kind, sessionID: String, store: TripAttachmentStore,
        existingDraft: TripAttachment? = nil,
        includesAudio: Bool = true,
        fixes: @escaping @MainActor () -> [TripTraceFix]
    ) {
        self.kind = kind
        self.sessionID = sessionID
        self.store = store
        self.fixes = fixes
        self.includesAudio = includesAudio
        canRetake = existingDraft == nil
        if let existingDraft { state = .draft(existingDraft) }
    }

    isolated deinit { work?.cancel() }

    var isBusy: Bool {
        switch state {
        case .capturing, .recording, .finishing: true
        default: false
        }
    }

    func open() async {
        guard case .opening = state else { return }
        guard await Self.authorize(.video) else {
            state = .failed("Allow camera access in Settings to capture a moment.")
            return
        }
        do {
            try Task.checkCancellation()
            guard !ended else { return }
            try await camera.prepare(kind: kind)
            if ended || Task.isCancelled {
                await camera.shutdown()
            } else {
                state = .ready
            }
        } catch is CancellationError {
            await camera.shutdown()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func capture(rotation: CGFloat) {
        guard case .ready = state, work == nil, !ended else { return }
        state = .capturing
        work = Task { [weak self] in
            guard let self else { return }
            await runCapture(rotation: rotation)
            work = nil
        }
    }

    func stopVideo() {
        switch state {
        case .capturing, .recording:
            state = .finishing
            camera.requestStop()
        default:
            break
        }
    }

    /// Automatic arrival, foreground loss and dismissals all use the same writer finalization.
    func endCapture() {
        ended = true
        if isBusy {
            if kind == .video { stopVideo() }
        } else {
            switch state {
            case .opening, .ready: state = .failed("Capture ended.")
            default: break
            }
            Task { [camera] in await camera.shutdown() }
        }
    }

    /// Discards the draft and opens the camera again for the same kind.
    func retake() async {
        guard canRetake, case .draft(let attachment) = state, !isResolvingDraft else { return }
        isResolvingDraft = true
        do {
            try await store.discard(attachment)
        } catch {
            actionError = error.localizedDescription
            isResolvingDraft = false
            return
        }
        isResolvingDraft = false
        actionError = nil
        ended = false
        state = .opening
        await open()
    }

    func draftURL(_ attachment: TripAttachment) -> URL { store.file(for: attachment) }

    func resolveDraft(save: Bool) async -> Bool {
        guard case .draft(let attachment) = state, !isResolvingDraft else { return false }
        isResolvingDraft = true
        defer { isResolvingDraft = false }
        do {
            if save { try await store.save(attachment) }
            else { try await store.discard(attachment) }
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    private func runCapture(rotation: CGFloat) async {
        var reserved: TripAttachment?
        do {
            if kind == .video {
                await attachAudioIfRequested()
            }
            guard !ended, !Task.isCancelled else { throw CancellationError() }
            let attachment = try await store.begin(sessionID: sessionID, kind: kind)
            reserved = attachment
            guard !ended, !Task.isCancelled else { throw CancellationError() }

            let stream = kind == .photo
                ? camera.capturePhoto(rotation: rotation)
                : camera.captureMovie(to: store.file(for: attachment), rotation: rotation)
            var capturedAt: Date?
            var stampError: Error?
            for await event in stream {
                switch event {
                case .started(let date):
                    capturedAt = date
                    do {
                        try await store.stamp(attachment, at: date, fixes: fixes())
                    } catch {
                        stampError = error
                        camera.requestStop()
                    }
                    if ended || stampError != nil {
                        state = .finishing
                        camera.requestStop()
                    } else if case .capturing = state {
                        state = .recording(date)
                    }
                case .photo(let date, let bytes):
                    capturedAt = date
                    try await store.stamp(attachment, at: date, fixes: fixes())
                    try await writePhoto(bytes, to: store.file(for: attachment))
                }
            }
            if let stampError { throw stampError }
            guard capturedAt != nil else { throw TripAttachmentStore.StoreError.unusableFile }
            state = .finishing
            try await store.finish(attachment)
            guard let draft = try await store.database.fetchAttachments(sessionID: sessionID).first(where: { $0.id == attachment.id && $0.state == .draft })
            else { throw TripAttachmentStore.StoreError.unusableFile }
            state = .draft(draft)
        } catch {
            camera.requestStop()
            if let reserved { try? await store.discard(reserved) }
            state = .failed(error is CancellationError ? "Capture ended." : error.localizedDescription)
        }
        await camera.shutdown()
        if let audioSession {
            await audioSession.deactivate()
            self.audioSession = nil
        }
    }

    private func attachAudioIfRequested() async {
        guard includesAudio else { return }
        guard await Self.authorize(.audio) else {
            includesAudio = false
            silentReason = "Microphone access is off. This clip is silent."
            return
        }
        guard !ended else { return }
        let audioSession = AudioSessionService()
        self.audioSession = audioSession
        audioSession.onInterruption = { [weak self] event in
            if case .began = event { self?.endCapture() }
        }
        await audioSession.activateForRecording()
        if await !camera.configureMicrophone(enabled: true) {
            includesAudio = false
            silentReason = "No microphone is available. This clip is silent."
        }
    }

    @concurrent
    private func writePhoto(_ data: Data, to url: URL) async throws {
        try data.write(to: url, options: .atomic)
    }

    private static func authorize(_ mediaType: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: mediaType)
        default: false
        }
    }
}
