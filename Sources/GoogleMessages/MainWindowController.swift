import AppKit
import WebKit

final class MainWindowController: NSWindowController, WKNavigationDelegate, WKUIDelegate {
    static let messagesURL = URL(string: "https://messages.google.com/web/conversations")!

    /// Google Messages rejects unknown browsers, so present as desktop Safari.
    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    let webView: MessagesWebView
    let notifications = NotificationBridge()
    private let todoBridge = TodoBridge()
    private let filterControl = NSSegmentedControl(labels: ["All", "Unread"], trackingMode: .selectOne,
                                                   target: nil, action: nil)
    private var titleObservation: NSKeyValueObservation?

    init() {
        let config = WKWebViewConfiguration()
        // The default data store persists cookies and local storage on disk
        // (inside the app's sandbox container), so pairing survives restarts.
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.userContentController.addUserScript(NotificationBridge.userScript)
        config.userContentController.addUserScript(UnreadFilter.userScript)
        config.userContentController.addUserScript(PeekPreview.userScript)
        config.userContentController.addUserScript(InlineMedia.userScript)
        config.userContentController.addUserScript(TodoMarks.userScript)
        config.userContentController.addUserScript(ConversationRightClick.userScript)
        config.userContentController.addUserScript(KeepUnread.userScript)
        config.userContentController.add(notifications, name: NotificationBridge.handlerName)
        // Only the hidden script world can reach the to-do bridge; the page can't.
        config.userContentController.addScriptMessageHandler(todoBridge, contentWorld: UnreadFilter.world,
                                                             name: TodoMarks.handlerName)

        webView = MessagesWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.userAgent
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        if #available(macOS 13.3, *) { webView.isInspectable = false }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Messages"
        window.minSize = NSSize(width: 480, height: 400)
        window.isReleasedWhenClosed = false  // closing only hides it
        window.contentView = webView
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }

        super.init(window: window)

