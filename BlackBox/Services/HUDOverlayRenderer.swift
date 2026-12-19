internal import AVFoundation
import CoreImage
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
    nonisolated(unsafe) private var cachedOverlayKey: OverlayKey?
    nonisolated(unsafe) private var cachedOverlayImage: CIImage?
    nonisolated private let logger = Logger(subsystem: "blackbox", category: "hud-overlay")
    nonisolated(unsafe) private var hasLoggedFirstSuccess: Bool = false
    nonisolated(unsafe) private var hasLoggedFirstFailure: Bool = false
#if DEBUG
    nonisolated(unsafe) private var hasLoggedPerfWarning: Bool = false
#endif

    private nonisolated struct OverlayKey: Equatable {
        let timestamp: String
        let speed: String
        let location: VideoHUDSnapshot.Location?
        let width: Int
        let height: Int
    }

    private nonisolated struct PlateLine {
        let text: String
        let font: String
        var muted = false
    }

    nonisolated init(ciContext: CIContext = CIContext(options: nil)) {
        self.ciContext = ciContext
    }

    nonisolated func render(
        sampleBuffer: CMSampleBuffer, snapshot: VideoHUDSnapshot, captureTime: Date?,
        outputWidth width: Int, outputHeight height: Int
    ) -> CMSampleBuffer? {
#if DEBUG
        let perfStart = CFAbsoluteTimeGetCurrent()
#endif
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return nil }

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
        guard let overlayImage = overlayImageIfNeeded(
            timestamp: timestampText,
            speed: snapshot.speed,
            location: snapshot.location(at: captureTime),
            canvasWidth: width,
            canvasHeight: height
        ) else {
            logFirstFailureIfNeeded("Could not draw video overlay")
            return nil
        }

        let sourceImage = Self.aspectFill(CIImage(cvPixelBuffer: imageBuffer), width: width, height: height)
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

extension HUDOverlayRenderer {
    nonisolated static func aspectFill(_ image: CIImage, width: Int, height: Int) -> CIImage {
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        guard image.extent != canvas else { return image }
        let scale = max(canvas.width / image.extent.width, canvas.height / image.extent.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return scaled.transformed(by: CGAffineTransform(
            translationX: canvas.midX - scaled.extent.midX, y: canvas.midY - scaled.extent.midY
        )).cropped(to: canvas)
    }

    nonisolated func overlayImageIfNeeded(
        timestamp: String, speed: String, location: VideoHUDSnapshot.Location?,
        canvasWidth: Int, canvasHeight: Int
    ) -> CIImage? {
        let key = OverlayKey(timestamp: timestamp, speed: speed, location: location, width: canvasWidth, height: canvasHeight)
        if cachedOverlayKey == key, let cachedOverlayImage { return cachedOverlayImage }

        let scale = max(2.0 / 3.0, CGFloat(min(canvasWidth, canvasHeight)) / 1080)
        let inset = ceil(16 * scale)
        let contentWidth = CGFloat(canvasWidth) - 2 * inset
        let plateWidth = location == nil ? contentWidth : floor((contentWidth - inset) / 2)
        guard let telemetry = makePlate(
            [
                PlateLine(text: timestamp, font: FontName.numericSemiBold),
                PlateLine(text: speed, font: FontName.numericSemiBold)
            ],
            scale: scale, maximumWidth: plateWidth, rightAligned: false
        ), telemetry.extent.height + 2 * inset <= CGFloat(canvasHeight) else { return nil }

        var image = telemetry.transformed(by: CGAffineTransform(translationX: inset, y: inset))
        if let location {
            guard let plate = makePlate(
                locationLines(location), scale: scale, maximumWidth: plateWidth, rightAligned: true
            ), plate.extent.height + 2 * inset <= CGFloat(canvasHeight) else { return nil }
            let x = CGFloat(canvasWidth) - inset - plate.extent.width
            image = plate.transformed(by: CGAffineTransform(translationX: x, y: inset)).composited(over: image)
        }
        cachedOverlayKey = key
        cachedOverlayImage = image
        return image
    }

    private nonisolated func locationLines(_ location: VideoHUDSnapshot.Location) -> [PlateLine] {
        switch location {
        case .known(let place, let coordinates):
            [
                PlateLine(text: place, font: FontName.sansSemiBold),
                PlateLine(text: coordinates, font: FontName.numericSemiBold)
            ]
        case .unnamed(let coordinates):
            [
                PlateLine(text: "Place name unavailable", font: FontName.sansMedium, muted: true),
                PlateLine(text: coordinates, font: FontName.numericSemiBold)
            ]
        case .unavailable(let age):
            [
                PlateLine(text: "Location unavailable", font: FontName.sansMedium, muted: true),
                PlateLine(
                    text: age.map { "GPS lost · last fix \($0) s ago" } ?? "GPS unavailable",
                    font: FontName.numericMedium,
                    muted: true
                )
            ]
        }
    }

    private nonisolated func makePlate(
        _ lines: [PlateLine], scale: CGFloat, maximumWidth: CGFloat, rightAligned: Bool
    ) -> CIImage? {
        let horizontalPadding = ceil(10 * scale)
        let verticalPadding = ceil(7 * scale)
        let lineHeight = ceil(18 * 1.3 * scale)
        let availableWidth = maximumWidth - horizontalPadding * 2
        guard availableWidth > 0 else { return nil }

        let rows = lines.map { row -> (line: CTLine, width: CGFloat) in
            let ink = row.muted
                ? CGColor(red: 198.0 / 255, green: 201.0 / 255, blue: 204.0 / 255, alpha: 1)
                : CGColor(gray: 1, alpha: 1)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(row.font as CFString, 18 * scale, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink
            ]
            let original = CTLineCreateWithAttributedString(NSAttributedString(string: row.text, attributes: attributes))
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            let line = CTLineCreateTruncatedLine(original, Double(availableWidth), .end, ellipsis) ?? original
            return (line, min(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), availableWidth))
        }

        let width = Int(ceil((rows.map(\.width).max() ?? 0) + 2 * horizontalPadding))
        let height = Int(lineHeight * CGFloat(rows.count) + 2 * verticalPadding)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 10.0 / 255, green: 12.0 / 255, blue: 14.0 / 255, alpha: 0.72))
        context.addPath(CGPath(roundedRect: bounds, cornerWidth: 6 * scale, cornerHeight: 6 * scale, transform: nil))
        context.fillPath()
        context.textMatrix = .identity

        for (index, row) in rows.enumerated() {
            let x = rightAligned ? CGFloat(width) - horizontalPadding - row.width : horizontalPadding
            let baseline = CGFloat(height) - verticalPadding - lineHeight * CGFloat(index + 1) + 5 * scale
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(row.line, context)
        }
        return context.makeImage().map { CIImage(cgImage: $0) }
    }
}

private extension HUDOverlayRenderer {
    nonisolated func timestampText(at date: Date) -> String {
        let epochSecond = Int64(date.timeIntervalSince1970)
        if cachedTimestampSecond == epochSecond, let cachedTimestampText {
            return cachedTimestampText
        }

        let format = Date.VerbatimFormatStyle(
            format: "\(day: .twoDigits) \(month: .abbreviated) \(year: .defaultDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            locale: Locale(identifier: "en_GB"),
            timeZone: .current,
            calendar: Calendar(identifier: .gregorian)
        )
        let timestampText = date.formatted(format).uppercased()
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
