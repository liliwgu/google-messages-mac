import AppKit
import WebKit

/// Cmd-U: marks the open conversation as unread again, by clicking Google's
/// own "Mark as unread" menu option, the same as doing it by hand. Then it goes
/// back to the conversation list, so the open chat doesn't mark itself read
/// again straight away.
///
/// Runs only when you press the shortcut, in the isolated script world the page
/// can't see. It only opens a menu and clicks one item; it reads no message
/// text and sends nothing anywhere.
enum MarkUnread {
    enum Outcome: String {
        case ok, noConversation = "no-conversation", noOption = "no-option"
    }

    static func run(in webView: WKWebView, completion: @escaping (Outcome) -> Void) {
        webView.callAsyncJavaScript(source, arguments: [:], in: nil, in: UnreadFilter.world) { result in
            let raw = (try? result.get()) as? String
            completion(raw.flatMap(Outcome.init(rawValue:)) ?? .noOption)
        }
    }

    private static let source = """
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
    if (!/\\/web\\/conversations\\/[^/]+/.test(location.pathname) || /\\/new$/.test(location.pathname)) {
      return 'no-conversation';
    }
    const findOption = () => [...document.querySelectorAll('[role="menuitem"], .mat-mdc-menu-item, .mat-menu-item')]
      .find((el) => /mark\\s+as\\s+unread/i.test(el.textContent || ''));
    const closeMenu = async () => {
      const backdrop = document.querySelector('.cdk-overlay-backdrop');
      if (backdrop) backdrop.click();
      document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true }));
      await sleep(80);
    };

    // Menus that may hold "Mark as unread": the open conversation's row in the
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
          option.click();
          await sleep(150);
          // Leave the chat so it isn't marked read again while it's open.
          history.pushState(null, '', '/web/conversations');
          window.dispatchEvent(new PopStateEvent('popstate', { state: null }));
          return 'ok';
        }
      }
      await closeMenu();
    }
    return 'no-option';
    """

    static func explainFailure(_ outcome: Outcome, in window: NSWindow?) {
        let alert = NSAlert()
        switch outcome {
        case .ok: return
        case .noConversation:
            alert.messageText = "No conversation is open"
            alert.informativeText = "Open a conversation first, then press Cmd-U to mark it unread."
        case .noOption:
            alert.messageText = "Couldn't find \u{201C}Mark as unread\u{201D}"
            alert.informativeText = "Google's page didn't offer the option for this conversation. "
                + "Google may have changed the page; you can still use the conversation's menu by hand."
        }
        if let window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}
