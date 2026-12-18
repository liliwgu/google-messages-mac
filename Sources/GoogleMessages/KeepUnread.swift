import WebKit

/// Keeps a conversation unread after you mark it unread while it's open.
///
/// Google's page marks the open conversation as read as long as it's on
/// screen, so choosing "Mark as unread" for the chat you're reading undoes
/// itself straight away. This script notices any click on Google's own
/// "Mark as unread" option (from the conversation's menu, its row in the list,
/// or Cmd-U) and, when that option was for the open conversation, closes the
/// conversation right after, so nothing marks it read again.
///
/// Runs in the same isolated script world as the unread filter. It only listens
/// for clicks and changes the page's address; it reads no message text and
/// sends nothing anywhere.
enum KeepUnread {
    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: UnreadFilter.world)
    }

    private static let source = """
    (() => {
      if (window.__gmKeepUnread) return;
      const ITEM = 'mws-conversation-list-item';
      const OPTION = '[role="menuitem"], .mat-mdc-menu-item, .mat-menu-item';

      const openId = () => {
        const m = location.pathname.match(/\\/web\\/conversations\\/([^/?#]+)/);
        return m && m[1] !== 'new' ? m[1] : null;
      };
      const isSelected = (row) =>
        !!row.querySelector('[aria-selected="true"], .selected') || row.classList.contains('selected');
      // Is this list row the conversation that's open right now?
      const rowIsOpen = (row) => {
        const id = openId();
        const link = row.querySelector('a[href*="/web/conversations/"]');
        if (id && link) return (link.getAttribute('href') || '').includes('/conversations/' + id);
        return isSelected(row);
      };

      // Remember where the last menu was opened from: a list row, or somewhere
      // else (the open conversation's header).
      let menuForOpenChat = true;
      const noteOpener = (event) => {
        const target = event.target instanceof Element ? event.target : null;
        if (!target || target.closest(OPTION)) return;
        const row = target.closest(ITEM);
        menuForOpenChat = row ? rowIsOpen(row) : true;
      };
      document.addEventListener('click', noteOpener, true);
      document.addEventListener('contextmenu', noteOpener, true);

      const leave = () => {
        if (!openId()) return;
        history.pushState(null, '', '/web/conversations');
        window.dispatchEvent(new PopStateEvent('popstate', { state: null }));
      };

      document.addEventListener('click', (event) => {
        const target = event.target instanceof Element ? event.target : null;
        const option = target && target.closest(OPTION);
        if (!option || !/mark\\s+as\\s+unread/i.test(option.textContent || '')) return;
        if (!openId() || !menuForOpenChat) return;
        // Let Google record "unread" first, then close the chat.
        setTimeout(leave, 200);
      }, true);

      window.__gmKeepUnread = { leave };
    })();
    """
}
