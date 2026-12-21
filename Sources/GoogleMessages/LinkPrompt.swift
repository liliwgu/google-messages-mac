import AppKit

/// Asks before a link from a message opens in your browser, showing the real
/// website and any scam signs LinkSafety found.
///
/// You can choose to always open a website's links without asking. That
/// never applies to a link with scam signs: those always ask.
enum LinkPrompt {
    private static let trustedKey = "trustedLinkSites"

    static var trustedSites: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: trustedKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: trustedKey) }
    }

    /// Opens the link in the default browser after checking it, asking first
    /// unless it's a trusted website with no scam signs.
    static func open(_ url: URL, from window: NSWindow?) {
        let scheme = url.scheme?.lowercased() ?? ""
        // Email and phone links open Mail or FaceTime, which ask before doing anything.
        guard scheme == "http" || scheme == "https" else {
            NSWorkspace.shared.open(url)
            return
        }

        let report = LinkSafety.check(url)
        if !report.isSuspicious, trustedSites.contains(report.site) {
            NSWorkspace.shared.open(url)
            return
        }

        let alert = NSAlert()
        let address = String(url.absoluteString.prefix(400))
        if report.isSuspicious {
            alert.alertStyle = .critical
            alert.messageText = "This link may be a scam"
            alert.informativeText = report.warnings.map { "\u{2022} " + $0 }.joined(separator: "\n")
                + "\n\nWebsite: \(report.site)\n\(address)\n\n"
                + "Real companies don't text you links to pay, sign in or fix a delivery. "
                + "If you're not sure, go to the company's website yourself instead."
            alert.addButton(withTitle: "Don't Open")
            alert.addButton(withTitle: "Copy Link")
            alert.addButton(withTitle: "Open Anyway")
        } else {
            alert.messageText = "Open \(report.site)?"
            alert.informativeText = "\(address)\n\n"
                + "No common scam signs found. Only open it if you were expecting it."
            alert.addButton(withTitle: "Open")
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Copy Link")
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Always open \(report.site) links without asking"
        }

        let handle: (NSApplication.ModalResponse) -> Void = { response in
            let button = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            let open = report.isSuspicious ? button == 2 : button == 0
            let copy = report.isSuspicious ? button == 1 : button == 2
            if copy {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
            if open {
                if alert.suppressionButton?.state == .on { trustedSites.insert(report.site) }
                NSWorkspace.shared.open(url)
            }
        }
        if let window, window.isVisible { alert.beginSheetModal(for: window, completionHandler: handle) }
        else { handle(alert.runModal()) }
    }
}
