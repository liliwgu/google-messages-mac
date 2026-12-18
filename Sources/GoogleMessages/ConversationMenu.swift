import AppKit
import WebKit

/// Actions that click an option in Google's own conversation menu, the same as
/// doing it by hand, so the change is made by Google and syncs with your phone:
///
/// - Cmd-U, Mark as Unread: clicks "Mark as unread", then goes back to the
///   conversation list so the open chat doesn't mark itself read again.
/// - Cmd-P, Pin or Unpin: clicks "Pin" or "Unpin". Pinned conversations are
///   kept by Google, so they match the pins on your phone.
///
/// Runs only when you press the shortcut, in the isolated script world the page
/// can't see. It only opens a menu and clicks one item; it reads no message
/// text and sends nothing anywhere.
enum ConversationMenu {
    enum Action {
        case markUnread, togglePin

        /// Regular expression matched against the menu item's text. Word
        /// boundaries keep icon names such as "push_pin" from matching.
        var pattern: String {
            switch self {
            case .markUnread: return "mark\\s+as\\s+unread"
            case .togglePin: return "\\b(un)?pin\\b"
            }
        }
        var leavesChat: Bool { self == .markUnread }
    }

    enum Outcome: Equatable {
        case ok(String), noConversation, noOption
    }

    static func run(_ action: Action, in webView: WKWebView, completion: @escaping (Outcome) -> Void) {
        let args: [String: Any] = ["pattern": action.pattern, "leave": action.leavesChat]
        webView.callAsyncJavaScript(source, arguments: args, in: nil, in: UnreadFilter.world) { result in
            let raw = ((try? result.get()) as? String) ?? "no-option"
            switch raw {
            case "no-conversation": completion(.noConversation)
            case "no-option": completion(.noOption)
            default: completion(.ok(raw.hasPrefix("ok:") ? String(raw.dropFirst(3)) : raw))
            }
        }
    }

    private static let source = """
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
    const wanted = new RegExp(pattern, 'i');
    if (!/\\/web\\/conversations\\/[^/]+/.test(location.pathname) || /\\/new$/.test(location.pathname)) {
      return 'no-conversation';
    }
    const findOption = () => [...document.querySelectorAll('[role="menuitem"], .mat-mdc-menu-item, .mat-menu-item')]
      .find((el) => wanted.test(el.textContent || ''));
    const closeMenu = async () => {
      const backdrop = document.querySelector('.cdk-overlay-backdrop');
      if (backdrop) backdrop.click();
      document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true }));
      await sleep(80);
    };

    // Menus that may hold the option: the open conversation's row in the
    // list, then the conversation's own header. Several selectors, because
    // Google can change its markup.
    const MENU_BUTTON = 'button[aria-haspopup], button[aria-label*="ption" i], button[aria-label*="more" i]';
    const openers = [];
    const row = [...document.querySelectorAll('mws-conversation-list-item')]
      .find((item) => item.querySelector('[aria-selected="true"], .selected') || item.classList.contains('selected'));
    if (row) openers.push(...row.querySelectorAll(MENU_BUTTON));
    const header = document.querySelector('mws-conversation-header, mws-conversation-container header, [data-e2e-conversation-header]');
    if (header) openers.push(...header.querySelectorAll(MENU_BUTTON));

    for (const button of openers) {
      button.click();
      for (let i = 0; i < 12; i++) {
        await sleep(50);
        const option = findOption();
        if (option) {
          const label = (option.textContent || '').match(wanted)[0].toLowerCase().replace(/\\s+/g, ' ');
          option.click();
          await sleep(150);
          if (leave) {
            // Leave the chat so it isn't marked read again while it's open.
            history.pushState(null, '', '/web/conversations');
            window.dispatchEvent(new PopStateEvent('popstate', { state: null }));
          }
          return 'ok:' + label;
        }
      }
      await closeMenu();
    }
    return 'no-option';
    """

    static func explainFailure(_ outcome: Outcome, for action: Action, in window: NSWindow?) {
        let alert = NSAlert()
        let (shortcut, option) = action == .markUnread
            ? ("Cmd-U", "\u{201C}Mark as unread\u{201D}")
            : ("Cmd-P", "\u{201C}Pin\u{201D}")
        switch outcome {
        case .ok: return
        case .noConversation:
            alert.messageText = "No conversation is open"
            alert.informativeText = "Open a conversation first, then press \(shortcut)."
        case .noOption:
            alert.messageText = "Couldn't find \(option)"
            alert.informativeText = "Google's page didn't offer the option for this conversation. "
                + (action == .togglePin
                    ? "Google may not offer pinning on the web for your account yet. You can pin on your phone and it will show here. "
                    : "")
                + "Google may also have changed the page; you can still use the conversation's menu by hand."
        }
        if let window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}
