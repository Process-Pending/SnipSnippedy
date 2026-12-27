import AppKit

@MainActor
enum SupportLinks {
    static let website = URL(string: "https://processpending.co.uk/")!
    static let bugReport = URL(string: "https://processpending.co.uk/report-bug/")!

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}
