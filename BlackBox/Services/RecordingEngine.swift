internal import AVFoundation
import OSLog
import Synchronization
import VideoToolbox

/// AVAssetWriter-based recording engine.
///
/// `@unchecked Sendable` is required because the engine is driven by AVFoundation sample buffer callbacks on a
/// dedicated serial GCD queue (CaptureEngine's `dataOutputQueue`).
///
/// Safety invariant:
/// - `assetWriter`, `videoWriterInput`, `audioWriterInput`, and `sessionStartTime` are only accessed from the
///   capture data output callback queue.
/// - Cross-queue reads of `isRecording` and `isMuted` use `Mutex`.
final class RecordingEngine: @unchecked Sendable {
    private final class AssetWriterBox: @unchecked Sendable {
        nonisolated(unsafe) let writer: AVAssetWriter

        nonisolated init(_ writer: AVAssetWriter) {
            self.writer = writer
        }
    }

    private let _isRecording = Mutex<Bool>(false)
    private let _isMuted = Mutex<Bool>(false)

    nonisolated var isRecording: Bool { _isRecording.withLock { $0 } }
    nonisolated var isMuted: Bool { _isMuted.withLock { $0 } }

    private let _debugFileSizeTask = Mutex<Task<Void, Never>?>(nil)
    private let _debugStartDate = Mutex<Date?>(nil)

    private let logger = Logger(subsystem: "blackbox", category: "recording-engine")

    nonisolated(unsafe) private var assetWriter: AVAssetWriter?
    nonisolated(unsafe) private var videoWriterInput: AVAssetWriterInput?
    nonisolated(unsafe) private var audioWriterInput: AVAssetWriterInput?
    nonisolated(unsafe) private var sessionStartTime: CMTime?
    nonisolated(unsafe) private(set) var videoDimensions = (width: 0, height: 0)
    nonisolated(unsafe) private var currentChunkURL: URL?
    nonisolated(unsafe) private var lastAppendedAudioEndTime: CMTime?
    nonisolated(unsafe) private var lastAppendedVideoEndTime: CMTime?
    nonisolated(unsafe) private var nominalFrameDuration = CMTime.invalid

    nonisolated func setMuted(_ muted: Bool) {
        _isMuted.withLock { $0 = muted }
    }

    nonisolated func startWriting(
        to outputURL: URL,
        width: Int,
        height: Int,
        useHEVC: Bool,
        expectedFrameRate: Int,
        averageVideoBitRate: Int,
        videoBitRateCap: Int,
        maxKeyFrameInterval: Int,
        audioBitRate: Int
    ) throws {
        currentChunkURL = outputURL
        videoDimensions = (width, height)
        nominalFrameDuration = CMTime(value: 1, timescale: CMTimeScale(expectedFrameRate))

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.movieFragmentInterval = .invalid

        let codec: AVVideoCodecType = useHEVC ? .hevc : .h264
        let maxBytesPerSecond = max(1, videoBitRateCap / 8)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: averageVideoBitRate,
                kVTCompressionPropertyKey_DataRateLimits as String: [maxBytesPerSecond, 1],
                AVVideoExpectedSourceFrameRateKey: expectedFrameRate,
                AVVideoMaxKeyFrameIntervalKey: maxKeyFrameInterval,
                AVVideoProfileLevelKey: useHEVC
                    ? kVTProfileLevel_HEVC_Main_AutoLevel
                    : kVTProfileLevel_H264_High_AutoLevel
            ]
        ]

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: audioBitRate
        ]

        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        audioInput.expectsMediaDataInRealTime = true

        if writer.canAdd(videoInput) {
            writer.add(videoInput)
        }

        if writer.canAdd(audioInput) {
            writer.add(audioInput)
        }

        assetWriter = writer
        videoWriterInput = videoInput
        audioWriterInput = audioInput
        sessionStartTime = nil
        lastAppendedAudioEndTime = nil
        lastAppendedVideoEndTime = nil

        _isRecording.withLock { $0 = true }

#if DEBUG
        _debugStartDate.withLock { $0 = .now }
        _debugFileSizeTask.withLock { current in
            current?.cancel()
            current = Task(priority: .background) { [weak self, outputURL] in
                while let self, !Task.isCancelled, self.isRecording {
                    do {
                        try await Task.sleep(for: .seconds(5))
                    } catch {
                        break
                    }
                    guard !Task.isCancelled, self.isRecording else { break }

                    let fileSizeBytes = (try? FileManager.default
                        .attributesOfItem(atPath: outputURL.path)[.size] as? NSNumber)?
                        .int64Value

                    guard let fileSizeBytes else { continue }
                    let megabytes = Double(fileSizeBytes) / 1_048_576.0

                    let durationSeconds = self._debugStartDate.withLock { start in
                        guard let start else { return 0.0 }
                        return Date.now.timeIntervalSince(start)
                    }
                    guard durationSeconds > 0 else { continue }

                    let mbPerMinute = megabytes / (durationSeconds / 60.0)
                    let mbPerMinuteString = mbPerMinute.formatted(.number.precision(.fractionLength(2)))
                    self.logger.debug("Recording growth: \(mbPerMinuteString, privacy: .public) MB/min (approx)")
                }
            }
        }
