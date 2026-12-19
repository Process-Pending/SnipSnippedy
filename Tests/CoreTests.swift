import AppKit
import Carbon.HIToolbox
import CoreImage
import ImageIO
import Testing

@Suite struct CaptureGeometryTests {
    @Test func testReverseDragAndIntegralRetinaCrop() {
        let selection = CaptureGeometry.rectangle(from: CGPoint(x: 40.25, y: 21.25), to: CGPoint(x: 10.75, y: 5.25))
        let crop = CaptureGeometry.pixelRect(selection, points: CGSize(width: 100, height: 80),
                                             pixels: CGSize(width: 200, height: 160))
        #expect(crop == CGRect(x: 21, y: 10, width: 60, height: 33))
    }

    @Test func testCropClipsAtDisplayEdgeAndUsesIndependentAxes() {
        let crop = CaptureGeometry.pixelRect(CGRect(x: 95, y: 70, width: 13, height: 20),
                                             points: CGSize(width: 100, height: 80),
                                             pixels: CGSize(width: 150, height: 160))
        #expect(crop == CGRect(x: 142, y: 140, width: 8, height: 20))
    }

    @Test func testMovementStopsAtScreenEdges() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let rect = CGRect(x: 20, y: 20, width: 30, height: 30)
        #expect(CaptureGeometry.move(rect, dx: -100, dy: 100, inside: bounds) == CGRect(x: 0, y: 70, width: 30, height: 30))
    }

    @Test func testAllResizeHandlesStayInBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let rect = CGRect(x: 20, y: 20, width: 30, height: 30)
        for handle in CaptureGeometry.Handle.allCases {
            for delta in [-200.0, 200.0] {
                let resized = handle.resize(rect, dx: delta, dy: delta, inside: bounds)
                #expect(bounds.contains(resized))
                #expect(resized.width >= 4)
                #expect(resized.height >= 4)
            }
        }
        #expect(CaptureGeometry.Handle.topLeft.resize(rect, dx: -50, dy: 40, inside: bounds) == CGRect(x: 0, y: 46, width: 50, height: 4))
    }
}

@Suite struct MarkupTests {
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var color: CGColor { CGColor(red: 1, green: 0, blue: 0, alpha: 1) }

    // A synthetic, asymmetric image makes a vertically inverted render visible in pixel checks.
    private func fixture() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 96, height: 64, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: colorSpace,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 96, height: 64))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 96, height: 16))
        context.setFillColor(.black)
        context.fill(CGRect(x: 23, y: 45, width: 3, height: 7))
        return try #require(context.makeImage())
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let crop = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                                  bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes
    }

    @Test func testSolidRedactionReplacesOriginalPixelsAtTopLeft() throws {
        let original = try fixture()
        let mark = Mark(tool: .solid, color: color, width: 2,
                        start: CGPoint(x: 18, y: 8), end: CGPoint(x: 36, y: 22))
        let exported = try MarkupRenderer.render(original, marks: [mark])
        #expect(exported.width == original.width)
        #expect(exported.height == original.height)
        #expect(try pixel(exported, x: 19, y: 9) == [0, 0, 0, 255])
        let originalBottom = try pixel(original, x: 19, y: 55)
        let exportedBottom = try pixel(exported, x: 19, y: 55)
        #expect(originalBottom[2] > 245 && originalBottom[0] < 10)
        #expect(exportedBottom == originalBottom)
        #expect(try pixel(exported, x: 17, y: 9) == [255, 255, 255, 255])
    }

    @Test func testBlurAndPixelateProduceFlattenedPatches() throws {
        let original = try fixture()
        let context = CIContext(options: [.useSoftwareRenderer: true])
        for tool in [MarkupTool.blur, .pixelate] {
            var mark = Mark(tool: tool, color: color, width: 2,
                            start: CGPoint(x: 12, y: 4), end: CGPoint(x: 48, y: 30))
            let patch = try MarkupRenderer.makePatch(mark, base: original, context: context)
            #expect(patch != nil)
            mark.patch = patch
            let rendered = try MarkupRenderer.render(original, marks: [mark])
            let before = try pixel(original, x: 24, y: 15)
            let after = try pixel(rendered, x: 24, y: 15)
            #expect(before != after)
            #expect(after.last == 255)
            #expect(try pixel(original, x: 11, y: 15) == pixel(rendered, x: 11, y: 15))
        }
    }

    @Test func testLineAndEllipseUseImageCoordinatesForSelection() {
        let line = Mark(tool: .line, color: color, width: 4,
                        start: CGPoint(x: 10, y: 5), end: CGPoint(x: 30, y: 5))
        #expect(line.hit(CGPoint(x: 15, y: 7), tolerance: 1))
        #expect(!line.hit(CGPoint(x: 15, y: 12), tolerance: 1))
        let ellipse = Mark(tool: .ellipse, color: color, width: 2,
                           start: CGPoint(x: 10, y: 10), end: CGPoint(x: 30, y: 30))
        #expect(!ellipse.hit(CGPoint(x: 20, y: 20), tolerance: 2))
        #expect(ellipse.hit(CGPoint(x: 20, y: 10), tolerance: 2))
    }

    @MainActor
    @Test func testUndoRedoAndDeletionDiscardObsoleteRedoBranch() throws {
        let document = try MarkupDocument(image: fixture())
        document.tool = .rectangle
        var mark = document.makeMark(at: CGPoint(x: 10, y: 10))
        mark.end = CGPoint(x: 40, y: 40)
        document.add(mark)
        #expect(document.selected == mark.id)
        document.removeSelection()
        #expect(document.marks.isEmpty)
        document.undo()
        #expect(document.marks.map(\.id) == [mark.id])
        document.redo()
        #expect(document.marks.isEmpty)
        document.undo()
        document.removeSelection()
        #expect(!document.canRedo)
    }

    @Test func testImageFormatsDecodeAtOriginalDimensions() throws {
        let original = try fixture()
        for format in ImageFormat.allCases {
            let data = try ImageEncoding.encode(original, format: format)
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            #expect(CGImageSourceGetType(source) as String? == format.type.identifier)
            #expect(CGImageSourceGetCount(source) == 1)
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(decoded.width == original.width)
            #expect(decoded.height == original.height)
        }
    }

    @MainActor
    @Test func testCopyWritesDecodablePNGToPasteboard() throws {
        let original = try fixture()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try ImageExport.copy(original, to: pasteboard)
        let data = try #require(pasteboard.data(forType: .png))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == original.width)
        #expect(image.height == original.height)
    }

    @Test func testFilenameIsTimestampedAndSafe() {
        let filename = ImageEncoding.filename(date: Date(timeIntervalSince1970: 1_700_000_000.125))
        #expect(filename.range(of: #"^Snip \d{4}-\d{2}-\d{2} at \d{2}\.\d{2}\.\d{2}\.125$"#,
                                        options: .regularExpression) != nil)
    }

    @MainActor
    @Test func testSystemRejectsDuplicateGlobalRegistration() throws {
        let target = GetApplicationEventTarget()
        var first: EventHotKeyRef?
        var second: EventHotKeyRef?
        let modifiers = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        let status = RegisterEventHotKey(UInt32(kVK_F12), modifiers,
                                         EventHotKeyID(signature: 0x534E5453, id: 1), target, UInt32(kEventHotKeyExclusive), &first)
        try #require(status == noErr)
        defer {
            if let first { UnregisterEventHotKey(first) }
            if let second { UnregisterEventHotKey(second) }
        }
        #expect(RegisterEventHotKey(UInt32(kVK_F12), modifiers,
                                           EventHotKeyID(signature: 0x534E5453, id: 2), target, UInt32(kEventHotKeyExclusive), &second) == eventHotKeyExistsErr)
    }

    @MainActor
    @Test func testShortcutNormalizesModifiersAndRejectsUnmodifiedKeys() throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                                                   modifierFlags: [.command, .shift], timestamp: 0,
                                                   windowNumber: 0, context: nil, characters: "S",
                                                   charactersIgnoringModifiers: "S", isARepeat: false,
                                                   keyCode: UInt16(kVK_ANSI_S)))
        let shortcut = try #require(Shortcut(event: event))
        #expect(shortcut.keyCode == Shortcut.standard.keyCode)
        #expect(shortcut.modifiers == Shortcut.standard.modifiers)
        let bareKey = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                     timestamp: 0, windowNumber: 0, context: nil, characters: "s",
                                                     charactersIgnoringModifiers: "s", isARepeat: false,
                                                     keyCode: UInt16(kVK_ANSI_S)))
        #expect(Shortcut(event: bareKey) == nil)
    }
}

