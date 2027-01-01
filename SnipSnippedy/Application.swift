import AppKit
import ScreenCaptureKit
import ServiceManagement
import SwiftUI

@main
@MainActor
enum SnipSnippedy {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppController()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let preferences = Preferences()
    private let login = LoginItem()
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var capture: CaptureSession?
    private var settingsWindow: NSWindow?
    private var aboutWindow: NSWindow?
    private var editorWindows: [NSWindow] = []
    private var captureTask: Task<Void, Never>?
    private var requestID: UUID?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        let hotKey = HotKey()
        hotKey.onPress = { [weak self] in self?.beginCapture() }
        self.hotKey = hotKey

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "SnipSnippedy")
        item.button?.image?.isTemplate = true
        item.button?.toolTip = "SnipSnippedy"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayChanged),
                                                          name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityChanged),
                                    name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowClosed(_:)),
                                               name: NSWindow.willCloseNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        cancelCapture()
        hotKey?.stop()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func applicationDidBecomeActive(_ notification: Notification) { login.refresh() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        login.refresh()
        menu.removeAllItems()
        let capture = item("Capture Region", #selector(captureFromMenu), symbol: "viewfinder")
        if let shortcut = hotKey?.shortcut {
            capture.toolTip = "Global shortcut: " + shortcut.spokenLabel
            capture.title += "    " + shortcut.label
        }
        menu.addItem(capture)
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ",", symbol: "gearshape"))
        menu.addItem(item("Change Capture Shortcut…", #selector(showSettings), symbol: "keyboard"))
        let launch = item("Launch at Login", #selector(toggleLogin), symbol: "power")
        launch.state = login.enabled ? .on : .off
        menu.addItem(launch)
        menu.addItem(.separator())
        menu.addItem(item("About SnipSnippedy", #selector(showAbout), symbol: "info.circle"))
        menu.addItem(item("Quit SnipSnippedy", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
    }

    private func item(_ title: String, _ selector: Selector, key: String = "", symbol: String? = nil,
                      target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = target ?? self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    private func installMainMenu() {
        let menu = NSMenu()
        let app = NSMenuItem()
        let application = NSMenu()
        application.addItem(item("About SnipSnippedy", #selector(showAbout)))
        application.addItem(.separator())
        application.addItem(item("Settings…", #selector(showSettings), key: ","))
        application.addItem(.separator())
        application.addItem(item("Quit SnipSnippedy", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        app.submenu = application
        menu.addItem(app)
        let edit = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        edit.submenu = editMenu
        menu.addItem(edit)
        NSApp.mainMenu = menu
    }

    @objc private func showAbout() {
        let websiteButton = NSButton(title: "Process Pending website", target: self,
                                     action: #selector(openWebsite))
        websiteButton.isBordered = false
        websiteButton.setAccessibilityLabel("Process Pending website")
        NSApp.activate(ignoringOtherApps: true)
        showAboutWindow(websiteButton: websiteButton)
    }

    @objc private func openWebsite() { SupportLinks.open(SupportLinks.website) }

    @objc private func openBugReport() { SupportLinks.open(SupportLinks.bugReport) }

    @objc private func buyCoffee() {
        if let url = SupportLinks.coffee { SupportLinks.open(url) }
    }

    private func showAboutWindow(websiteButton: NSButton) {
        let coffeeButton = NSButton(title: "Buy me a coffee", target: self, action: #selector(buyCoffee))
        coffeeButton.bezelStyle = .rounded
        coffeeButton.image = NSImage(systemSymbolName: "cup.and.saucer", accessibilityDescription: nil)
        coffeeButton.imagePosition = .imageLeading
        coffeeButton.isEnabled = SupportLinks.coffee != nil
        coffeeButton.setAccessibilityLabel("Buy me a coffee with PayPal")
        let helpButton = NSButton(title: "Report a bug", target: self, action: #selector(openBugReport))
        helpButton.bezelStyle = .rounded
        helpButton.setAccessibilityLabel("Report a bug")
        let developer = NSTextField(labelWithString: "Developed by \(Brand.developer)")
        developer.alignment = .center
        developer.setAccessibilityLabel("Developed by \(Brand.developer)")
        let stack = NSStackView(views: [developer, websiteButton, helpButton, coffeeButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        if aboutWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "About SnipSnippedy"
            window.contentView = stack
            window.center()
            window.isReleasedWhenClosed = false
            aboutWindow = window
        }
        aboutWindow?.contentView = stack
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func captureFromMenu() {
        DispatchQueue.main.async { [weak self] in self?.beginCapture() }
    }

    private func beginCapture() {
        guard requestID == nil, capture == nil, NSApp.modalWindow == nil,
              NSApp.keyWindow?.attachedSheet == nil else { return }
        
        let id = UUID()
        requestID = id
        captureTask = Task { [weak self] in
            guard let self else { return }
            do {
                let sources = try await ScreenCapture.sources()
                guard requestID == id else { return }
                requestID = nil
                captureTask = nil
                try showSelection(sources: sources)
            } catch {
                guard requestID == id || (requestID == nil && !Task.isCancelled) else { return }
                requestID = nil
                captureTask = nil
                showCaptureError(error, title: "Couldn’t start the snip")
            }
        }
    }

    private func showSelection(sources: [CGDirectDisplayID: ScreenSource]) throws {
        let session = try CaptureSession(sources: sources)
        session.onAction = { [weak self] action in self?.handle(action) }
        capture = session
        session.show()
    }

    private func handle(_ action: CaptureAction) {
        guard action != .cancel else { cancelCapture(); return }
        guard requestID == nil, let session = capture, let region = session.region else { return }
        let id = UUID()
        requestID = id
        let windowIDs = session.windowIDs
        captureTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if requestID == id {
                    requestID = nil
                    captureTask = nil
                }
            }
            do {
                let sources = try await ScreenCapture.sources(excluding: windowIDs)
                guard requestID == id else { return }
                guard let source = sources[region.displayID] else { throw SnipError.displayUnavailable }
                session.close()
                capture = nil
                // Let WindowServer composite the scene after the capture controls are removed.
                try await Task.sleep(for: .milliseconds(50))
                let image = try await ScreenCapture.image(source: source, rect: region.rect, points: region.points)
                guard requestID == id else { return }
                switch action {
                case .copy: try ImageExport.copy(image)
                case .save: try await ImageExport.save(image, preferences: preferences)
                case .markup: showEditor(image)
                case .cancel: break
                }
            } catch {
                guard requestID == id else { return }
                session.close()
                capture = nil
                showCaptureError(error, title: "Couldn’t finish the snip")
            }
        }
    }

    private func cancelCapture() {
        requestID = nil
        captureTask?.cancel()
        captureTask = nil
        capture?.close()
        capture = nil
    }

    @objc private func displayChanged() {
        if capture != nil { cancelCapture() }
    }

    @objc private func accessibilityChanged() { capture?.refreshAccessibility() }

    private func showCaptureError(_ error: Error, title: String) {
        let failure = error as NSError
        guard failure.domain == SCStreamErrorDomain, failure.code == SCStreamError.Code.userDeclined.rawValue else {
            showError(error, title: title)
            return
        }

        let alert = NSAlert()
        alert.messageText = "macOS denied screen recording access"
        alert.informativeText = "Enable SnipSnippedy under Screen & System Audio Recording. If it is already listed and access still fails, remove the old entry and add SnipSnippedy from Applications. Then quit and reopen the app."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { openScreenSettings() }
    }

    private func openScreenSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLogin() {
        login.setEnabled(!login.enabled)
        if let message = login.message {
            let alert = NSAlert()
            alert.messageText = message
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        } else if login.needsApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func showSettings() {
        guard let hotKey else { return }
        if settingsWindow == nil {
            let view = SettingsView(preferences: preferences, shortcut: hotKey, login: login,
                                    chooseFolder: { [weak self] in self?.chooseFolder() },
                                    screenSettings: { [weak self] in self?.openScreenSettings() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "SnipSnippedy Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        login.refresh()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func chooseFolder() {
        guard let settingsWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.beginSheetModal(for: settingsWindow) { [weak self] result in
            guard let self, result == .OK, let url = panel.url else { return }
            do { try self.preferences.setFolder(url) }
            catch { self.showError(error, title: "Couldn’t remember the folder", parent: settingsWindow) }
        }
    }

    private func showEditor(_ image: CGImage) {
        let document = MarkupDocument(image: image)
        let window = NSWindow(contentViewController: NSHostingController(rootView:
            MarkupView(document: document, preferences: preferences)))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Markup"
        window.titlebarAppearsTransparent = false
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 660, height: 420)
        let available = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame.size
            ?? CGSize(width: 1200, height: 800)
        window.setContentSize(NSSize(width: max(660, min(980, available.width - 80)),
                                     height: max(420, min(720, available.height - 100))))
        window.center()
        editorWindows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func windowClosed(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        editorWindows.removeAll { $0 === window }
    }

    private func showError(_ error: Error, title: String, parent: NSWindow? = nil) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        if let parent {
            alert.beginSheetModal(for: parent)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

@MainActor
private final class CaptureSession {
    struct Region {
        let displayID: CGDirectDisplayID
        let rect: CGRect
        let points: CGSize
    }

    private struct Surface {
        let panel: OverlayPanel
        let view: OverlayView
        let displayID: CGDirectDisplayID
    }

    private var surfaces: [Surface] = []
    private var active: Int
    var onAction: ((CaptureAction) -> Void)?

    init(sources: [CGDirectDisplayID: ScreenSource]) throws {
        let mouse = NSEvent.mouseLocation
        let displayKey = NSDeviceDescriptionKey("NSScreenNumber")
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[displayKey] as? NSNumber,
                  let source = sources[id.uint32Value] else { continue }
            let panel = OverlayPanel(screen: screen)
            let view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size), pixels: source.pixels)
            panel.contentView = view
            surfaces.append(Surface(panel: panel, view: view, displayID: id.uint32Value))
        }
        guard !surfaces.isEmpty else { throw SnipError.displayUnavailable }
        active = surfaces.firstIndex { $0.panel.frame.contains(mouse) } ?? 0

        for (index, surface) in surfaces.enumerated() {
            surface.view.onBegin = { [weak self] in self?.activate(index) }
            surface.view.onAction = { [weak self] action in self?.onAction?(action) }
        }
        surfaces[active].view.showsGuide = true
        refreshAccessibility()
    }

    var windowIDs: Set<CGWindowID> {
        Set(surfaces.compactMap { surface in CGWindowID(exactly: surface.panel.windowNumber) })
    }

    var region: Region? {
        let surface = surfaces[active]
        guard let rect = surface.view.selection else { return nil }
        return Region(displayID: surface.displayID, rect: rect, points: surface.view.bounds.size)
    }

    func refreshAccessibility() {
        let workspace = NSWorkspace.shared
        for surface in surfaces {
            surface.view.reduceMotion = workspace.accessibilityDisplayShouldReduceMotion
            surface.view.reduceTransparency = workspace.accessibilityDisplayShouldReduceTransparency
        }
    }

    func show() {
        for surface in surfaces { surface.panel.orderFrontRegardless() }
        activate(active)
    }

    private func activate(_ index: Int) {
        if active != index {
            surfaces[active].view.clear()
            surfaces[active].view.showsGuide = false
            active = index
        }
        let surface = surfaces[index]
        surface.panel.makeKey()
        surface.panel.makeFirstResponder(surface.view)
    }

    func close() {
        for surface in surfaces {
            surface.panel.orderOut(nil)
        }
        NSCursor.arrow.set()
    }
}
