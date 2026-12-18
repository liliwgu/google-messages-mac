import WebKit

/// Right-click a conversation in the list to get Google's own menu for it
/// (Pin or Unpin, Mark as unread, Archive and so on), the way pressing and
/// holding works on the phone. The chat isn't opened, so it stays unread.
///
/// Runs in the isolated script world. On a right-click it only presses that
/// row's own "more options" button, which Google draws on hover anyway. It
/// reads no message text and sends nothing anywhere. If the row has no such
/// button, the normal right-click menu shows instead.
enum ConversationRightClick {
    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: UnreadFilter.world)
    }

    private static let source = """
    (() => {
      if (window.__gmRightClick) return;
      window.__gmRightClick = true;
      const MENU_BUTTON = 'button[aria-haspopup], button[aria-label*="ption" i], button[aria-label*="more" i]';
      document.addEventListener('contextmenu', (e) => {
        const row = e.target instanceof Element ? e.target.closest('mws-conversation-list-item') : null;
        if (!row) return;
        const button = row.querySelector(MENU_BUTTON);
        if (!button) return;
        e.preventDefault();
        e.stopPropagation();
        button.click();
      }, true);
    })();
    """
}
