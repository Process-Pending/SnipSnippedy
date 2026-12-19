import AppKit
import CoreImage
import SwiftUI

@MainActor
final class MarkupDocument: ObservableObject {
    private enum Edit {
        case inserted(Mark, Int)
        case removed(Mark, Int)

        var inverse: Edit {
            switch self {
            case .inserted(let mark, let index): .removed(mark, index)
            case .removed(let mark, let index): .inserted(mark, index)
            }
        }
    }

    let image: CGImage
    private lazy var filterContext = CIContext(options: [.cacheIntermediates: false])
    @Published private(set) var marks: [Mark] = []
    @Published var selected: UUID?
    @Published var tool: MarkupTool = .pen
    @Published var color: Color = Color(nsColor: .systemRed)
    @Published var width: Double = 4
    @Published var pendingText: CGPoint?
    @Published var message: String?
    @Published var isError = false
    @Published private var history: [Edit] = []
    @Published private var future: [Edit] = []
    private let historyLimit = 32

    init(image: CGImage) { self.image = image }

    var size: CGSize { CGSize(width: image.width, height: image.height) }
    var canUndo: Bool { !history.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    func makeMark(at point: CGPoint) -> Mark {
        let resolved = NSColor(color).usingColorSpace(.extendedSRGB) ?? NSColor.systemRed
        return Mark(tool: tool, color: resolved.cgColor, width: width, start: point, end: point,
                    points: tool.freehand ? [point] : [])
    }

    func add(_ mark: Mark) {
        var edited = mark
        if mark.tool.redacts {
            guard mark.bounds.width >= 2, mark.bounds.height >= 2 else { return }
            do { edited.patch = try MarkupRenderer.makePatch(mark, base: image, context: filterContext) }
            catch { show(error); return }
        }
        applyNew(.inserted(edited, marks.count))
    }

    func addText(_ content: String) {
        defer { pendingText = nil }
        guard let point = pendingText else { return }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var mark = makeMark(at: point)
        mark.text = text
        add(mark)
    }

    func removeSelection() {
        guard let index = marks.firstIndex(where: { $0.id == selected }) else { return }
        applyNew(.removed(marks[index], index))
    }

    func undo() {
        guard let edit = history.popLast() else { return }
        apply(edit.inverse)
        future.append(edit)
    }

    func redo() {
        guard let edit = future.popLast() else { return }
        apply(edit)
        history.append(edit)
    }

    func show(_ error: Error) {
        isError = true
        message = error.localizedDescription
    }

    private func applyNew(_ edit: Edit) {
        apply(edit)
        history.append(edit)
        if history.count > historyLimit { history.removeFirst() }
        future.removeAll()
        message = nil
    }

    private func apply(_ edit: Edit) {
        switch edit {
        case .inserted(let mark, let index):
            marks.insert(mark, at: index)
            selected = mark.id
        case .removed(_, let index):
            marks.remove(at: index)
            selected = nil
        }
    }
}

struct MarkupView: View {
    @ObservedObject var document: MarkupDocument
    @ObservedObject var preferences: Preferences
    @State private var zoom: Double = 1
    @State private var text = ""
    @State private var exporting = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            GeometryReader { proxy in
                let available = CGSize(width: max(1, proxy.size.width - 36), height: max(1, proxy.size.height - 36))
                let fit = min(1, available.width / document.size.width, available.height / document.size.height)
                let size = CGSize(width: max(1, document.size.width * fit * zoom),
                                  height: max(1, document.size.height * fit * zoom))
                ScrollView([.horizontal, .vertical]) {
                    MarkupCanvas(document: document)
                        .frame(width: size.width, height: size.height)
                        .overlay(Rectangle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1).allowsHitTesting(false))
                        .padding(18)
                        .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                }
                .background(Color(nsColor: .underPageBackgroundColor))
            }
            Divider()
            footer
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: Binding(get: { document.pendingText != nil },
                                    set: { if !$0 { document.pendingText = nil } })) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add Text").font(.headline)
                TextEditor(text: $text)
                    .font(.body)
                    .frame(width: 320, height: 100)
                    .border(Color(nsColor: .separatorColor))
                    .accessibilityLabel("Annotation text")
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { document.pendingText = nil }
                        .keyboardShortcut(.cancelAction)
                    Button("Add") { document.addText(text) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .onAppear { text = "" }
        }
    }

    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { tools; Spacer(minLength: 0); exports }
            VStack(alignment: .leading, spacing: 8) {
                tools
                HStack { Spacer(); exports }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background {
            if reduceTransparency { Color(nsColor: .windowBackgroundColor) }
            else { Rectangle().fill(.bar) }
        }
    }

    private var tools: some View {
        HStack(spacing: 3) {
            ForEach([MarkupTool.select, .pen, .highlighter, .arrow, .line, .rectangle, .ellipse, .text]) { tool in
                Button {
                    document.tool = tool
                } label: {
                    Image(systemName: tool.symbol)
                        .foregroundStyle(document.tool == tool
                                         ? Color(nsColor: Brand.graphite) : Color.primary)
                        .frame(width: 24, height: 24)
                        .background {
                            if document.tool == tool {
                                RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: Brand.lime))
                            }
                        }
                }
                .buttonStyle(.borderless)
                .help(tool.label)
                .accessibilityLabel(tool.label)
                .accessibilityAddTraits(document.tool == tool ? .isSelected : [])
            }
            Divider().frame(height: 18).padding(.horizontal, 3)
            Menu {
                ForEach([MarkupTool.blur, .pixelate, .solid]) { tool in
                    Button { document.tool = tool } label: { Label(tool.label, systemImage: tool.symbol) }
                }
            } label: {
                Label(document.tool.redacts ? document.tool.label : "Redact",
                      systemImage: document.tool.redacts ? document.tool.symbol : "eye.slash")
            }
            .fixedSize()
            .help("Use Solid Redaction for information that must be fully concealed.")
        }
        .fixedSize()
    }

    private var exports: some View {
        HStack(spacing: 7) {
            Button { export(save: false) } label: { Label("Copy", systemImage: "doc.on.doc") }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button { export(save: true) } label: { Label("Save…", systemImage: "square.and.arrow.down") }
                .keyboardShortcut("s")
                .buttonStyle(.borderedProminent)
        }
        .disabled(exporting)
        .fixedSize()
    }

    private var footer: some View {
        HStack(spacing: 9) {
            ColorPicker("Annotation colour", selection: $document.color, supportsOpacity: false)
                .labelsHidden()
                .disabled(!document.tool.hasStroke && document.tool != .text)
            Slider(value: $document.width, in: 1...24, step: 1) { Text("Stroke width or text size") }
                .frame(width: 72)
                .disabled(!document.tool.hasStroke && document.tool != .text)
            Text("\(Int(document.width)) px").monospacedDigit().foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Divider().frame(height: 18)
            Button { document.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .help("Undo").accessibilityLabel("Undo")
                .keyboardShortcut("z").disabled(!document.canUndo)
            Button { document.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .help("Redo").accessibilityLabel("Redo")
                .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!document.canRedo)
            Menu {
                ForEach(Array(document.marks.enumerated()), id: \.element.id) { index, mark in
                    Button {
                        document.tool = .select
                        document.selected = mark.id
                    } label: {
                        Label("\(index + 1). \(mark.tool.label)", systemImage: mark.tool.symbol)
                    }
                }
            } label: { Image(systemName: "list.bullet") }
            .help("Select annotation").accessibilityLabel("Select annotation")
            .disabled(document.marks.isEmpty)
            Button { document.removeSelection() } label: { Image(systemName: "trash") }
                .help("Delete selected annotation").accessibilityLabel("Delete selected annotation")
                .keyboardShortcut(.delete, modifiers: []).disabled(document.selected == nil)

            Spacer(minLength: 8)
            if let message = document.message {
                Text(message).lineLimit(2).foregroundStyle(document.isError ? Color.red : Color.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            } else {
                Text("\(document.image.width) × \(document.image.height) px")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Picker("Zoom", selection: $zoom) {
                Text("Fit").tag(1.0)
                Text("2× Fit").tag(2.0)
                Text("4× Fit").tag(4.0)
            }
            .labelsHidden().frame(width: 76)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func export(save: Bool) {
        guard !exporting else { return }
        exporting = true
        document.message = nil
        let parent = NSApp.keyWindow
        let base = document.image
        let marks = document.marks
        Task { @MainActor in
            defer { exporting = false }
            do {
                let image = try await Task.detached(priority: .userInitiated) {
                    try MarkupRenderer.render(base, marks: marks)
                }.value
                if save {
                    try await ImageExport.save(image, preferences: preferences, parent: parent)
                } else {
                    try ImageExport.copy(image)
                    document.isError = false
                    document.message = "Copied to Clipboard"
                }
            } catch { document.show(error) }
        }
    }
}

private struct MarkupCanvas: NSViewRepresentable {
    @ObservedObject var document: MarkupDocument

    func makeNSView(context: Context) -> CanvasView { CanvasView(document: document) }
    func updateNSView(_ view: CanvasView, context: Context) { view.needsDisplay = true }
}

private final class CanvasView: NSView {
    let document: MarkupDocument
    private var draft: Mark?
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(document: MarkupDocument) {
        self.document = document
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Screenshot canvas")
        setAccessibilityHelp("Choose Select Annotation to select an existing annotation with the keyboard.")
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: CGRect) {
        guard let context = NSGraphicsContext.current?.cgContext, bounds.width > 0, bounds.height > 0 else { return }
        context.saveGState()
        let scale = bounds.width / document.size.width
        context.scaleBy(x: scale, y: bounds.height / document.size.height)
        MarkupRenderer.draw(document.image, marks: document.marks, draft: draft, in: context)
        if draft == nil, document.tool == .select, let mark = document.marks.first(where: { $0.id == document.selected }) {
            let target = mark.bounds.insetBy(dx: -4 / scale, dy: -4 / scale)
            context.setStrokeColor(Brand.lime.cgColor)
            context.setLineWidth(1.5 / scale)
            context.setLineDash(phase: 0, lengths: [4 / scale, 3 / scale])
            context.stroke(target)
        }
        context.restoreGState()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let entry = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .cursorUpdate],
                                   owner: self, userInfo: nil)
        addTrackingArea(entry)
        tracking = entry
    }

    override func cursorUpdate(with event: NSEvent) {
        let cursor: NSCursor = switch document.tool {
        case .select: .arrow
        case .text: .iBeam
        default: .crosshair
        }
        cursor.set()
    }

    private func imagePoint(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        let size = document.size
        return CGPoint(x: min(size.width, max(0, local.x * size.width / max(bounds.width, 1))),
                       y: min(size.height, max(0, local.y * size.height / max(bounds.height, 1))))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = imagePoint(event)
        switch document.tool {
        case .select:
            let tolerance = 6 * document.size.width / max(bounds.width, 1)
            let redactions = document.marks.reversed().filter { $0.tool.redacts }
            let vectors = document.marks.reversed().filter { !$0.tool.redacts }
            document.selected = (redactions + vectors).first { $0.hit(point, tolerance: tolerance) }?.id
        case .text:
            document.pendingText = point
        default:
            draft = document.makeMark(at: point)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard var mark = draft else { return }
        let point = imagePoint(event)
        mark.end = point
        if mark.tool.freehand, let last = mark.points.last, hypot(point.x - last.x, point.y - last.y) >= 0.8 {
            mark.points.append(point)
        }
        draft = mark
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard var mark = draft else { return }
        draft = nil
        mark.end = imagePoint(event)
        if mark.tool.freehand {
            mark.points.append(mark.end)
            document.add(mark)
        } else if hypot(mark.end.x - mark.start.x, mark.end.y - mark.start.y) >= 2 {
            document.add(mark)
        }
        needsDisplay = true
    }

    override func cancelOperation(_ sender: Any?) {
        draft = nil
        document.selected = nil
        needsDisplay = true
    }
}
