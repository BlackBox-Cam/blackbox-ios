internal import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import Testing
@testable import BlackBox

struct CaptureRotationTests {
    @Test func dualFeedTimeoutStartsWithAcceptedFootage() {
        let clock = ContinuousClock.now
        let firstFrame = clock.advanced(by: .seconds(4))
        var progress = DualCameraFeedProgress()
        #expect(progress.acceptFrame(from: .front, at: firstFrame) == nil)
        #expect(progress.acceptFrame(from: .front, at: firstFrame.advanced(by: .seconds(1))) == nil)
        #expect(progress.acceptFrame(from: .rear, at: firstFrame.advanced(by: .seconds(2))) == nil)
        #expect(progress.acceptFrame(from: .front, at: firstFrame.advanced(by: .seconds(3))) == nil)
        #expect(progress.acceptFrame(from: .front, at: firstFrame.advanced(by: .seconds(5))) == .rear)
    }

    @Test(arguments: [0, 180])
    func cameraSwitchKeepsTheDrivesPreferredLandscapeOrientation(backAngle: Int) {
        let preferred = CGFloat(backAngle)
        let rear = CaptureEngine.recordingRotation(backCameraAngle: preferred, position: .back)
        let front = CaptureEngine.recordingRotation(backCameraAngle: preferred, position: .front)

        #expect(rear == preferred)
        #expect(front == CGFloat((backAngle + 180) % 360))
    }

    @Test(arguments: [0, 180])
    func portraitNativeFrontCameraUsesAQuarterTurnForLandscape(backAngle: Int) {
        let rotation = CaptureEngine.recordingRotation(
            backCameraAngle: CGFloat(backAngle), position: .front, portraitNativeFormat: true
        )
        #expect(rotation == CGFloat((backAngle + 270) % 360))
    }

    @Test func captureAngleIgnoresSmallChangesInTilt() {
        #expect(CaptureEngine.nearestQuarterTurn(88) == 90)
        #expect(CaptureEngine.nearestQuarterTurn(273) == 270)
        #expect(CaptureEngine.nearestQuarterTurn(359) == 0)
        #expect(CaptureEngine.nearestQuarterTurn(-91) == 270)
    }

    @Test func captureCompositionFillsTheLandscapeCanvasBeforeDrawingTheOverlay() {
        let landscape = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let portrait = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 720, height: 1280))
        let fitted = HUDOverlayRenderer.aspectFill(portrait, width: 1280, height: 720)
        #expect(fitted.extent == landscape)
    }

    @Test func writerPreservesAFourByThreeFrameInALandscapeChunk() async throws {
        let output = URL.temporaryDirectory.appending(path: "\(UUID()).mp4")
        defer { try? FileManager.default.removeItem(at: output) }

        let writer = RecordingEngine()
        try writer.startWriting(
            to: output, width: 640, height: 360, useHEVC: false, expectedFrameRate: 30,
            averageVideoBitRate: 1_000_000, videoBitRateCap: 2_000_000,
            maxKeyFrameInterval: 30, audioBitRate: 64_000
        )
        for index in 0..<3 {
            writer.appendVideoSample(try whiteVideoSample(at: CMTime(value: Int64(index), timescale: 30)))
        }
        _ = try #require(await writer.stopWriting())

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
        let frame = try await generator.image(at: .zero).image
        #expect(frame.width == 640)
        #expect(frame.height == 360)

        let bitmap = try #require(CGContext(
            data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 640,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        bitmap.draw(frame, in: CGRect(x: 0, y: 0, width: 640, height: 360))
        let pixels = try #require(bitmap.data).assumingMemoryBound(to: UInt8.self)
        #expect(pixels[180 * 640 + 15] < 30)
        #expect(pixels[180 * 640 + 320] > 220)
        #expect(pixels[180 * 640 + 625] < 30)
    }

    private func whiteVideoSample(at time: CMTime) throws -> CMSampleBuffer {
        var image: CVPixelBuffer?
        let imageStatus = CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_32BGRA, nil, &image)
        try #require(imageStatus == kCVReturnSuccess)
        let buffer = try #require(image)
        CVPixelBufferLockBaseAddress(buffer, [])
        CVPixelBufferGetBaseAddress(buffer)?.initializeMemory(as: UInt8.self, repeating: 255, count: CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])

        var description: CMVideoFormatDescription?
        let descriptionStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &description
        )
        try #require(descriptionStatus == noErr)
        let format = try #require(description)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        let sampleStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: format,
            sampleTiming: &timing, sampleBufferOut: &sample
        )
        try #require(sampleStatus == noErr)
        return try #require(sample)
    }
}