@MainActor
@Suite struct OverlayInputTests {
    @Test func testDragMoveResizeAndEscapeThroughAppKitView() throws {
        _ = NSApplication.shared
        let overlay = OverlayView(frame: CGRect(x: 0, y: 0, width: 640, height: 480),
                                  pixels: CGSize(width: 1280, height: 960))
        var action: CaptureAction?
        overlay.onAction = { action = $0 }

        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            let position = overlay.convert(CGPoint(x: x, y: y), to: nil)
            return try #require(NSEvent.mouseEvent(with: type, location: position, modifierFlags: [],
                                                     timestamp: 0, windowNumber: 0, context: nil,
                                                     eventNumber: 1, clickCount: 1, pressure: 1))
        }

        overlay.mouseDown(with: try mouse(.leftMouseDown, 60, 50))
        overlay.mouseDragged(with: try mouse(.leftMouseDragged, 220, 170))
        overlay.mouseUp(with: try mouse(.leftMouseUp, 220, 170))
        let firstRegion = CGRect(x: 60, y: 50, width: 160, height: 120)
        #expect(overlay.selection == firstRegion)
        let toolbar = try #require(overlay.subviews.first)
        #expect(toolbar.frame.width > 100)
        #expect(toolbar.frame.height > 30)
        #expect(!toolbar.frame.intersects(firstRegion))

        overlay.mouseDown(with: try mouse(.leftMouseDown, 120, 100))
        overlay.mouseDragged(with: try mouse(.leftMouseDragged, 150, 110))
        overlay.mouseUp(with: try mouse(.leftMouseUp, 150, 110))
        #expect(overlay.selection == CGRect(x: 90, y: 60, width: 160, height: 120))

        overlay.mouseDown(with: try mouse(.leftMouseDown, 250, 180))
        overlay.mouseDragged(with: try mouse(.leftMouseDragged, 300, 210))
        overlay.mouseUp(with: try mouse(.leftMouseUp, 300, 210))
        #expect(overlay.selection == CGRect(x: 90, y: 60, width: 210, height: 150))

        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                   timestamp: 0, windowNumber: 0, context: nil,
                                                   characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
                                                   isARepeat: false, keyCode: UInt16(kVK_Escape)))
        overlay.keyDown(with: escape)
        #expect(action == .cancel)
    }
}
