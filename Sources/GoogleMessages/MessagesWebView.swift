import AppKit
import WebKit

/// The web view, plus two additions to its right-click menu in an open chat, for
/// the message you right-clicked: "React with Emoji" opens Google's reaction
/// picker, and "Add to To-Do List" marks (or unmarks) it.
final class MessagesWebView: WKWebView {
    var onToggleTodo: (() -> Void)?
    var onReact: (() -> Void)?

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        guard let url, url.host == NavigationPolicy.appHost,
              url.path.hasPrefix("/web/conversations/"), !url.path.hasSuffix("/new") else { return }
        let item = NSMenuItem(title: "Add to To-Do List (or Remove)", action: #selector(toggleTodoFromMenu(_:)),
                              keyEquivalent: "")
        item.target = self
        let react = NSMenuItem(title: "React with Emoji\u{2026}", action: #selector(reactFromMenu(_:)), keyEquivalent: "")
        react.target = self
        menu.insertItem(react, at: 0)
        menu.insertItem(item, at: 1)
        menu.insertItem(.separator(), at: 2)
    }

    @objc private func toggleTodoFromMenu(_ sender: Any?) { onToggleTodo?() }
    @objc private func reactFromMenu(_ sender: Any?) { onReact?() }
}
