import AVFoundation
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

    nonisolated(unsafe) private var assetWriter: AVAssetWriter?
    nonisolated(unsafe) private var videoWriterInput: AVAssetWriterInput?
    nonisolated(unsafe) private var audioWriterInput: AVAssetWriterInput?
    nonisolated(unsafe) private var sessionStartTime: CMTime?
    nonisolated(unsafe) private var currentChunkURL: URL?

    nonisolated func setMuted(_ muted: Bool) {
        _isMuted.withLock { $0 = muted }
    }

    nonisolated func startWriting(
        to outputURL: URL,
        width: Int,
        height: Int,
        useHEVC: Bool
    ) throws {
        currentChunkURL = outputURL

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.movieFragmentInterval = .invalid

        let codec: AVVideoCodecType = useHEVC ? .hevc : .h264
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: width * height * 4,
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
            AVEncoderBitRateKey: 128_000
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

        _isRecording.withLock { $0 = true }
    }

    nonisolated func appendVideoSample(_ sampleBuffer: CMSampleBuffer) {
        guard _isRecording.withLock({ $0 }) else { return }
        guard let writer = assetWriter, let videoInput = videoWriterInput else { return }

        switch writer.status {
        case .unknown:
            let startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            sessionStartTime = startTime
            if writer.startWriting() {
                writer.startSession(atSourceTime: startTime)
            } else {
                _isRecording.withLock { $0 = false }
                return
            }
        case .writing:
            break
        default:
            _isRecording.withLock { $0 = false }
            return
        }

        guard videoInput.isReadyForMoreMediaData else { return }
        _ = videoInput.append(sampleBuffer)
    }

    nonisolated func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
        guard _isRecording.withLock({ $0 }) else { return }
        guard let writer = assetWriter, let audioInput = audioWriterInput else { return }

        guard writer.status == .writing else {
            // Start session at the first video sample; ignore audio until video begins.
            return
        }

        guard audioInput.isReadyForMoreMediaData else { return }

        if _isMuted.withLock({ $0 }) {
            guard let silentBuffer = Self.makeSilentAudioSampleBuffer(like: sampleBuffer) else { return }
            _ = audioInput.append(silentBuffer)
        } else {
            _ = audioInput.append(sampleBuffer)
        }
    }

    nonisolated func stopWriting() async -> URL? {
        await withCheckedContinuation { continuation in
            stopWriting { url in
                continuation.resume(returning: url)
            }
        }
    }

    nonisolated func stopWriting(completion: @escaping @Sendable (URL?) -> Void) {
        guard _isRecording.withLock({ $0 }) else {
            completion(nil)
            return
        }

        _isRecording.withLock { $0 = false }

        let writer = assetWriter
        let videoInput = videoWriterInput
        let audioInput = audioWriterInput
        let outputURL = currentChunkURL

        assetWriter = nil
        videoWriterInput = nil
        audioWriterInput = nil
        sessionStartTime = nil
        currentChunkURL = nil

        videoInput?.markAsFinished()
        audioInput?.markAsFinished()

        guard let writer else {
            completion(outputURL)
            return
        }

        let writerBox = AssetWriterBox(writer)
        writerBox.writer.finishWriting {
            if writerBox.writer.status == .completed {
                completion(outputURL)
            } else {
                completion(nil)
            }
        }
    }
}

extension RecordingEngine {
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
}
