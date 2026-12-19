import AppKit
import Carbon.HIToolbox
import SwiftUI

struct Shortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let key: String

    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(cmdKey | shiftKey), key: "S")

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) else { return nil }
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "Return", kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete",
            kVK_Tab: "Tab", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"
        ]
        let name = special[Int(event.keyCode)] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        guard !name.isEmpty, !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !name.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) })
        else { return nil }
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers, key: name)
    }

    var label: String {
        let flags: [(Int, String)] = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return flags.compactMap { modifiers & UInt32($0.0) == 0 ? nil : $0.1 }.joined() + key
    }

    var spokenLabel: String {
        let flags: [(Int, String)] = [(controlKey, "Control"), (optionKey, "Option"),
                                      (shiftKey, "Shift"), (cmdKey, "Command")]
        return (flags.compactMap { modifiers & UInt32($0.0) == 0 ? nil : $0.1 } + [key]).joined(separator: " ")
    }
}

@MainActor
final class HotKey: ObservableObject {
    @Published private(set) var shortcut: Shortcut
    @Published private(set) var message: String?
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var identity: UInt32 = 0
    private static let signature: OSType = 0x534E4950
    var onPress: (() -> Void)?
    var isRecording = false

    init() {
        let saved = UserDefaults.standard.data(forKey: "captureShortcut")
        shortcut = saved.flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, reference in
            guard let event, let reference else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == 0x534E4950 else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<HotKey>.fromOpaque(reference).takeUnretainedValue()
            let id = key.id
            DispatchQueue.main.async { [weak manager] in manager?.handlePress(id) }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status == noErr {
            apply(shortcut)
        } else {
            message = "macOS could not start global shortcut handling (\(status))."
        }
    }

    func apply(_ value: Shortcut) {
        guard handler != nil else { return }
        if value.keyCode == shortcut.keyCode, value.modifiers == shortcut.modifiers, registration != nil {
            message = nil
            return
        }
        let next = identity &+ 1
        var candidate: EventHotKeyRef?
        let result = RegisterEventHotKey(value.keyCode, value.modifiers,
                                         EventHotKeyID(signature: Self.signature, id: next),
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &candidate)
        guard result == noErr, let candidate else {
            message = result == eventHotKeyExistsErr
                ? "\(value.label) is already in use. Choose a different shortcut."
                : "macOS could not register \(value.label) (\(result)). Choose a different shortcut."
            return
        }

        if let registration { UnregisterEventHotKey(registration) }
        registration = candidate
        identity = next
        shortcut = value
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "captureShortcut")
        message = nil
    }

    func stop() {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        registration = nil
        handler = nil
    }

    private func handlePress(_ id: UInt32) {
        guard id == identity, !isRecording else { return }
        onPress?()
    }
}

struct ShortcutControl: NSViewRepresentable {
    @ObservedObject var model: HotKey

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton()
        button.bezelStyle = .rounded
        button.target = button
        button.action = #selector(RecorderButton.beginRecording)
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.model = model
        button.updateTitle()
    }
}

@MainActor
final class RecorderButton: NSButton {
    weak var model: HotKey?
    private var recording = false
    override var acceptsFirstResponder: Bool { true }

    func updateTitle() {
        title = recording ? "Press shortcut…" : model?.shortcut.label ?? ""
        setAccessibilityLabel(recording ? "Recording shortcut. Press Escape to cancel." :
            "Change global shortcut, currently " + (model?.shortcut.spokenLabel ?? "unassigned"))
    }

    @objc func beginRecording() {
        window?.makeFirstResponder(self)
        recording = true
        model?.isRecording = true
        updateTitle()
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == UInt16(kVK_Escape) {
            stopRecording()
        } else if let shortcut = Shortcut(event: event) {
            model?.apply(shortcut)
            stopRecording()
        } else {
            NSSound.beep()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        if let newWindow {
            NotificationCenter.default.addObserver(self, selector: #selector(windowResignedKey),
                                                   name: NSWindow.didResignKeyNotification, object: newWindow)
        } else {
            stopRecording()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func windowResignedKey() { stopRecording() }

    private func stopRecording() {
        recording = false
        model?.isRecording = false
        updateTitle()
    }
}
