import CoreGraphics

enum CaptureGeometry {
    static func rectangle(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(start.x - end.x), height: abs(start.y - end.y))
    }

    static func pixelRect(_ selection: CGRect, points: CGSize, pixels: CGSize) -> CGRect {
        guard points.width > 0, points.height > 0 else { return .null }
        let x = pixels.width / points.width
        let y = pixels.height / points.height
        return CGRect(x: selection.minX * x, y: selection.minY * y,
                      width: selection.width * x, height: selection.height * y)
            .integral.intersection(CGRect(origin: .zero, size: pixels))
    }

    static func move(_ rect: CGRect, dx: CGFloat, dy: CGFloat, inside bounds: CGRect) -> CGRect {
        CGRect(x: min(max(rect.minX + dx, bounds.minX), bounds.maxX - rect.width),
               y: min(max(rect.minY + dy, bounds.minY), bounds.maxY - rect.height),
               width: rect.width, height: rect.height)
    }

    enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        func position(in rect: CGRect) -> CGPoint {
            switch self {
            case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
            case .top: CGPoint(x: rect.midX, y: rect.minY)
            case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
            case .right: CGPoint(x: rect.maxX, y: rect.midY)
            case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
            case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
            case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
            case .left: CGPoint(x: rect.minX, y: rect.midY)
            }
        }

        func resize(_ rect: CGRect, dx: CGFloat, dy: CGFloat, inside bounds: CGRect) -> CGRect {
            var left = rect.minX
            var right = rect.maxX
            var top = rect.minY
            var bottom = rect.maxY
            let minimum: CGFloat = 4
            switch self {
            case .topLeft, .left, .bottomLeft:
                left = min(max(left + dx, bounds.minX), right - minimum)
            case .topRight, .right, .bottomRight:
                right = max(min(right + dx, bounds.maxX), left + minimum)
            default: break
            }
            switch self {
            case .topLeft, .top, .topRight:
                top = min(max(top + dy, bounds.minY), bottom - minimum)
            case .bottomLeft, .bottom, .bottomRight:
                bottom = max(min(bottom + dy, bounds.maxY), top + minimum)
            default: break
            }
            return CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
    }
}
