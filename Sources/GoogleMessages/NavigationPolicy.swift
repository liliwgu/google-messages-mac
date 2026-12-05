import Foundation

/// Decides which URLs may load inside the app. Everything else opens in the
/// user's default browser (http/https only) or is blocked.
enum NavigationPolicy {
    /// The only site the main window may show.
    static let appHost = "messages.google.com"

    /// Hosts the main window may visit for Google account pairing.
    private static let mainFrameHosts: Set<String> = [
        appHost,
        "accounts.google.com",
    ]

    /// Registrable domains embedded frames may come from (Google-owned only).
    private static let subframeDomains = [
        "google.com", "gstatic.com", "googleusercontent.com", "googleapis.com",
    ]

    enum Decision { case allow, openExternally, block }

    static func decide(url: URL, isMainFrame: Bool) -> Decision {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "blob" || scheme == "data" {
            // Internal page plumbing; never top-level navigations to these.
            return isMainFrame && scheme != "about" ? .block : .allow
        }
        guard scheme == "https", let host = url.host?.lowercased() else {
            return isExternalScheme(scheme) ? .openExternally : .block
        }
        if isMainFrame {
            return mainFrameHosts.contains(host) ? .allow : .openExternally
        }
        return isGoogleOwned(host) ? .allow : .block
    }

    /// Whether a link may be handed to the default browser.
    static func isExternalScheme(_ scheme: String) -> Bool {
        scheme == "https" || scheme == "http" || scheme == "mailto" || scheme == "tel"
    }

    static func isGoogleOwned(_ host: String) -> Bool {
        subframeDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
