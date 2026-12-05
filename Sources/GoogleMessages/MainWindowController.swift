import AppKit
import WebKit

final class MainWindowController: NSWindowController {
    static let messagesURL = URL(string: "https://messages.google.com/web/conversations")!

    /// Google Messages rejects unknown browsers, so present as desktop Safari.
    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    let webView: WKWebView

    init() {
        let config = WKWebViewConfiguration()
        // The default data store persists cookies and local storage on disk,
        // so the QR-code pairing survives app restarts.
        config.websiteDataStore = .default()

        webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.userAgent
        webView.allowsBackForwardNavigationGestures = false

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Messages"
        window.minSize = NSSize(width: 480, height: 400)
        window.contentView = webView
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }

        super.init(window: window)
        webView.load(URLRequest(url: Self.messagesURL))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
