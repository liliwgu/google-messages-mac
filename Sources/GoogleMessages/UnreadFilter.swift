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

    /// Called when the window closes or the app is hidden: the chat that is
    /// open stops being kept in the Unread list, as if you had switched chats.
    static func releaseOpenChat(in webView: WKWebView) {
        webView.evaluateJavaScript("window.__gmUnread && window.__gmUnread.releaseOpen();",
                                   in: nil, in: world) { _ in }
    }

    /// A plain-text report of what the Unread tab sees: chat names and which
    /// ones count as unread, never message text. For troubleshooting, since
    /// the window is kept out of screenshots.
    static func report(from webView: WKWebView, completion: @escaping (String) -> Void) {
        webView.evaluateJavaScript("window.__gmUnread ? window.__gmUnread.report() : 'Unread script not loaded';",
                                   in: nil, in: world) { result in
            switch result {
            case .success(let value): completion(value as? String ?? "No report")
            case .failure(let error): completion("Report failed: \(error.localizedDescription)")
            }
        }
    }

    /// Called when you switch to Unread yourself (not on page loads, so a
    /// chat opened from a notification stays open).
    static func closeOpenChat(in webView: WKWebView) {
        webView.evaluateJavaScript("window.__gmUnread && window.__gmUnread.closeOpenChat();",
                                   in: nil, in: world) { _ in }
    }

    static func apply(to webView: WKWebView) {
        webView.evaluateJavaScript("window.__gmUnread && window.__gmUnread.set(\(isOn));",
                                   in: nil, in: world) { _ in }
    }

    private static var source: String { """
    (() => {
      if (window.__gmUnread) return;
      const ITEM = 'mws-conversation-list-item';
      const html = document.documentElement;
      const style = document.createElement('style');
      style.textContent = `
        html.gm-unread-only:not(.gm-unread-loading) ${ITEM}[data-gm-read="1"] { display: none !important; }
        html.gm-unread-loading [data-gm-scroller] { opacity: 0 !important; }
        #gm-unread-empty { display: none; padding: 24px; text-align: center; opacity: .7; font: 14px -apple-system, sans-serif; }
        html.gm-unread-only.gm-none-unread:not(.gm-unread-loading) #gm-unread-empty { display: block; }
        #gm-unread-loading { position: fixed; z-index: 2147483647; display: none; align-items: flex-start; justify-content: center;
          padding-top: 32px; box-sizing: border-box; font: 14px -apple-system, sans-serif; opacity: .8; pointer-events: none; }
        html.gm-unread-only.gm-unread-loading #gm-unread-loading { display: flex; }
        #gm-unread-more { display: none; margin: 16px auto; padding: 8px 16px; border-radius: 16px; border: 1px solid currentColor;
          background: transparent; color: inherit; font: 14px -apple-system, sans-serif; cursor: pointer; opacity: .8; }
        html.gm-unread-only.gm-unread-partial:not(.gm-unread-loading) #gm-unread-more { display: block; }
      `;
      html.appendChild(style);

      // Several signals, because Google can change its page markup.
      const nameEl = (item) => item.querySelector('[data-e2e-conversation-name], .name, h3, h2');
      const unreadSignals = (item) => {
        const found = [];
        if (item.querySelector('[data-e2e-is-unread="true"]') || item.getAttribute('data-e2e-is-unread') === 'true') found.push('e2e');
        if (item.querySelector('[class*="unread"]')) found.push('class');
        if (/\\bunread\\b/i.test(item.getAttribute('aria-label') || '') || item.querySelector('[aria-label*="nread"]')) found.push('label');
        // Last resort: Google draws an unread chat's name in bold.
        const name = nameEl(item);
        if (name && parseInt(getComputedStyle(name).fontWeight, 10) >= 600) found.push('bold');
        return found;
      };
      const isUnread = (item) => unreadSignals(item).length > 0;
      // Never hide the conversation you have open.
      const isSelected = (item) =>
        !!item.querySelector('[aria-selected="true"], .selected') || item.classList.contains('selected');

      // Key of an open chat that should no longer be kept (window was closed).
      const keyOf = (item) => {
        const a = item.querySelector('a[href]');
        return (a && a.getAttribute('href')) || (item.textContent || '').trim().slice(0, 80);
      };
      let released = null;

      let on = false;
      let loadedOnce = false;

      const refresh = () => {
        const items = document.querySelectorAll(ITEM);
        // Once you open a different chat, forget the released one.
        if (released !== null && ![...items].some((i) => isSelected(i) && keyOf(i) === released)) released = null;
        let unread = 0;
        items.forEach((item) => {
          const u = isUnread(item);
          if (u) unread++;
          if (u || (isSelected(item) && keyOf(item) !== released)) item.removeAttribute('data-gm-read'); else item.setAttribute('data-gm-read', '1');
        });
        html.classList.toggle('gm-none-unread', items.length > 0 && unread === 0);
        const list = items[0] && items[0].parentElement;
        if (list && !document.getElementById('gm-unread-empty')) {
          const empty = document.createElement('div');
          empty.id = 'gm-unread-empty';
          empty.textContent = 'No unread conversations';
          list.prepend(empty);
        }
        if (items.length) {
          let more = document.getElementById('gm-unread-more');
          if (!more) {
            more = document.createElement('button');
            more.id = 'gm-unread-more';
            more.textContent = 'Load older chats';
            more.addEventListener('click', () => loadOlder());
          }
          const lastItem = items[items.length - 1];
          if (more.previousElementSibling !== lastItem) lastItem.after(more);
        }
        if (!loading && html.classList.contains('gm-unread-loading')) endLoadingUI();
        if (on && !loadedOnce && items.length) { loadedOnce = true; loadOlder(); }
      };

      // Google only puts the newest few dozen chats on the page and adds older
      // ones as you scroll down. With read chats hidden the list is too short
      // to scroll, so older unread chats would never load. While the filter is
      // on, scroll the full (hidden-from-view) list to the bottom until Google
      // stops adding chats, then filter it.
      // Google fetches older chats from the phone, which can take a few seconds,
      // but the list is hidden meanwhile, so each run gets a short time budget.
      // If it runs out, a "Load older chats" button continues from there.
      const MAX_ITEMS = 1500, RUN_BUDGET_MS = 25000, ROUND_WAIT_MS = 2500, SPINNER_WAIT_MS = 6000;
      const scroller = () => {
        const first = document.querySelector(ITEM);
        for (let el = first && first.parentElement; el && el !== document.body; el = el.parentElement) {
          const oy = getComputedStyle(el).overflowY;
          if ((oy === 'auto' || oy === 'scroll' || oy === 'overlay') && el.clientHeight > 0) return el;
        }
        return null;
      };
      const count = () => document.querySelectorAll(ITEM).length;
      // Google shows a spinner under the list while it fetches more chats.
      const spinning = (sc) => [...sc.querySelectorAll('mat-spinner, mat-progress-spinner, [role="progressbar"]')]
        .some((el) => el.getClientRects().length > 0);
      const waitForMore = (before, sc) => new Promise((resolve) => {
        const started = Date.now();
        const tick = () => {
          const waited = Date.now() - started;
          if (count() > before || !on || waited > SPINNER_WAIT_MS ||
              (waited > ROUND_WAIT_MS && !spinning(sc))) resolve();
          else setTimeout(tick, 150);
        };
        setTimeout(tick, 150);
      });
      let loading = false;
      let lastRun = 'not run yet';
      // After a run that reached the end of the list, switching to Unread
      // again doesn't need to reload unless chats were dropped from the page.
      let reachedEndAt = 0;
      const endLoadingUI = () => {
        html.classList.remove('gm-unread-loading');
        document.querySelectorAll('#gm-unread-loading').forEach((el) => el.remove());
      };
      const describe = (el) => el ? (el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') +
        (typeof el.className === 'string' && el.className ? '.' + el.className.trim().split(/\\s+/).join('.') : '')) : 'none';
      const loadOlder = async () => {
        if (loading || !on) return;
        if (reachedEndAt && count() >= reachedEndAt) return;
        const sc = scroller();
        if (!sc) {
          // The list may not be laid out yet; try again shortly.
          lastRun = 'no scrolling list found (' + count() + ' chats on page)';
          loadedOnce = false;
          setTimeout(() => { if (on && !loadedOnce && !loading) { loadedOnce = true; loadOlder(); } }, 2000);
          return;
        }
        loading = true;
        const startCount = count(), started = Date.now();
        let rounds = 0, endedBy = 'time limit';
        sc.setAttribute('data-gm-scroller', '');
        const r = sc.getBoundingClientRect();
        endLoadingUI();
        const note = document.createElement('div');
        note.id = 'gm-unread-loading';
        note.textContent = 'Finding older unread chats\\u2026';
        // Same text color as the chat list, so it reads in light and dark mode.
        Object.assign(note.style, { left: r.left + 'px', top: r.top + 'px', width: r.width + 'px', height: r.height + 'px',
                                    color: getComputedStyle(sc).color });
        document.body.appendChild(note);
        html.classList.add('gm-unread-loading');
        html.classList.remove('gm-unread-partial');
        try {
          let last = -1, still = 0;
          while (on && Date.now() - started < RUN_BUDGET_MS) {
            const n = count();
            rounds++;
            if (n >= MAX_ITEMS) { endedBy = 'chat cap'; break; }
            if (n === last) { if (++still >= 2) { endedBy = 'no more chats loaded'; break; } } else { still = 0; last = n; }
            const items = document.querySelectorAll(ITEM);
            const end = items[items.length - 1];
            if (end) end.scrollIntoView({ block: 'end' });
            sc.scrollTop = sc.scrollHeight;
            sc.dispatchEvent(new Event('scroll'));
            await waitForMore(n, sc);
          }
          if (!on) endedBy = 'switched to All';
          if (endedBy === 'no more chats loaded' || endedBy === 'chat cap') reachedEndAt = count();
          html.classList.toggle('gm-unread-partial', endedBy === 'time limit');
        } finally {
          lastRun = 'list ' + describe(sc) + ', ' + startCount + ' -> ' + count() + ' chats, ' + rounds + ' rounds, ' +
            Math.round((Date.now() - started) / 1000) + 's, stopped: ' + endedBy;
          sc.scrollTop = 0;
          endLoadingUI();
          loading = false;
          refresh();
        }
      };

      let pending = false;
      new MutationObserver(() => {
        if (pending) return;
        pending = true;
        requestAnimationFrame(() => { pending = false; refresh(); });
      }).observe(html, { subtree: true, childList: true, attributes: true,
        attributeFilter: ['class', 'aria-selected', 'data-e2e-is-unread', 'aria-label'] });

      window.__gmUnread = {
        report() {
          const items = [...document.querySelectorAll(ITEM)];
          const lines = [
            'Unread tab report',
            'Filter on: ' + on + ', chats on page: ' + items.length +
              ', unread found: ' + items.filter(isUnread).length,
            'Older-chat loading: ' + lastRun,
            'Scrolling list now: ' + describe(scroller()) + (scroller() && spinning(scroller()) ? ' (spinner showing)' : ''),
            ''
          ];
          items.forEach((item, i) => {
            const name = ((nameEl(item) || {}).textContent || '?').trim().slice(0, 40);
            const sig = unreadSignals(item);
            const w = nameEl(item) ? getComputedStyle(nameEl(item)).fontWeight : '?';
            lines.push((i + 1) + '. ' + name + ' | ' + (sig.length ? 'UNREAD (' + sig.join(',') + ')' : 'read') +
              ' | weight ' + w + (isSelected(item) ? ' | open' : '') +
              (item.getAttribute('data-gm-read') === '1' ? ' | hidden' : ''));
          });
          return lines.join(String.fromCharCode(10));
        },
        // Close the open chat, the same way KeepUnread does, so the right side
        // doesn't keep showing a chat you've read. Google keeps a half-typed
        // message as a draft on that chat.
        closeOpenChat() {
          const open = location.pathname.match(/\\/web\\/conversations\\/([^/?#]+)/);
          if (!open || open[1] === 'new') return;
          history.pushState(null, '', '/web/conversations');
          window.dispatchEvent(new PopStateEvent('popstate', { state: null }));
        },
        releaseOpen() {
          const open = [...document.querySelectorAll(ITEM)].find(isSelected);
          released = open ? keyOf(open) : null;
          refresh();
        },
        set(value) {
          on = !!value;
          html.classList.toggle('gm-unread-only', on);
          if (!on) { loadedOnce = false; endLoadingUI(); }
          refresh();
        }
      };
      refresh();
    })();
    """ }
}
