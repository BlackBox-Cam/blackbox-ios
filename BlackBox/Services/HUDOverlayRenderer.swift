internal import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import CoreText
import OSLog

/// Renders a lightweight HUD overlay (timestamp + speed) onto captured video frames.
///
/// `nonisolated(unsafe)` storage is used because the project enables default MainActor isolation, but this renderer
/// must run off-main on AVFoundation's capture callback queue.
///
/// Safety invariant:
/// - Instances are only used from a single serial queue (CaptureEngine's data output queue).
final class HUDOverlayRenderer: @unchecked Sendable {
    nonisolated private let ciContext: CIContext
    nonisolated(unsafe) private var pixelBufferPool: CVPixelBufferPool?
    nonisolated(unsafe) private var pixelBufferPoolWidth: Int = 0
    nonisolated(unsafe) private var pixelBufferPoolHeight: Int = 0
    nonisolated(unsafe) private var cachedTimestampSecond: Int64?
    nonisolated(unsafe) private var cachedTimestampText: String?
    nonisolated(unsafe) private var cachedOverlayKey: String?
    nonisolated(unsafe) private var cachedOverlayImage: CIImage?
    nonisolated private let logger = Logger(subsystem: "blackbox", category: "hud-overlay")
    nonisolated(unsafe) private var hasLoggedFirstSuccess: Bool = false
    nonisolated(unsafe) private var hasLoggedFirstFailure: Bool = false
#if DEBUG
    nonisolated(unsafe) private var hasLoggedPerfWarning: Bool = false
#endif

    nonisolated init(ciContext: CIContext = CIContext(options: nil)) {
        self.ciContext = ciContext
    }

    nonisolated func render(sampleBuffer: CMSampleBuffer, speedText: String) -> CMSampleBuffer? {
#if DEBUG
        let perfStart = CFAbsoluteTimeGetCurrent()
#endif
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return nil }

        let width = CVPixelBufferGetWidth(imageBuffer)
        let height = CVPixelBufferGetHeight(imageBuffer)
        ensurePixelBufferPool(width: width, height: height)

        guard let pixelBufferPool else {
            logFirstFailureIfNeeded("CVPixelBufferPool unavailable")
            return nil
        }
        var outputPixelBuffer: CVPixelBuffer?
        let createStatus = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pixelBufferPool, &outputPixelBuffer)
        guard createStatus == kCVReturnSuccess, let outputPixelBuffer else {
            logFirstFailureIfNeeded("CVPixelBufferPoolCreatePixelBuffer failed (\(createStatus))")
            return nil
        }

        let timestampText = timestampTextForCurrentSecond()
        let overlayImage = overlayImageIfNeeded(
            timestampText: timestampText,
            speedText: speedText,
            canvasWidth: width,
            canvasHeight: height
        )

        let sourceImage = CIImage(cvPixelBuffer: imageBuffer)
        let composed = overlayImage
            .composited(over: sourceImage)

        ciContext.render(composed, to: outputPixelBuffer)

        let out = makeVideoSampleBufferCopy(
            original: sampleBuffer,
            with: outputPixelBuffer
        )

        if out != nil, !hasLoggedFirstSuccess {
            hasLoggedFirstSuccess = true
            // Use .notice so it shows up more reliably than .info in development logs.
            logger.notice("HUD overlay is being burned into video frames.")
        } else if out == nil {
            logFirstFailureIfNeeded("Failed to create HUD-processed CMSampleBuffer")
        }

#if DEBUG
        let perfElapsedMs = (CFAbsoluteTimeGetCurrent() - perfStart) * 1000
        if perfElapsedMs > 16, !hasLoggedPerfWarning {
            hasLoggedPerfWarning = true
            logger.warning(
                "HUD overlay render exceeded 16ms: \(perfElapsedMs, privacy: .public) ms"
            )
        }
#endif

        return out
    }
}

private extension HUDOverlayRenderer {
    nonisolated static let timestampStyle = Date.FormatStyle.dateTime
        .year()
        .month()
        .day()
        .hour()
        .minute()
        .second()

    nonisolated func timestampTextForCurrentSecond() -> String {
        let epochSecond = Int64(Date.now.timeIntervalSince1970)
        if cachedTimestampSecond == epochSecond, let cachedTimestampText {
            return cachedTimestampText
        }

        let timestampText = Date(timeIntervalSince1970: TimeInterval(epochSecond))
            .formatted(Self.timestampStyle)
        cachedTimestampSecond = epochSecond
        cachedTimestampText = timestampText
        return timestampText
    }

    nonisolated func logFirstFailureIfNeeded(_ message: String) {
        if hasLoggedFirstFailure { return }
        hasLoggedFirstFailure = true
        logger.warning("HUD overlay disabled: \(message, privacy: .public)")
    }