#endif
    }

    @discardableResult
    nonisolated func appendVideoSample(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard _isRecording.withLock({ $0 }) else { return false }
        guard let writer = assetWriter, let videoInput = videoWriterInput else { return false }

        switch writer.status {
        case .unknown:
            let startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            sessionStartTime = startTime
            if writer.startWriting() {
                writer.startSession(atSourceTime: startTime)
            } else {
                _isRecording.withLock { $0 = false }
                return false
            }
        case .writing:
            break
        default:
            _isRecording.withLock { $0 = false }
            return false
        }

        guard videoInput.isReadyForMoreMediaData, videoInput.append(sampleBuffer) else { return false }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let duration = CMSampleBufferGetDuration(sampleBuffer)
        lastAppendedVideoEndTime = timestamp + (duration.isNumeric && duration > .zero ? duration : nominalFrameDuration)
        return true
    }

    nonisolated func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
        guard _isRecording.withLock({ $0 }) else { return }
        guard let writer = assetWriter, let audioInput = audioWriterInput else { return }

        guard writer.status == .writing else {
            // Start session at the first video sample; ignore audio until video begins.
            return
        }

        guard audioInput.isReadyForMoreMediaData else { return }

        if
            let lastEndTime = lastAppendedAudioEndTime,
            let gapDuration = Self.audioGapDuration(from: lastEndTime, to: sampleBuffer),
            let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
            let gapBuffer = Self.makeSilentGapAudioSampleBuffer(
                formatDescription: formatDescription,
                startTime: lastEndTime,
                duration: gapDuration
            ),
            audioInput.isReadyForMoreMediaData
        {
            _ = audioInput.append(gapBuffer)
            lastAppendedAudioEndTime = Self.audioEndTime(for: gapBuffer)
        }

        let appendedBuffer: CMSampleBuffer
        if _isMuted.withLock({ $0 }) {
            guard let silentBuffer = Self.makeSilentAudioSampleBuffer(like: sampleBuffer) else { return }
            appendedBuffer = silentBuffer
        } else {
            appendedBuffer = sampleBuffer
        }

        guard audioInput.isReadyForMoreMediaData else { return }
        guard audioInput.append(appendedBuffer) else { return }
        lastAppendedAudioEndTime = Self.audioEndTime(for: appendedBuffer)
    }

    nonisolated func stopWriting() async -> URL? {
        await withCheckedContinuation { continuation in
            stopWriting { url in
                continuation.resume(returning: url)
            }
        }
    }

    nonisolated func stopWriting(
        trimToLastVideoFrame: Bool = false, completion: @escaping @Sendable (URL?) -> Void
    ) {
        _isRecording.withLock { $0 = false }

#if DEBUG
        _debugFileSizeTask.withLock { current in
            current?.cancel()
            current = nil
        }
        _debugStartDate.withLock { $0 = nil }
#endif

        let writer = assetWriter
        let videoInput = videoWriterInput
        let audioInput = audioWriterInput
        let outputURL = currentChunkURL
        let videoEnd = lastAppendedVideoEndTime

        assetWriter = nil
        videoWriterInput = nil
        audioWriterInput = nil
        sessionStartTime = nil
        currentChunkURL = nil
        lastAppendedAudioEndTime = nil

        guard let writer, writer.status == .writing else {
            // A quick Pause or Stop can detach the writer before its first video frame.
            if let outputURL {
                try? FileManager.default.removeItem(at: outputURL)
            }
            completion(nil)
            return
        }

        if trimToLastVideoFrame, let videoEnd { writer.endSession(atSourceTime: videoEnd) }
        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        let writerBox = AssetWriterBox(writer)
        writerBox.writer.finishWriting {
            if writerBox.writer.status == .completed {
                completion(outputURL)
            } else {
                if let outputURL { try? FileManager.default.removeItem(at: outputURL) }
                completion(nil)
            }
        }
    }

    nonisolated deinit {
#if DEBUG
        _debugFileSizeTask.withLock { current in
            current?.cancel()
            current = nil
        }
#endif
    }
}

extension RecordingEngine {
    nonisolated static func audioEndTime(for sampleBuffer: CMSampleBuffer) -> CMTime? {
        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let duration = CMSampleBufferGetDuration(sampleBuffer)

        if duration.isValid, duration.isNumeric, duration > .zero {
            return presentationTime + duration
        }

        let numSamples = CMSampleBufferGetNumSamples(sampleBuffer)
        guard
            numSamples > 0,
            let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
            let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)
        else {
            return nil
        }

