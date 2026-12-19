import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var needsApproval = false
    @Published private(set) var message: String?

    init() { refresh() }

    func refresh() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func setEnabled(_ value: Bool) {
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            message = nil
        } catch {
            message = "macOS could not update Launch at Login. Check System Settings."
        }
        refresh()
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var shortcut: HotKey
    @ObservedObject var login: LoginItem
    var chooseFolder: () -> Void
    var screenSettings: () -> Void

    var body: some View {
        Form {
            Section("Capture") {
                LabeledContent("Global shortcut") {
                    HStack(spacing: 8) {
                        ShortcutControl(model: shortcut).frame(width: 130, height: 24)
                        Button("Reset") { shortcut.apply(.standard) }
                    }
                }
                Text("Use Command, Option or Control with another key.")
                    .font(.caption).foregroundStyle(.secondary)
                if let message = shortcut.message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                }
                LabeledContent("Screen recording") {
                    Button("Open System Settings", action: screenSettings)
                }
            }

            Section("Export") {
                Picker("Default format", selection: $preferences.format) {
                    ForEach(ImageFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                LabeledContent("Default folder") {
                    HStack {
                        Text(preferences.folderName ?? "Last used").foregroundStyle(.secondary)
                        Button("Choose…", action: chooseFolder)
                        if preferences.folderName != nil {
                            Button("Reset") { preferences.resetFolder() }
                        }
                    }
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(get: { login.enabled }, set: login.setEnabled))
                if login.needsApproval {
                    Button("Allow in Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let message = login.message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}