    nonisolated func ensurePixelBufferPool(width: Int, height: Int) {
        if pixelBufferPool != nil, pixelBufferPoolWidth == width, pixelBufferPoolHeight == height {
            return
        }

        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]

        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool)
        pixelBufferPool = pool
        pixelBufferPoolWidth = width
        pixelBufferPoolHeight = height
    }

    nonisolated func overlayImageIfNeeded(
        timestampText: String,
        speedText: String,
        canvasWidth: Int,
        canvasHeight: Int
    ) -> CIImage {
        let key = "\(timestampText)|\(speedText)|\(canvasWidth)x\(canvasHeight)"

        if cachedOverlayKey == key, let cachedOverlayImage {
            return cachedOverlayImage
        }

        let overlay = makeOverlayCIImage(timestampText: timestampText, speedText: speedText)

        let padding: CGFloat = 16
        let x: CGFloat = padding
        let yFromTop: CGFloat = padding

        // Core Image origin is bottom-left.
        let y = CGFloat(canvasHeight) - overlay.extent.height - yFromTop
        let positioned = overlay.transformed(by: CGAffineTransform(translationX: x, y: y))

        cachedOverlayKey = key
        cachedOverlayImage = positioned
        return positioned
    }

    nonisolated func makeOverlayCIImage(timestampText: String, speedText: String) -> CIImage {
        let timestampFont = CTFontCreateWithName("Menlo" as CFString, 18, nil)
        let speedFont = CTFontCreateWithName("Menlo-Bold" as CFString, 20, nil)

        let white = CGColor(gray: 1.0, alpha: 1.0)
        let timestampAttributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): timestampFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): white
        ]

        let speedAttributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): speedFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): white
        ]

        let timestampLine = CTLineCreateWithAttributedString(NSAttributedString(string: timestampText, attributes: timestampAttributes))
        let speedLine = CTLineCreateWithAttributedString(NSAttributedString(string: speedText, attributes: speedAttributes))

        var tsAscent: CGFloat = 0
        var tsDescent: CGFloat = 0
        let tsWidth = CGFloat(CTLineGetTypographicBounds(timestampLine, &tsAscent, &tsDescent, nil))
        let tsHeight = tsAscent + tsDescent

        var spAscent: CGFloat = 0
        var spDescent: CGFloat = 0
        let spWidth = CGFloat(CTLineGetTypographicBounds(speedLine, &spAscent, &spDescent, nil))
        let spHeight = spAscent + spDescent

        let horizontalPadding: CGFloat = 12
        let verticalPadding: CGFloat = 10
        let spacing: CGFloat = 6

        let width = max(tsWidth, spWidth) + horizontalPadding * 2
        let height = tsHeight + spHeight + spacing + verticalPadding * 2

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let bytesPerRow = Int(width) * 4

        guard let context = CGContext(
            data: nil,
            width: Int(width),
            height: Int(height),
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
        }

        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        context.addPath(path)
        context.fillPath()

        context.textMatrix = CGAffineTransform.identity
        context.setTextDrawingMode(.fill)
        context.setFillColor(white)

        // Core Graphics origin is bottom-left. Compute baselines from the top.
        let tsBaselineY = height - verticalPadding - tsAscent
        context.textPosition = CGPoint(x: horizontalPadding, y: tsBaselineY)
        CTLineDraw(timestampLine, context)

        let spBaselineY = tsBaselineY - tsDescent - spacing - spAscent
        context.textPosition = CGPoint(x: horizontalPadding, y: spBaselineY)
        CTLineDraw(speedLine, context)

        guard let cgImage = context.makeImage() else {
            return CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
        }

        return CIImage(cgImage: cgImage)
    }

    nonisolated func makeVideoSampleBufferCopy(original: CMSampleBuffer, with pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var timingInfo = CMSampleTimingInfo()
        let timingStatus = CMSampleBufferGetSampleTimingInfo(original, at: 0, timingInfoOut: &timingInfo)
        guard timingStatus == noErr else {
            logFirstFailureIfNeeded("CMSampleBufferGetSampleTimingInfo failed (\(timingStatus))")
            return nil
        }

        var outputFormatDescription: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &outputFormatDescription
        )
        guard formatStatus == noErr, let outputFormatDescription else {
            logFirstFailureIfNeeded("CMVideoFormatDescriptionCreateForImageBuffer failed (\(formatStatus))")
            return nil
        }

        var out: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: outputFormatDescription,
            sampleTiming: &timingInfo,
            sampleBufferOut: &out
        )
        guard status == noErr, let out else {
            logFirstFailureIfNeeded("CMSampleBufferCreateReadyWithImageBuffer failed (\(status))")
            return nil
        }

        if let attachments = CMCopyDictionaryOfAttachments(
            allocator: kCFAllocatorDefault,
            target: original,
            attachmentMode: kCMAttachmentMode_ShouldPropagate
        ) {
            CMSetAttachments(out, attachments: attachments, attachmentMode: kCMAttachmentMode_ShouldPropagate)
        }

        return out
    }
}
