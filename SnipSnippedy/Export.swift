import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageFormat: String, CaseIterable, Identifiable {
    case png, jpeg, heic

    var id: Self { self }
    var title: String { rawValue.uppercased() }
    var type: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        }
    }

    var fileExtension: String { type.preferredFilenameExtension ?? rawValue }
}

@MainActor
final class Preferences: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var format: ImageFormat {
        didSet { defaults.set(format.rawValue, forKey: "imageFormat") }
    }
    @Published private(set) var folderName: String?
    private let bookmarkKey = "saveFolder"

    init() {
        format = ImageFormat(rawValue: defaults.string(forKey: "imageFormat") ?? "") ?? .png
        folderName = folder()?.lastPathComponent
    }

    func folder() -> URL? {
        guard let data = defaults.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, url.startAccessingSecurityScopedResource() {
            defer { url.stopAccessingSecurityScopedResource() }
            try? setFolder(url)
        }
        return url
    }

    func setFolder(_ url: URL) throws {
        let bookmark = try url.bookmarkData(options: .withSecurityScope,
                                            includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(bookmark, forKey: bookmarkKey)
        folderName = url.lastPathComponent
    }

    func resetFolder() {
        defaults.removeObject(forKey: bookmarkKey)
        folderName = nil
    }
}

enum ImageEncoding {
    static func encode(_ image: CGImage, format: ImageFormat) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil)
        else { throw SnipError.exportFailed }
        let properties: CFDictionary? = format == .png ? nil :
            [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { throw SnipError.exportFailed }
        return data as Data
    }

    static func filename(date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss.SSS"
        return "Snip " + formatter.string(from: date)
    }
}

@MainActor
enum ImageExport {
    static func copy(_ image: CGImage, to pasteboard: NSPasteboard = .general) throws {
        let data = try ImageEncoding.encode(image, format: .png)
        let item = NSPasteboardItem()
        item.setData(data, forType: .png)
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { throw SnipError.clipboardFailed }
    }

    static func save(_ image: CGImage, preferences: Preferences, parent: NSWindow? = nil) async throws {
        let panel = NSSavePanel()
        panel.title = "Save Snip"
        panel.nameFieldStringValue = ImageEncoding.filename()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 122, height: 26), pullsDown: false)
        popup.addItems(withTitles: ImageFormat.allCases.map(\.title))
        popup.selectItem(withTitle: preferences.format.title)
        popup.setAccessibilityLabel("Image format")

        let selection = SaveFormatSelection(panel: panel, popup: popup)
        popup.target = selection
        popup.action = #selector(SaveFormatSelection.changed)
        selection.changed()

        let stack = NSStackView(views: [NSTextField(labelWithString: "Format"), popup])
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        stack.setFrameSize(stack.fittingSize)
        panel.accessoryView = stack

        let folder = preferences.folder()
        let scoped = folder?.startAccessingSecurityScopedResource() == true
        defer { if scoped { folder?.stopAccessingSecurityScopedResource() } }
        if scoped { panel.directoryURL = folder }

        let answer: NSApplication.ModalResponse = await withCheckedContinuation { continuation in
            if let parent {
                panel.beginSheetModal(for: parent) { continuation.resume(returning: $0) }
            } else {
                NSApp.activate(ignoringOtherApps: true)
                panel.begin { continuation.resume(returning: $0) }
            }
        }
        guard answer == .OK, let url = panel.url else { return }
        let format = selection.format
        try await Task.detached(priority: .userInitiated) {
            try ImageEncoding.encode(image, format: format).write(to: url, options: .atomic)
        }.value
    }
}

@MainActor
private final class SaveFormatSelection: NSObject {
    weak var panel: NSSavePanel?
    let popup: NSPopUpButton

    init(panel: NSSavePanel, popup: NSPopUpButton) {
        self.panel = panel
        self.popup = popup
    }

    var format: ImageFormat { ImageFormat.allCases[popup.indexOfSelectedItem] }

    @objc func changed() {
        guard let panel else { return }
        let oldName = panel.nameFieldStringValue
        let extensionIsFormat = ImageFormat.allCases.contains {
            ($0.type.tags[.filenameExtension] ?? []).contains(URL(fileURLWithPath: oldName).pathExtension.lowercased())
        }
        let name = extensionIsFormat ? (oldName as NSString).deletingPathExtension : oldName
        panel.allowedContentTypes = [format.type]
        panel.nameFieldStringValue = name
    }
}
