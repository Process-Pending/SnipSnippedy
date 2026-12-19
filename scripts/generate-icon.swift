import AppKit
import ImageIO
import UniformTypeIdentifiers

// Run from the repository root:
// swiftc SnipSnippedy/Brand.swift scripts/generate-icon.swift -o /tmp/snip-icon
// /tmp/snip-icon

@main
struct IconGenerator {
    static func image(size: Int) -> CGImage {
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(size) / 1024
        context.scaleBy(x: scale, y: scale)

        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        let silhouette = CGPath(roundedRect: tile, cornerWidth: 184, cornerHeight: 184,
                                transform: nil)
        context.setFillColor(Brand.graphite.cgColor)
        context.addPath(silhouette)
        context.fillPath()

        context.setStrokeColor(Brand.grey.withAlphaComponent(0.65).cgColor)
        context.setLineWidth(4)
        context.addPath(CGPath(roundedRect: tile.insetBy(dx: 3, dy: 3), cornerWidth: 181,
                               cornerHeight: 181, transform: nil))
        context.strokePath()

        context.setStrokeColor(Brand.lime.cgColor)
        context.setLineWidth(48)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Four brackets, based on SnipSnippedy's existing selection reticle.
        for (x, y, horizontal, vertical) in [(320.0, 320.0, 1.0, 1.0), (704, 320, -1, 1),
                                             (320, 704, 1, -1), (704, 704, -1, -1)] {
            context.move(to: CGPoint(x: x, y: y + vertical * 108))
            context.addLine(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + horizontal * 108, y: y))
        }
        context.strokePath()
        return context.makeImage()!
    }

    static func writePNG(size: Int, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image(size: size), nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func main() throws {
        let files = FileManager.default
        let temporary = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let iconset = temporary.appendingPathComponent("AppIcon.iconset", isDirectory: true)
        try files.createDirectory(at: iconset, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temporary) }

        for size in [16, 32, 128, 256, 512] {
            try writePNG(size: size, to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
            try writePNG(size: size * 2, to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
        }

        let iconutil = Process()
        iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        iconutil.arguments = ["-c", "icns", iconset.path, "-o", "SnipSnippedy/AppIcon.icns"]
        try iconutil.run()
        iconutil.waitUntilExit()
        guard iconutil.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }

        try writePNG(size: 256, to: URL(fileURLWithPath: "docs/AppIcon.png"))
    }
}
