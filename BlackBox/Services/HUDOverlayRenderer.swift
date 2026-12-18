internal import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import CoreText
import OSLog

/// Renders a lightweight HUD overlay (timestamp, speed and location) onto captured video frames.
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

    nonisolated func render(sampleBuffer: CMSampleBuffer, snapshot: VideoHUDSnapshot, captureTime: Date?) -> CMSampleBuffer? {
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

        let timestampText = timestampText(at: captureTime ?? .now)
        let location = snapshot.locationLines(at: captureTime)
        guard let overlayImage = overlayImageIfNeeded(
            lines: [timestampText, snapshot.speed, location.place, location.coordinates],
            canvasWidth: width,
            canvasHeight: height
        ) else {
            logFirstFailureIfNeeded("Could not draw video overlay")
            return nil
        }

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

    nonisolated func timestampText(at date: Date) -> String {
        let epochSecond = Int64(date.timeIntervalSince1970)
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

    nonisolated func overlayImageIfNeeded(lines: [String], canvasWidth: Int, canvasHeight: Int) -> CIImage? {
        let key = lines.joined(separator: "\n") + "|\(canvasWidth)x\(canvasHeight)"
        if cachedOverlayKey == key, let cachedOverlayImage { return cachedOverlayImage }

        let scale = max(0.75, min(CGFloat(canvasWidth) / 1280, CGFloat(canvasHeight) / 720))
        let margin = 16 * scale
        guard let overlay = makeOverlayCIImage(lines: lines, scale: scale, maximumWidth: CGFloat(canvasWidth) - 2 * margin)
        else { return nil }

        let y = CGFloat(canvasHeight) - overlay.extent.height - margin
        guard y >= 0 else { return nil }
        let positioned = overlay.transformed(by: CGAffineTransform(translationX: margin, y: y))
        cachedOverlayKey = key
        cachedOverlayImage = positioned
        return positioned
    }

    nonisolated func makeOverlayCIImage(lines: [String], scale: CGFloat, maximumWidth: CGFloat) -> CIImage? {
        let horizontalPadding = ceil(12 * scale)
        let verticalPadding = ceil(10 * scale)
        let spacing = ceil(5 * scale)
        let availableWidth = maximumWidth - horizontalPadding * 2
        guard availableWidth > 0 else { return nil }
        let white = CGColor(gray: 1, alpha: 1)

        let rows = lines.enumerated().map { index, text -> (line: CTLine, ascent: CGFloat, descent: CGFloat, width: CGFloat) in
            let bold = index == 1
            let font = CTFontCreateWithName((bold ? "Menlo-Bold" : "Menlo") as CFString, (bold ? 22 : 20) * scale, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): white
            ]
            let original = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            let line = CTLineCreateTruncatedLine(original, Double(availableWidth), .end, ellipsis) ?? original
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            return (line, ascent, descent, min(CGFloat(width), availableWidth))
        }
        let width = Int(ceil((rows.map { $0.width }.max() ?? 0) + 2 * horizontalPadding))
        let height = Int(ceil(rows.reduce(0) { $0 + $1.ascent + $1.descent } + spacing * CGFloat(rows.count - 1) + 2 * verticalPadding))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(gray: 0, alpha: 0.72))
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 10 * scale, cornerHeight: 10 * scale, transform: nil))
        context.fillPath()
        context.textMatrix = .identity

        var y = CGFloat(height) - verticalPadding
        for row in rows {
            y -= row.ascent
            context.textPosition = CGPoint(x: horizontalPadding, y: y)
            CTLineDraw(row.line, context)
            y -= row.descent + spacing
        }
        return context.makeImage().map { CIImage(cgImage: $0) }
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
