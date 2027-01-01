import AppKit

@MainActor
enum SupportLinks {
    static let website = URL(string: "https://processpending.co.uk/")!
    static let bugReport = URL(string: "https://processpending.co.uk/report-bug/")!

    static var coffee: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CoffeePayPalURL") as? String,
              let url = URL(string: value), url.scheme == "https",
              let host = url.host?.lowercased(),
              ["paypal.me", "www.paypal.com", "paypal.com"].contains(host),
              !url.path.isEmpty, url.path != "/" else { return nil }
        return url
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}
