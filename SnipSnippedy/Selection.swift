import AppKit
import QuartzCore

enum CaptureAction: String, CaseIterable {
    case copy, save, markup, cancel

    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .copy: "doc.on.doc"
        case .save: "square.and.arrow.down"
        case .markup: "pencil.tip.crop.circle"
        case .cancel: "xmark"
        }
    }

    var keys: String {
        switch self {
        case .copy: "Return or Command-C"
        case .save: "Command-S"
        case .markup: "Command-M"
        case .cancel: "Escape"
        }
    }
}

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        setFrame(screen.frame, display: false)
    }
}

final class OverlayView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var onBegin: (() -> Void)?
    var onAction: ((CaptureAction) -> Void)?
    var reduceTransparency = false { didSet { updateAppearance() } }
    var reduceMotion = false
    var showsGuide = false { didSet { needsDisplay = true } }
    private let pixels: CGSize
    private(set) var selection: CGRect?
    private var toolbar: NSVisualEffectView?
    private var tracking: NSTrackingArea?
    private var buttons: [NSButton] = []
    private var drag: Drag?

    private enum Drag {
        case create(CGPoint)
        case move(CGPoint, CGRect)
        case resize(CGPoint, CGRect, CaptureGeometry.Handle)
    }

    init(frame: CGRect, pixels: CGSize) {
        self.pixels = pixels
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Screen region selection")
        setAccessibilityHelp("Press Space to select the centre of this display. Use arrow keys to move, Shift and arrow keys to resize, Tab for actions, or Escape to cancel.")
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(dirtyRect)
        if let selection {
            NSColor.black.withAlphaComponent(0.015).setFill()
            NSBezierPath(rect: selection).fill()
        }
        let shade = NSBezierPath(rect: bounds)
        if let selection { shade.appendRect(selection) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(reduceTransparency ? 0.72 : 0.40).setFill()
        shade.fill()
        guard let selection else {
            if showsGuide {
                drawBadge("Drag to select an area  ·  Esc to cancel",
                          center: CGPoint(x: bounds.midX, y: bounds.midY - 28))
            }
            return
        }
        NSColor.black.withAlphaComponent(0.65).setStroke()
        let edge = NSBezierPath(rect: selection)
        edge.lineWidth = 3
        edge.stroke()
        Brand.lime.setStroke()
        edge.lineWidth = 1
        edge.stroke()

        for handle in CaptureGeometry.Handle.allCases {
            let point = handle.position(in: selection)
            let path = NSBezierPath(roundedRect: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6),
                                    xRadius: 1.5, yRadius: 1.5)
            Brand.lime.setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.65).setStroke()
            path.lineWidth = 0.75
            path.stroke()
        }

        let size = CaptureGeometry.pixelRect(selection, points: bounds.size, pixels: pixels).size
        let y = selection.minY >= 30 ? selection.minY - 15 : min(selection.minY + 17, bounds.maxY - 14)
        if !selection.isEmpty {
            drawBadge("\(Int(size.width)) × \(Int(size.height)) px", center: CGPoint(x: selection.midX, y: y))
        }
    }

    private func drawBadge(_ string: String, center: CGPoint) {
        let text = NSAttributedString(string: string, attributes: [
            .foregroundColor: Brand.lightGrey,
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        ])
        let size = text.size()
        let x = min(max(center.x - size.width / 2, 14), bounds.maxX - size.width - 14)
        let origin = CGPoint(x: x, y: center.y - size.height / 2)
        let rect = CGRect(origin: origin, size: size)
        Brand.graphite.withAlphaComponent(reduceTransparency ? 1 : 0.95).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: -8, dy: -4), xRadius: 6, yRadius: 6).fill()
        text.draw(at: origin)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseMoved, .cursorUpdate],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(at: point(event)) }
    override func mouseMoved(with event: NSEvent) { updateCursor(at: point(event)) }

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    private func handle(at point: CGPoint, in rect: CGRect) -> CaptureGeometry.Handle? {
        CaptureGeometry.Handle.allCases.first {
            let target = $0.position(in: rect)
            return abs(point.x - target.x) <= 7 && abs(point.y - target.y) <= 7
        }
    }

    private func updateCursor(at position: CGPoint) {
        if toolbar?.frame.contains(position) == true {
            NSCursor.arrow.set()
        } else if let selection, let handle = handle(at: position, in: selection) {
            switch handle {
            case .top, .bottom: NSCursor.resizeUpDown.set()
            case .left, .right: NSCursor.resizeLeftRight.set()
            case .topLeft, .bottomRight: NSCursor.frameResize(position: .topLeft, directions: .all).set()
            case .topRight, .bottomLeft: NSCursor.frameResize(position: .topRight, directions: .all).set()
            }
        } else if selection?.contains(position) == true {
            NSCursor.openHand.set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let start = point(event)
        onBegin?()
        window?.makeFirstResponder(self)
        hideToolbar()
        if let selection, let hit = handle(at: start, in: selection) {
            drag = .resize(start, selection, hit)
        } else if let selection, selection.contains(start) {
            drag = .move(start, selection)
            NSCursor.closedHand.set()
        } else {
            selection = nil
            drag = .create(start)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let position = point(event)
        switch drag {
        case .create(let start):
            let end = CGPoint(x: min(max(position.x, 0), bounds.width), y: min(max(position.y, 0), bounds.height))
            selection = CaptureGeometry.rectangle(from: start, to: end)
        case .move(let start, let original):
            selection = CaptureGeometry.move(original, dx: position.x - start.x, dy: position.y - start.y, inside: bounds)
        case .resize(let start, let original, let handle):
            selection = handle.resize(original, dx: position.x - start.x, dy: position.y - start.y, inside: bounds)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        drag = nil
        if let selection, selection.width >= 4, selection.height >= 4 {
            finishSelection(selection)
        } else {
            clear()
            showsGuide = true
        }
        updateCursor(at: point(event))
    }

    func clear() {
        selection = nil
        drag = nil
        hideToolbar()
        setAccessibilityValue(nil)
        needsDisplay = true
    }

    private func finishSelection(_ rect: CGRect, announce: Bool = true) {
        selection = rect
        showsGuide = false
        needsDisplay = true
        let size = CaptureGeometry.pixelRect(rect, points: bounds.size, pixels: pixels).size
        let description = "\(Int(size.width)) by \(Int(size.height)) pixels"
        setAccessibilityValue(description)
        if announce {
            NSAccessibility.post(element: self, notification: .announcementRequested,
                                 userInfo: [.announcement: description, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
        showToolbar()
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onAction?(.cancel)
        case 36 where selection != nil: onAction?(.copy)
        case 48 where !buttons.isEmpty:
            window?.makeFirstResponder(event.modifierFlags.contains(.shift) ? buttons.last : buttons.first)
        case 49 where selection == nil:
            onBegin?()
            finishSelection(bounds.insetBy(dx: bounds.width / 4, dy: bounds.height / 4))
        case 123...126:
            guard let selection else { return }
            let amount: CGFloat = event.modifierFlags.contains(.option) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -amount : event.keyCode == 124 ? amount : 0
            let dy: CGFloat = event.keyCode == 126 ? -amount : event.keyCode == 125 ? amount : 0
            let rect = event.modifierFlags.contains(.shift)
                ? CaptureGeometry.Handle.bottomRight.resize(selection, dx: dx, dy: dy, inside: bounds)
                : CaptureGeometry.move(selection, dx: dx, dy: dy, inside: bounds)
            finishSelection(rect, announce: false)
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard selection != nil, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
        else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c": onAction?(.copy)
        case "s": onAction?(.save)
        case "m": onAction?(.markup)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func cancelOperation(_ sender: Any?) { onAction?(.cancel) }

    private func hideToolbar() {
        toolbar?.removeFromSuperview()
        toolbar = nil
        buttons.removeAll()
    }

    private func showToolbar() {
        guard let selection else { return }
        if let toolbar {
            toolbar.frame = toolbarFrame(for: selection, size: toolbar.frame.size)
            return
        }

        let material = NSVisualEffectView()
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 12
        material.layer?.masksToBounds = true
        material.layer?.borderWidth = 1

        buttons = CaptureAction.allCases.map { action in
            let button = CaptureButton(title: action.title,
                                       image: NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil) ?? NSImage(),
                                       target: self, action: #selector(chooseAction(_:)))
            button.actionValue = action
            button.imagePosition = .imageLeading
            button.bezelStyle = .regularSquare
            button.isBordered = false
            button.controlSize = .regular
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.focusRingType = .default
            button.refusesFirstResponder = false
            button.toolTip = action.keys
            button.setAccessibilityHelp(action.keys)
            let size = button.intrinsicContentSize
            button.widthAnchor.constraint(equalToConstant: max(size.width + 18, 66)).isActive = true
            button.heightAnchor.constraint(equalToConstant: 32).isActive = true
            return button
        }
        for (index, button) in buttons.enumerated() {
            button.nextKeyView = index + 1 == buttons.count ? self : buttons[index + 1]
        }
        nextKeyView = buttons.first
        let stack = NSStackView(views: buttons)
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 6, bottom: 5, right: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        material.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            stack.topAnchor.constraint(equalTo: material.topAnchor),
            stack.bottomAnchor.constraint(equalTo: material.bottomAnchor)
        ])
        material.frame = toolbarFrame(for: selection, size: stack.fittingSize)
        toolbar = material
        addSubview(material)
        updateAppearance()
        if !reduceMotion {
            material.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                material.animator().alphaValue = 1
            }
        }
    }

    private func toolbarFrame(for selection: CGRect, size: CGSize) -> CGRect {
        let gap: CGFloat = 12
        let workArea = bounds.insetBy(dx: gap, dy: gap)
        let centerX = min(max(selection.midX - size.width / 2, workArea.minX), workArea.maxX - size.width)
        let centerY = min(max(selection.midY - size.height / 2, workArea.minY), workArea.maxY - size.height)
        let candidates = [
            CGPoint(x: centerX, y: selection.maxY + gap),
            CGPoint(x: centerX, y: selection.minY - size.height - gap),
            CGPoint(x: selection.maxX + gap, y: centerY),
            CGPoint(x: selection.minX - size.width - gap, y: centerY)
        ]
        for point in candidates {
            let frame = CGRect(origin: point, size: size)
            if workArea.contains(frame) { return frame }
        }
        return CGRect(x: centerX, y: workArea.maxY - size.height, width: size.width, height: size.height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            toolbar?.layer?.borderColor = NSColor.separatorColor.cgColor
            toolbar?.layer?.backgroundColor = reduceTransparency ? NSColor.windowBackgroundColor.cgColor : nil
            toolbar?.state = reduceTransparency ? .inactive : .active
        }
        needsDisplay = true
    }

    @objc private func chooseAction(_ sender: CaptureButton) {
        onAction?(sender.actionValue)
    }
}

private final class CaptureButton: NSButton {
    var actionValue: CaptureAction = .cancel

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 { performClick(nil) } else { super.keyDown(with: event) }
    }
}
