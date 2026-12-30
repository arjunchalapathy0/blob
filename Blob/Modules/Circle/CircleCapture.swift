import AppKit
import ScreenCaptureKit
import Vision

/// Screen grabs and image work for Circle. Everything stays in memory and on this Mac until the
/// user asks Claude something.
enum CircleCapture {
    enum Failure: LocalizedError {
        case noDisplay
        var errorDescription: String? { "No display to capture." }
    }

    /// The whole display at full resolution, without Blob's own windows or the pointer.
    static func screen(_ screen: NSScreen) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == screenID }) ?? content.displays.first else {
            throw Failure.noDisplay
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let scale = screen.backingScaleFactor
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.showsCursor = false
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// A region of `image` (in the unit square, top-left origin) as pixels.
    static func pixels(_ unit: CGRect, in image: CGImage) -> CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return CGRect(x: unit.minX * w, y: unit.minY * h, width: unit.width * w, height: unit.height * h)
            .integral
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
    }

    /// Crops, then scales so the long edge sits between `minEdge` and `maxEdge`. Small crops are
    /// enlarged (up to 3x) so a few words stay legible; big ones shrink to what Claude reads best.
    static func scaled(_ image: CGImage, crop: CGRect? = nil, minEdge: CGFloat = 0, maxEdge: CGFloat) -> CGImage? {
        var source = image
        if let crop, !crop.isEmpty, let cropped = image.cropping(to: crop) { source = cropped }
        let w = CGFloat(source.width), h = CGFloat(source.height)
        let long = max(w, h)
        guard long > 0 else { return nil }
        var scale: CGFloat = 1
        if long > maxEdge { scale = maxEdge / long } else if long < minEdge { scale = min(3, minEdge / long) }
        if scale == 1 { return source }
        let width = max(1, Int((w * scale).rounded())), height = max(1, Int((h * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func jpeg(_ image: CGImage, crop: CGRect? = nil, minEdge: CGFloat = 0, maxEdge: CGFloat,
                     quality: CGFloat) -> Data? {
        guard let scaled = scaled(image, crop: crop, minEdge: minEdge, maxEdge: maxEdge) else { return nil }
        return NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    /// Lines of text on screen, in the unit square with a top-left origin. Tapping a line selects it.
    static func textLines(in image: CGImage) async -> [CGRect] {
        await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            guard (try? handler.perform([request])) != nil else { return [] }
            return (request.results ?? []).map { observation in
                let box = observation.boundingBox
                return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            }
        }.value
    }
}