        let sampleRate = streamDescription.pointee.mSampleRate
        guard sampleRate > 0 else { return nil }

        let sampleDuration = CMTime(value: 1, timescale: CMTimeScale(sampleRate.rounded()))
        return presentationTime + CMTimeMultiply(sampleDuration, multiplier: Int32(numSamples))
    }

    nonisolated static func audioGapDuration(from lastEndTime: CMTime, to sampleBuffer: CMSampleBuffer) -> CMTime? {
        let nextStartTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let gapDuration = nextStartTime - lastEndTime
        let minimumGap = CMTime(value: 1, timescale: 100)

        guard gapDuration.isValid, gapDuration.isNumeric, gapDuration > minimumGap else {
            return nil
        }

        return gapDuration
    }

    nonisolated static func makeSilentAudioSampleBuffer(like sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else { return nil }
        guard CMFormatDescriptionGetMediaType(formatDescription) == kCMMediaType_Audio else { return nil }

        let numSamples = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numSamples > 0 else { return nil }

        var totalLength = CMSampleBufferGetTotalSampleSize(sampleBuffer)
        if totalLength == 0, let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
            totalLength = CMBlockBufferGetDataLength(dataBuffer)
        }
        guard totalLength > 0 else { return nil }

        var sampleSizes = Array(repeating: 0, count: numSamples)
        let sizesStatus = CMSampleBufferGetSampleSizeArray(
            sampleBuffer,
            entryCount: numSamples,
            arrayToFill: &sampleSizes,
            entriesNeededOut: nil
        )
        guard sizesStatus == noErr else { return nil }

        var timingInfo = Array(repeating: CMSampleTimingInfo(), count: numSamples)
        let timingStatus = CMSampleBufferGetSampleTimingInfoArray(
            sampleBuffer,
            entryCount: numSamples,
            arrayToFill: &timingInfo,
            entriesNeededOut: nil
        )
        guard timingStatus == noErr else { return nil }

        var blockBuffer: CMBlockBuffer?
        let blockStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: totalLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: totalLength,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard blockStatus == noErr, let blockBuffer else { return nil }

        let fillStatus = CMBlockBufferFillDataBytes(
            with: 0,
            blockBuffer: blockBuffer,
            offsetIntoDestination: 0,
            dataLength: totalLength
        )
        guard fillStatus == noErr else { return nil }

        var silentSampleBuffer: CMSampleBuffer?
        let createStatus = timingInfo.withUnsafeBufferPointer { timingPtr in
            sampleSizes.withUnsafeBufferPointer { sizesPtr in
                CMSampleBufferCreateReady(
                    allocator: kCFAllocatorDefault,
                    dataBuffer: blockBuffer,
                    formatDescription: formatDescription,
                    sampleCount: numSamples,
                    sampleTimingEntryCount: numSamples,
                    sampleTimingArray: timingPtr.baseAddress,
                    sampleSizeEntryCount: numSamples,
                    sampleSizeArray: sizesPtr.baseAddress,
                    sampleBufferOut: &silentSampleBuffer
                )
            }
        }
        guard createStatus == noErr else { return nil }
        return silentSampleBuffer
    }

    nonisolated static func makeSilentGapAudioSampleBuffer(
        formatDescription: CMFormatDescription,
        startTime: CMTime,
        duration: CMTime
    ) -> CMSampleBuffer? {
        guard CMFormatDescriptionGetMediaType(formatDescription) == kCMMediaType_Audio else { return nil }
        guard let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) else { return nil }

        let asbd = streamDescription.pointee
        guard asbd.mSampleRate > 0 else { return nil }

        let sampleRate = asbd.mSampleRate
        let sampleCount = max(1, Int((duration.seconds * sampleRate).rounded()))
        let bytesPerFrame = max(1, Int(asbd.mBytesPerFrame))
        let totalLength = sampleCount * bytesPerFrame

        var blockBuffer: CMBlockBuffer?
        let blockStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: totalLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: totalLength,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard blockStatus == noErr, let blockBuffer else { return nil }

        let fillStatus = CMBlockBufferFillDataBytes(
            with: 0,
            blockBuffer: blockBuffer,
            offsetIntoDestination: 0,
            dataLength: totalLength
        )
        guard fillStatus == noErr else { return nil }

        let sampleDuration = CMTime(value: 1, timescale: CMTimeScale(sampleRate.rounded()))
        var timingInfo = CMSampleTimingInfo(
            duration: sampleDuration,
            presentationTimeStamp: startTime,
            decodeTimeStamp: .invalid
        )
        var sampleSize = bytesPerFrame
        var silentSampleBuffer: CMSampleBuffer?
        let createStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: sampleCount,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timingInfo,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &silentSampleBuffer
        )

        guard createStatus == noErr else { return nil }
        return silentSampleBuffer
    }
}
