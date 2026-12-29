import WebKit

/// Times how long the page takes to show your chats after a load or refresh,
/// split into the steps that can be slow: loading Google's page files, Google's
/// "Connecting" and "Trying to reach your phone" cards, and the first chats.
///
/// The result is added to Help > Copy Unread Tab Report. It holds only times
/// and a chat count, stays in memory until the next load, and is sent nowhere.
enum LoadTiming {
    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: UnreadFilter.world)
    }

    static func report(from webView: WKWebView, completion: @escaping (String) -> Void) {
        webView.evaluateJavaScript("window.__gmLoadTiming ? window.__gmLoadTiming.report() : '';",
                                   in: nil, in: UnreadFilter.world) { result in
            completion(((try? result.get()) as? String) ?? "")
        }
    }

    private static let source = """
    (() => {
      if (window.__gmLoadTiming || location.hostname !== 'messages.google.com') return;
      const ITEM = 'mws-conversation-list-item';
      const GIVE_UP_MS = 180000;
      const nav = performance.getEntriesByType('navigation')[0];
      const pageReady = performance.now();
      let firstChats = null, chatCount = 0, gaveUp = false;
      let wasHidden = document.hidden;

      // Google's cards, by their exact titles. Text inside chat rows is skipped.
      const cards = [
        { name: '"Connecting"', title: /^\\s*connecting(\\u2026|\\.{3})?\\s*$/i, from: null, to: null },
        { name: '"Trying to reach your phone"', title: /^\\s*trying to reach your phone(\\u2026|\\.{3})?\\s*$/i, from: null, to: null }
      ];
      const showingCard = () => {
        if (!document.body) return null;
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, (n) => {
          if (n.nodeType === Node.TEXT_NODE) return NodeFilter.FILTER_ACCEPT;
          return n.matches(ITEM + ', mws-messages-list, script, style') ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_SKIP;
        });
        for (let n = walker.nextNode(); n; n = walker.nextNode()) {
          const card = cards.find((c) => c.title.test(n.nodeValue));
          if (card && n.parentElement.getClientRects().length) return card;
        }
        return null;
      };

      // Looks four times a second, and only until the chats are up.
      const tick = () => {
        const now = performance.now();
        if (document.hidden) wasHidden = true;
        const showing = showingCard();
        for (const c of cards) {
          if (c === showing) { if (c.from === null) c.from = now; c.to = null; }
          else if (c.from !== null && c.to === null) c.to = now;
        }
        if (firstChats === null) {
          chatCount = document.querySelectorAll(ITEM).length;
          if (chatCount) firstChats = now;
        }
        if (firstChats !== null && !showing) return;
        if (now > GIVE_UP_MS) { gaveUp = true; return; }
        setTimeout(tick, 250);
      };
      tick();

      const s = (ms) => (ms / 1000).toFixed(1) + 's';
      window.__gmLoadTiming = {
        report() {
          const now = performance.now();
          return [
            'Last page load (' + (nav ? nav.type : 'unknown') + ')',
            'Page files ready: ' + s(pageReady),
            ...cards.map((c) => 'Google ' + c.name + ' card: ' + (c.from === null ? 'not seen'
              : 'from ' + s(c.from) + ' to ' + (c.to === null ? 'still showing at ' + s(now) : s(c.to)))),
            'First chats: ' + (firstChats === null ? 'none yet at ' + s(now) : s(firstChats) + ' (' + chatCount + ' chats)'),
            'Window hidden during load: ' + (wasHidden ? 'yes' : 'no') + (gaveUp ? ', stopped timing after 3 min' : '')
          ].join(String.fromCharCode(10));
        }
      };
    })();
    """
}
