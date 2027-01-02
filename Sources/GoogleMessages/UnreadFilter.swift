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
        html.gm-unread-only ${ITEM}[data-gm-read="1"] { display: none !important; }
        #gm-unread-empty { display: none; padding: 24px; text-align: center; opacity: .7; font: 14px -apple-system, sans-serif; }
        html.gm-unread-only.gm-none-unread:not(.gm-unread-loading) #gm-unread-empty { display: block; }
        #gm-unread-footer { display: none; }
        html.gm-unread-only #gm-unread-footer { display: block; }
        #gm-unread-loading { display: none; align-items: center; justify-content: center; gap: 10px; padding: 16px;
          font: 14px -apple-system, sans-serif; pointer-events: none; }
        html.gm-unread-loading #gm-unread-loading { display: flex; }
        #gm-unread-loading::before { content: ''; width: 16px; height: 16px; border-radius: 50%; flex: none;
          border: 2px solid currentColor; border-right-color: transparent; animation: gm-unread-spin .8s linear infinite; }
        @keyframes gm-unread-spin { to { transform: rotate(360deg); } }
        #gm-unread-more { display: none; margin: 16px auto; padding: 8px 16px; border-radius: 16px; border: 1px solid currentColor;
          background: transparent; color: inherit; font: 14px -apple-system, sans-serif; cursor: pointer; opacity: .8; }
        html.gm-unread-only.gm-unread-partial:not(.gm-unread-loading) #gm-unread-more { display: block; }
        #gm-unread-done { display: none; padding: 16px; text-align: center; font: 14px -apple-system, sans-serif; opacity: .7; }
        html.gm-unread-only.gm-unread-done:not(.gm-unread-loading) #gm-unread-done { display: block; }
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

      // Google's side menu (Archived, Spam & blocked, Settings...) can end up
      // open in place of the chat list after switching All/Unread. If it's
      // open on the chats page and you didn't open it yourself just now,
      // close it so the chat list comes back.
      const visible = (el) => !!el && el.getClientRects().length > 0 && getComputedStyle(el).visibility !== 'hidden';
      const menuLinks = () => [...document.querySelectorAll('a, button, [role="menuitem"], [role="link"]')]
        .filter((el) => /^(archived|spam (&|and) blocked)$/i.test((el.textContent || '').trim()) && visible(el));
      const drawerOpen = () => location.pathname.startsWith('/web/conversations') && menuLinks().length > 0 &&
        !visible(document.querySelector('nav.conversation-list, mws-conversations-list'));
      let userMenuAt = 0;
      document.addEventListener('click', (e) => {
        const b = e.isTrusted && e.target instanceof Element ? e.target.closest('button, [role="button"]') : null;
        if (b && /menu/i.test((b.getAttribute('aria-label') || '') + ' ' + (b.textContent || ''))) userMenuAt = Date.now();
      }, true);
      let drawerClosedBy = '';
      const closeDrawer = () => {
        if (!drawerOpen()) return;
        const backdrop = [...document.querySelectorAll('.mat-drawer-backdrop, .mat-sidenav-backdrop, .mdc-drawer-scrim, .cdk-overlay-backdrop')].find(visible);
        if (backdrop) { backdrop.click(); drawerClosedBy = 'backdrop'; }
        if (drawerOpen()) {
          const target = menuLinks()[0];
          (target || document.body).dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, bubbles: true }));
          drawerClosedBy = 'escape';
        }
        setTimeout(() => {
          if (!drawerOpen()) return;
          const menuButton = [...document.querySelectorAll('button[aria-label], [role="button"][aria-label]')]
            .find((b) => /main menu|^menu$|navigation/i.test(b.getAttribute('aria-label')) && visible(b));
          if (menuButton) { menuButton.click(); drawerClosedBy = 'menu button'; }
        }, 300);
      };
      let drawerCheck = 0;

      const refresh = () => {
        if (Date.now() - userMenuAt > 10000 && Date.now() - drawerCheck > 2000) {
          drawerCheck = Date.now();
          closeDrawer();
        }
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
        // Google's list container can have dark text even in dark mode, so
        // borrow the color of a chat name, which is always readable.
        const name = items[0] && nameEl(items[0]);
        if (name) {
          const color = getComputedStyle(name).color;
          ['gm-unread-footer', 'gm-unread-empty'].forEach((id) => {
            const el = document.getElementById(id);
            if (el && el.style.color !== color) el.style.color = color;
          });
        }
        // Under the last chat: a spinning "Finding older unread chats" line
        // while older chats load (the unread chats found so far stay in view
        // above it), and a "Load older chats" button if a run ran out of time.
        if (items.length) {
          let footer = document.getElementById('gm-unread-footer');
          if (!footer) {
            footer = document.createElement('div');
            footer.id = 'gm-unread-footer';
            const note = document.createElement('div');
            note.id = 'gm-unread-loading';
            note.textContent = 'Finding older unread chats\\u2026';
            const more = document.createElement('button');
            more.id = 'gm-unread-more';
            more.textContent = 'Try loading older chats again';
            more.addEventListener('click', () => loadOlder());
            const done = document.createElement('div');
            done.id = 'gm-unread-done';
            footer.append(note, more, done);
          }
          const lastItem = items[items.length - 1];
          if (footer.previousElementSibling !== lastItem) lastItem.after(footer);
        }
        if (!loading && html.classList.contains('gm-unread-loading')) endLoadingUI();
        if (on && !loadedOnce && items.length) { loadedOnce = true; loadOlder(); }
      };

      // Google only puts the newest few dozen chats on the page and adds older
      // ones as you scroll down. With read chats hidden the list is too short
      // to scroll, so older unread chats would never load. While the filter is
      // on, nudge the list to the bottom until Google stops adding chats.
      // The unread chats stay in view while this runs, so it can afford to be patient:
      // Google fetches older chats from the phone, which can take several seconds.
      // It keeps going while Google keeps sending chats, and stops when three
      // rounds in a row bring nothing new: that's the end of the list.
      const MAX_ITEMS = 1500, ROUND_WAIT_MS = 4000, SPINNER_WAIT_MS = 10000, STALLS = 3, HANG_MS = 30000;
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
      const endLoadingUI = () => { html.classList.remove('gm-unread-loading'); };
      // Timers, not animation frames: WebKit can hold back animation frames
      // (for example while the window is covered), which left a run, and its
      // spinner, waiting forever.
      const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
      let runId = 0, runStarted = 0, lastRoundAt = 0, runSpacer = null;
      // Ends the current run no matter what it is waiting on. A run that was
      // stuck sees its id is stale when it wakes up and quits quietly.
      const abandonRun = () => {
        runId++;
        loading = false;
        if (runSpacer) { runSpacer.remove(); runSpacer = null; }
        endLoadingUI();
      };
      setInterval(() => {
        if (loading && Date.now() - lastRoundAt > HANG_MS) {
          lastRun = 'run abandoned after ' + Math.round((Date.now() - runStarted) / 1000) + 's (a round hung)';
          abandonRun();
          html.classList.add('gm-unread-partial');
        } else if (!loading && html.classList.contains('gm-unread-loading')) {
          endLoadingUI();
        }
      }, 3000);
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
        const myRun = ++runId;
        const current = () => myRun === runId;
        const startCount = count(), started = Date.now();
        runStarted = started;
        lastRoundAt = started;
        let rounds = 0, endedBy = 'stopped';
        const counts = [];
        sc.setAttribute('data-gm-scroller', '');
        html.classList.add('gm-unread-loading');
        html.classList.remove('gm-unread-partial', 'gm-unread-done');
        // Read chats stay hidden, so the list is too short to scroll. A blank
        // spacer after the last chat makes it just a few pixels taller than
        // the window, so reaching the bottom (which is what makes Google load
        // more) is a tiny nudge you can't see, not a jump. Only when the
        // unread chats themselves fill the window does a round have to jump
        // down and back.
        const spacer = document.createElement('div');
        spacer.id = 'gm-unread-spacer';
        runSpacer = spacer;
        const NUDGE = 4;
        const fitSpacer = () => {
          const top = spacer.getBoundingClientRect().top - sc.getBoundingClientRect().top + sc.scrollTop;
          spacer.style.height = Math.max(0, sc.clientHeight - top) + NUDGE + 'px';
        };
        try {
          // Count progress by the most chats seen so far, so a list that
          // drops and re-adds chats can't keep the search going forever.
          let best = -1, still = 0;
          while (on && current()) {
            lastRoundAt = Date.now();
            const n = count();
            rounds++;
            counts.push(n);
            if (n >= MAX_ITEMS) { endedBy = 'chat cap'; break; }
            if (n <= best) { if (++still >= STALLS) { endedBy = 'no more chats loaded'; break; } } else { still = 0; best = n; }
            const items = document.querySelectorAll(ITEM);
            const end = items[items.length - 1];
            // The spacer goes after the footer that refresh() keeps under the last chat.
            const anchor = document.getElementById('gm-unread-footer') || end;
            if (anchor && spacer.previousElementSibling !== anchor) anchor.after(spacer);
            fitSpacer();
            const keep = sc.scrollTop;
            sc.scrollTop = sc.scrollHeight;
            sc.dispatchEvent(new Event('scroll'));
            await pause(60);
            if (!current()) return;
            // A nudge of a few pixels can stay; a real jump goes back.
            if (Math.abs(sc.scrollTop - keep) > NUDGE * 2) sc.scrollTop = keep;
            await waitForMore(n, sc);
            if (!current()) return;
          }
          if (!on) endedBy = 'switched to All';
          if (endedBy === 'no more chats loaded' || endedBy === 'chat cap') reachedEndAt = count();
          // Say plainly when the whole list has been checked.
          const doneLine = document.getElementById('gm-unread-done');
          if (doneLine && (endedBy === 'no more chats loaded' || endedBy === 'chat cap')) {
            const n = count();
            doneLine.textContent = endedBy === 'chat cap'
              ? 'Checked your newest ' + n.toLocaleString() + ' chats'
              : 'All ' + n.toLocaleString() + ' chats checked. Nothing older to load.';
            html.classList.add('gm-unread-done');
          }
        } finally {
          if (current()) {
          lastRun = 'list ' + describe(sc) + ', ' + startCount + ' -> ' + count() + ' chats, ' + rounds + ' rounds (' + counts.join(' ') + '), ' +
            Math.round((Date.now() - started) / 1000) + 's, stopped: ' + endedBy;
          spacer.remove();
          runSpacer = null;
          endLoadingUI();
          loading = false;
          refresh();
          }
        }
      };

      let pending = false;
      new MutationObserver(() => {
        if (pending) return;
        pending = true;
        setTimeout(() => { pending = false; refresh(); }, 50);
      }).observe(html, { subtree: true, childList: true, attributes: true,
        attributeFilter: ['class', 'aria-selected', 'data-e2e-is-unread', 'aria-label'] });

      window.__gmUnread = {
        report() {
          const items = [...document.querySelectorAll(ITEM)];
          const lines = [
            'Unread tab report',
            'Filter on: ' + on + ', chats on page: ' + items.length +
              ', unread found: ' + items.filter(isUnread).length,
            'Older-chat loading: ' + lastRun + (loading ? ' (running for ' + Math.round((Date.now() - runStarted) / 1000) + 's)' : ''),
            'Scrolling list now: ' + describe(scroller()) + (scroller() && spinning(scroller()) ? ' (spinner showing)' : ''),
            'Side menu open: ' + drawerOpen() + (drawerClosedBy ? ', last closed by: ' + drawerClosedBy : '') + ', page: ' + location.pathname.split('/').slice(0, 3).join('/'),
            ''
          ];
          items.forEach((item, i) => {
            const name = ((nameEl(item) || {}).textContent || '?').trim().slice(0, 40);
            const sig = unreadSignals(item);
            const w = nameEl(item) ? getComputedStyle(nameEl(item)).fontWeight : '?';
            lines.push((i + 1) + '. ' + name + ' | ' + (sig.length ? 'UNREAD (' + sig.join(',') + ')' : 'read') +
              ' | weight ' + w + (isSelected(item) ? ' | open' : '') +
              (on && item.getAttribute('data-gm-read') === '1' ? ' | hidden' : ''));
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
          closeDrawer();
          html.classList.toggle('gm-unread-only', on);
          if (!on) { loadedOnce = false; endLoadingUI(); }
          refresh();
        }
      };
      refresh();
    })();
    """ }
}
