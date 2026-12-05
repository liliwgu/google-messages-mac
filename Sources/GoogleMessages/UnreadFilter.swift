import WebKit

/// "Show unread only": hides read conversations from the conversation list.
/// The script runs in an isolated content world, so the page's own scripts
/// can't see or call it.
enum UnreadFilter {
    static let world = WKContentWorld.defaultClient
    private static let defaultsKey = "unreadOnly"

    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: defaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world)
    }

    static func apply(to webView: WKWebView) {
        webView.evaluateJavaScript("window.__gmUnread && window.__gmUnread.set(\(isOn));",
                                   in: nil, in: world) { _ in }
    }

    private static var source: String { """
    (() => {
      if (window.__gmUnread) return;
      const ITEM = 'mws-conversation-list-item';
      const style = document.createElement('style');
      style.textContent = `
        html.gm-unread-only ${ITEM}[data-gm-read="1"] { display: none !important; }
        #gm-unread-empty { display: none; padding: 24px; text-align: center; opacity: .7; font: 14px -apple-system, sans-serif; }
        html.gm-unread-only.gm-none-unread #gm-unread-empty { display: block; }
      `;
      document.documentElement.appendChild(style);

      // Several signals, because Google can change its page markup.
      const isUnread = (item) =>
        !!item.querySelector('[data-e2e-is-unread="true"]') ||
        item.getAttribute('data-e2e-is-unread') === 'true' ||
        !!item.querySelector('[class*="unread"]') ||
        /\\bunread\\b/i.test(item.getAttribute('aria-label') || '') ||
        !!item.querySelector('[aria-label*="nread"]');
      // Never hide the conversation you have open.
      const isSelected = (item) =>
        !!item.querySelector('[aria-selected="true"], .selected') || item.classList.contains('selected');

      const refresh = () => {
        const items = document.querySelectorAll(ITEM);
        let unread = 0;
        items.forEach((item) => {
          const keep = isUnread(item) || isSelected(item);
          if (isUnread(item)) unread++;
          if (keep) item.removeAttribute('data-gm-read'); else item.setAttribute('data-gm-read', '1');
        });
        document.documentElement.classList.toggle('gm-none-unread', items.length > 0 && unread === 0);
        const list = items[0] && items[0].parentElement;
        if (list && !document.getElementById('gm-unread-empty')) {
          const empty = document.createElement('div');
          empty.id = 'gm-unread-empty';
          empty.textContent = 'No unread conversations';
          list.prepend(empty);
        }
      };

      let pending = false;
      new MutationObserver(() => {
        if (pending) return;
        pending = true;
        requestAnimationFrame(() => { pending = false; refresh(); });
      }).observe(document.documentElement, { subtree: true, childList: true, attributes: true,
        attributeFilter: ['class', 'aria-selected', 'data-e2e-is-unread', 'aria-label'] });

      window.__gmUnread = {
        set(on) { document.documentElement.classList.toggle('gm-unread-only', !!on); refresh(); }
      };
      refresh();
    })();
    """ }
}
