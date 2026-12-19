import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText

enum MarkupTool: String, CaseIterable, Identifiable {
    case select, pen, highlighter, arrow, line, rectangle, ellipse, text, blur, pixelate, solid

    var id: Self { self }
    var label: String {
        switch self {
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .solid: "Solid redaction"
        default: rawValue.capitalized
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .pen: "pencil.tip"
        case .highlighter: "highlighter"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .text: "textformat"
        case .blur: "drop"
        case .pixelate: "square.grid.3x3"
        case .solid: "rectangle.fill"
        }
    }

    var redacts: Bool { self == .blur || self == .pixelate || self == .solid }
    var freehand: Bool { self == .pen || self == .highlighter }
    var hasStroke: Bool { !redacts && self != .select && self != .text }
}

struct Mark: Identifiable {
    let id = UUID()
    let tool: MarkupTool
    let color: CGColor
    let width: CGFloat
    let start: CGPoint
    var end: CGPoint
    var points: [CGPoint] = []
    var text = ""
    var patch: CGImage?

    var font: CTFont { CTFontCreateWithName(".AppleSystemUIFont" as CFString, width * 2 + 12, nil) }

    var bounds: CGRect {
        if tool == .text {
            let lines = text.components(separatedBy: .newlines)
            let lineWidth = lines.map { CGFloat(CTLineGetTypographicBounds(textLine($0), nil, nil, nil)) }.max() ?? 0
            return CGRect(x: start.x, y: start.y, width: lineWidth + 3, height: lineHeight * CGFloat(lines.count))
        }
        if let first = points.first {
            let extremes = points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { bounds, point in
                CGRect(x: min(bounds.minX, point.x), y: min(bounds.minY, point.y),
                       width: max(bounds.maxX, point.x) - min(bounds.minX, point.x),
                       height: max(bounds.maxY, point.y) - min(bounds.minY, point.y))
            }
            return extremes
        }
        let rect = CaptureGeometry.rectangle(from: start, to: end)
        return tool.redacts ? rect.integral : rect
    }

    var strokeWidth: CGFloat { tool == .highlighter ? width * 3 : width }
    var lineHeight: CGFloat { ceil((CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)) * 1.12) }

    func textLine(_ text: String) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    func hit(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        if tool.redacts || tool == .text {
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
        let target = path.copy(strokingWithWidth: strokeWidth + tolerance * 2, lineCap: .round,
                               lineJoin: .round, miterLimit: 4)
        return target.contains(point)
    }

    var path: CGPath {
        let path = CGMutablePath()
        switch tool {
        case .pen, .highlighter:
            guard let first = points.first else { return path }
            path.move(to: first)
            if points.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y)) }
            else { path.addLines(between: points) }
        case .arrow, .line:
            path.move(to: start)
            path.addLine(to: end)
            if tool == .arrow {
                let direction = atan2(end.y - start.y, end.x - start.x)
                let length = min(max(width * 4, 10), hypot(end.x - start.x, end.y - start.y) * 0.6)
                let left = CGPoint(x: end.x - cos(direction - .pi / 6) * length,
                                   y: end.y - sin(direction - .pi / 6) * length)
                let right = CGPoint(x: end.x - cos(direction + .pi / 6) * length,
                                    y: end.y - sin(direction + .pi / 6) * length)
                path.move(to: left)
                path.addLine(to: end)
                path.addLine(to: right)
            }
        case .rectangle: path.addRect(bounds)
        case .ellipse: path.addEllipse(in: bounds)
        default: break
        }
        return path
    }
}

enum MarkupRenderer {
    static func draw(_ image: CGImage, marks: [Mark], draft: Mark? = nil, in context: CGContext) {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.saveGState()
        context.clip(to: bounds)
        drawImage(image, at: bounds, in: context)
        for mark in marks where !mark.tool.redacts { drawMark(mark, in: context) }
        if let draft, !draft.tool.redacts { drawMark(draft, in: context) }
        for mark in marks where mark.tool.redacts { drawMark(mark, in: context) }
        if let draft, draft.tool.redacts {
            context.setFillColor(CGColor(gray: 0, alpha: 0.4))
            context.fill(draft.bounds)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
            context.setLineWidth(2)
            context.stroke(draft.bounds)
        }
        context.restoreGState()
    }

    static func render(_ image: CGImage, marks: [Mark]) throws -> CGImage {
        if marks.isEmpty { return image }
        let space = image.colorSpace?.model == .rgb ? image.colorSpace : nil
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw SnipError.renderFailed }
        context.translateBy(x: 0, y: CGFloat(image.height))
        context.scaleBy(x: 1, y: -1)
        draw(image, marks: marks, in: context)
        guard let rendered = context.makeImage() else { throw SnipError.renderFailed }
        return rendered
    }

    static func makePatch(_ mark: Mark, base: CGImage, context: CIContext) throws -> CGImage? {
        guard mark.tool == .blur || mark.tool == .pixelate else { return nil }
        let rect = mark.bounds.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height))
        guard rect == mark.bounds, !rect.isEmpty, let crop = base.cropping(to: rect) else {
            throw SnipError.renderFailed
        }
        let input = CIImage(cgImage: crop)
        let filtered: CIImage?
        if mark.tool == .blur {
            let filter = CIFilter.gaussianBlur()
            filter.inputImage = input.clampedToExtent()
            filter.radius = Float(max(18, min(70, max(rect.width, rect.height) / 7)))
            filtered = filter.outputImage
        } else {
            let filter = CIFilter.pixellate()
            filter.inputImage = input.clampedToExtent()
            filter.scale = Float(max(16, min(56, min(rect.width, rect.height) / 4)))
            filter.center = CGPoint(x: rect.width / 2, y: rect.height / 2)
            filtered = filter.outputImage
        }
        let colorSpace = base.colorSpace?.model == .rgb ? base.colorSpace : nil
        guard let filtered, let patch = context.createCGImage(filtered, from: input.extent, format: .RGBA8,
                                                               colorSpace: colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!) else {
            throw SnipError.renderFailed
        }
        return patch
    }

    private static func drawImage(_ image: CGImage, at rect: CGRect, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func drawMark(_ mark: Mark, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        if mark.tool.redacts {
            // Fill every pixel under the patch, even if a filter returns transparent edge pixels.
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(mark.bounds)
            if let patch = mark.patch { drawImage(patch, at: mark.bounds, in: context) }
        } else if mark.tool == .text {
            context.translateBy(x: mark.start.x, y: mark.start.y)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            for (index, line) in mark.text.components(separatedBy: .newlines).enumerated() {
                context.textPosition = CGPoint(x: 0, y: -CTFontGetAscent(mark.font) - CGFloat(index) * mark.lineHeight)
                CTLineDraw(mark.textLine(line), context)
            }
        } else {
            context.setStrokeColor(mark.color)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(mark.strokeWidth)
            if mark.tool == .highlighter {
                context.setAlpha(0.38)
            }
            context.addPath(mark.path)
            context.strokePath()
        }
    }
}
