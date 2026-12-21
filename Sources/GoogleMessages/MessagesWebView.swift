import AppKit
import WebKit

/// The web view, plus one addition to its right-click menu: in an open chat,
/// "Add to To-Do List" marks (or unmarks) the message you right-clicked.
final class MessagesWebView: WKWebView {
    var onToggleTodo: (() -> Void)?

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        guard let url, url.host == NavigationPolicy.appHost,
              url.path.hasPrefix("/web/conversations/"), !url.path.hasSuffix("/new") else { return }
        let item = NSMenuItem(title: "Add to To-Do List (or Remove)", action: #selector(toggleTodoFromMenu(_:)),
                              keyEquivalent: "")
        item.target = self
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
    }

    @objc private func toggleTodoFromMenu(_ sender: Any?) { onToggleTodo?() }
}
