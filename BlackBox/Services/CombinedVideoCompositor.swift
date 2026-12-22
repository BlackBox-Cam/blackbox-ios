internal import AVFoundation
import CoreImage
import CoreText

nonisolated final class CombinedVideoInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    struct Layer: Sendable {
        let trackID: CMPersistentTrackID
        let transform: CGAffineTransform
    }

    let timeRange: CMTimeRange
    let layers: [Layer]
    let missingRole: TripVideoRole?
    let enablePostProcessing = false
    let containsTweening = false
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    // Keep numeric track IDs in Sendable layers and box them only for AVFoundation’s getter.
    var requiredSourceTrackIDs: [NSValue]? {
        layers.map { NSNumber(value: $0.trackID) }
    }

    init(range: CMTimeRange, layers: [Layer], missingRole: TripVideoRole?) {
        timeRange = range
        self.layers = layers
        self.missingRole = missingRole
    }
}

/// The framework owns frame requests and buffers. Each request renders independently with
/// an immutable CIContext and immutable captions, so compositor callbacks need no shared state.
nonisolated final class CombinedVideoCompositor: NSObject, AVVideoCompositing {
    private enum RenderError: Error {
        case invalidRequest
    }

    private static let pixelAttributes: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ]

    private let context: CIContext = {
        #if targetEnvironment(simulator)
        CIContext(options: [.useSoftwareRenderer: true])
        #else
        CIContext()
        #endif
    }()

    private let rearMissing = CombinedVideoCompositor.makeCaption("Rear camera unavailable")
    private let frontMissing = CombinedVideoCompositor.makeCaption("Front camera unavailable")

    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: [
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            kCVPixelFormatType_32BGRA
        ]]
    }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] { Self.pixelAttributes }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let instruction = request.videoCompositionInstruction as? CombinedVideoInstruction,
              let destination = request.renderContext.newPixelBuffer()
        else { request.finish(with: RenderError.invalidRequest); return }

        let bounds = CGRect(origin: .zero, size: request.renderContext.size)
        var image = CIImage(color: .black).cropped(to: bounds)
        // Instructions list the topmost layer first.
        for layer in instruction.layers.reversed() {
            guard let frame = request.sourceFrame(byTrackID: layer.trackID) else { continue }
            image = CIImage(cvPixelBuffer: frame).transformed(by: layer.transform).composited(over: image)
        }
        let caption = instruction.missingRole == .rear ? rearMissing : frontMissing
        if instruction.missingRole != nil, let caption {
            image = caption.transformed(by: CGAffineTransform(
                translationX: bounds.width - caption.extent.width - 24, y: 24
            )).composited(over: image)
        }
        context.render(image, to: destination, bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
        request.finish(withComposedVideoFrame: destination)
    }

    private static func makeCaption(_ text: String) -> CIImage? {
        let width = 424
        let height = 48
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let canvas = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        canvas.setFillColor(CGColor(gray: 0, alpha: 0.85))
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 30, nil)
        let attributes = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(gray: 1, alpha: 1)
        ] as CFDictionary
        guard let caption = CFAttributedStringCreate(nil, text as CFString, attributes) else { return nil }
        let line = CTLineCreateWithAttributedString(caption)
        let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
        canvas.textPosition = CGPoint(x: (Double(width) - lineWidth) / 2, y: 14)
        CTLineDraw(line, canvas)
        return canvas.makeImage().map(CIImage.init(cgImage:))
    }
}