        // "All | Unread" switch in the title bar.
        filterControl.target = self
        filterControl.action = #selector(filterControlChanged(_:))
        filterControl.selectedSegment = UnreadFilter.isOn ? 1 : 0
        filterControl.controlSize = .small
        filterControl.toolTip = "Show unread conversations only (Shift-Cmd-U)"
        let accessory = NSTitlebarAccessoryViewController()
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 28))
        filterControl.frame = NSRect(x: 0, y: 4, width: 128, height: 20)
        holder.addSubview(filterControl)
        accessory.view = holder
        accessory.layoutAttribute = .trailing
        window.addTitlebarAccessoryViewController(accessory)

        webView.navigationDelegate = self
        webView.uiDelegate = self

        notifications.onActivate = { [weak self] id, title in self?.openFromNotification(id: id, title: title) }
        notifications.requestAuthorization()

        titleObservation = webView.observe(\.title, options: [.new]) { _, change in
            DockBadge.update(fromTitle: (change.newValue ?? nil) ?? "")
        }

        let savedZoom = UserDefaults.standard.double(forKey: "pageZoom")
        if savedZoom > 0 { webView.pageZoom = savedZoom }

        webView.onToggleTodo = { [weak self] in self?.toggleTodo(at: "context") }

        NotificationCenter.default.addObserver(forName: TodoStore.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            TodoMarks.refresh(self.webView)
        }

        webView.load(URLRequest(url: Self.messagesURL))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func bringToFront() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// A notification was clicked: bring the window forward and open its chat.
    /// First the click goes to the page's own notification, so Google opens
    /// the chat itself. If the page had no click handler, the chat whose name
    /// matches the notification's title is opened from the list instead.
    func openFromNotification(id: String, title: String) {
        bringToFront()
        guard !id.isEmpty else { return }
        webView.callAsyncJavaScript("return window.__gmNotifyClicked ? window.__gmNotifyClicked(id) : false;",
                                    arguments: ["id": id], in: nil, in: .page) { [weak self] result in
            let handled = ((try? result.get()) as? Bool) ?? false
            guard !handled, !title.isEmpty, let self else { return }
            self.webView.callAsyncJavaScript(Self.openChatByNameScript, arguments: ["name": title],
                                             in: nil, in: UnreadFilter.world) { _ in }
        }
    }

    /// Opens the conversation in the list whose name is exactly `name`.
    private static let openChatByNameScript = """
    const want = name.trim().toLowerCase();
    for (const row of document.querySelectorAll('mws-conversation-list-item')) {
      const el = row.querySelector('[data-e2e-conversation-name], .name, h3, h2');
      if (el && el.textContent.trim().toLowerCase() === want) {
        (row.querySelector('a[href*="/web/conversations/"]') || row).click();
        return true;
      }
    }
    return false;
    """

    func newConversation() {
        bringToFront()
        webView.load(URLRequest(url: URL(string: "https://messages.google.com/web/conversations/new")!))
    }

    func setUnreadOnly(_ on: Bool) {
        UnreadFilter.isOn = on
        filterControl.selectedSegment = on ? 1 : 0
        UnreadFilter.apply(to: webView)
    }

    func setPeekOnHover(_ on: Bool) {
        PeekPreview.isOn = on
        PeekPreview.apply(to: webView)
    }

    func setInlineMedia(_ on: Bool) {
        InlineMedia.isOn = on
        InlineMedia.apply(to: webView)
    }

    func markCurrentConversationUnread() {
        ConversationMenu.run(.markUnread, in: webView) { [weak self] outcome in
            ConversationMenu.explainFailure(outcome, for: .markUnread, in: self?.window)
        }
    }

    /// Pins or unpins the open conversation with Google's own Pin, so it
    /// matches the pins on your phone.
    func togglePinCurrentConversation() {
        ConversationMenu.run(.togglePin, in: webView) { [weak self] outcome in
            ConversationMenu.explainFailure(outcome, for: .togglePin, in: self?.window)
        }
    }

    /// Adds or removes a message from the To-Do list: the one right-clicked
    /// ("context") or the one under the pointer ("hover", for Cmd-T).
    func toggleTodo(at source: String) {
        TodoMarks.toggle(at: source, in: webView) { [weak self] outcome in
            guard let window = self?.window else { return }
            let alert = NSAlert()
            switch outcome {
            case "added", "removed": return
            case "no-conversation":
                alert.messageText = "Open a conversation first"
                alert.informativeText = "Then point at a message and press Cmd-T, or right-click it."
            case "no-message":
                alert.messageText = "Point at a message first"
                alert.informativeText = "Rest the pointer on the message you want, then press Cmd-T. "
                    + "You can also right-click the message and choose Add to To-Do List."
            default:
                alert.messageText = "Couldn't add the message"
                alert.informativeText = "Try reloading the page (Cmd-R), then try again."
            }
            alert.beginSheetModal(for: window)
        }
    }

    /// Opens the to-do's chat and scrolls to the message.
    func reveal(_ item: TodoItem) {
        bringToFront()
        TodoMarks.reveal(item, in: webView) { [weak self] found in
            guard !found, let window = self?.window else { return }
            let alert = NSAlert()
            alert.messageText = "Opened the chat, but couldn't find the message"
            alert.informativeText = "Google only loads recent messages at first. Scroll up in the chat to find it:\n\n"
                + "\(item.sender): \(item.text.prefix(200))"
            alert.beginSheetModal(for: window)
        }
    }

    @objc private func filterControlChanged(_ sender: NSSegmentedControl) {
        setUnreadOnly(sender.selectedSegment == 1)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        UnreadFilter.apply(to: webView)
        PeekPreview.apply(to: webView)
        InlineMedia.apply(to: webView)
    }

    func setZoom(_ zoom: CGFloat) {
        let clamped = min(max(zoom, 0.5), 2.0)
        webView.pageZoom = clamped
        UserDefaults.standard.set(Double(clamped), forKey: "pageZoom")
    }

    /// Throws away WebKit's cached copies of Google's page files (scripts,
    /// stylesheets, emoji images) and the service worker that serves them, then
    /// reloads. A stale cached file can make the page draw the wrong emoji.
    /// Cookies, local storage and IndexedDB are left alone, so the phone pairing
    /// and sign-in survive.
    func clearCacheAndReload() {
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeServiceWorkerRegistrations,
        ]
        webView.configuration.websiteDataStore.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            self?.webView.reloadFromOrigin()
        }
    }

    // MARK: - Navigation (security boundary)

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let isMainFrame = action.targetFrame?.isMainFrame ?? true
        switch NavigationPolicy.decide(url: url, isMainFrame: isMainFrame) {
        case .allow:
            decisionHandler(.allow)
        case .openExternally:
            // Only hand off links the user clicked, never page-initiated redirects.
            if action.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        case .block:
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // Downloads are not supported; never let the page write files.
        decisionHandler(response.canShowMIMEType ? .allow : .cancel)
    }

    // Links with target=_blank: open in the default browser instead of a new web view.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, let scheme = url.scheme?.lowercased(),
           NavigationPolicy.isExternalScheme(scheme) {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    // Camera and microphone are never granted.
    @available(macOS 12.0, *)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    // Attaching a photo: the user picks the file themselves in a standard Mac dialog.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard frame.securityOrigin.host == NavigationPolicy.appHost else { return completionHandler(nil) }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        guard let window else { return completionHandler(nil) }
        panel.beginSheetModal(for: window) { result in
            completionHandler(result == .OK ? panel.urls : nil)
        }
    }

    // If WebKit's content process crashes, reload rather than show a blank window.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.load(URLRequest(url: Self.messagesURL))
    }
}
