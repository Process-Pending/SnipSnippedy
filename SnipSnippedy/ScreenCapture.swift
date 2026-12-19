import AppKit
import ScreenCaptureKit

enum SnipError: LocalizedError {
    case displayUnavailable, invalidRegion, exportFailed, clipboardFailed, renderFailed

    var errorDescription: String? {
        switch self {
        case .displayUnavailable: "The selected display is no longer available. Start a new snip."
        case .invalidRegion: "The screen region could not be captured. Select it again."
        case .exportFailed: "The image could not be encoded in the selected format."
        case .clipboardFailed: "The image could not be copied to the clipboard."
        case .renderFailed: "The annotated image could not be rendered. Your edits are still open."
        }
    }
}

struct ScreenSource {
    let filter: SCContentFilter
    let pixels: CGSize

    init?(filter: SCContentFilter) {
        let scale = CGFloat(filter.pointPixelScale)
        let size = filter.contentRect.size
        let pixels = CGSize(width: (size.width * scale).rounded(),
                            height: (size.height * scale).rounded())
        guard pixels.width > 0, pixels.height > 0 else { return nil }
        self.filter = filter
        self.pixels = pixels
    }

    var configuration: SCStreamConfiguration {
        let value = SCStreamConfiguration()
        value.width = Int(pixels.width)
        value.height = Int(pixels.height)
        value.showsCursor = false
        value.capturesAudio = false
        return value
    }
}

@MainActor
enum ScreenCapture {
    static func sources(excluding windows: Set<CGWindowID> = []) async throws -> [CGDirectDisplayID: ScreenSource] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let disposableWindows = content.windows.filter { windows.contains($0.windowID) }
        var sources: [CGDirectDisplayID: ScreenSource] = [:]
        for display in content.displays {
            let filter = SCContentFilter(display: display, excludingWindows: disposableWindows)
            sources[display.displayID] = ScreenSource(filter: filter)
        }
        return sources
    }

    static func image(source: ScreenSource, rect: CGRect, points: CGSize) async throws -> CGImage {
        let full = try await SCScreenshotManager.captureImage(contentFilter: source.filter,
                                                              configuration: source.configuration)
        let pixels = CGSize(width: full.width, height: full.height)
        let crop = CaptureGeometry.pixelRect(rect, points: points, pixels: pixels)
        guard !crop.isEmpty, let image = full.cropping(to: crop) else { throw SnipError.invalidRegion }
        // Materialize only the selected pixels so neither the editor nor export retains the full frame.
        let colorSpace = image.colorSpace?.model == .rgb ? image.colorSpace : nil
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw SnipError.invalidRegion
        }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let result = context.makeImage() else { throw SnipError.invalidRegion }
        return result
    }
}
