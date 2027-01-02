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
        /* Status lines are drawn by the chat list itself (::before / ::after on
           the scrolling list), so nothing is ever inserted among Google's chats:
           Google adds older chats at the end of its list, and anything the app
           had put there ended up stuck in the middle. */
        html.gm-unread-only [data-gm-scroller]::before,
        html.gm-unread-only [data-gm-scroller]::after {
          display: block; padding: 16px; text-align: center; font: 14px -apple-system, sans-serif;
          color: var(--gm-unread-color, inherit); pointer-events: none; }
        html.gm-unread-only.gm-none-unread:not(.gm-unread-loading) [data-gm-scroller]::before {
          content: 'No unread conversations'; opacity: .7; }
        html.gm-unread-only.gm-unread-loading [data-gm-scroller]::after {
          content: attr(data-gm-progress); padding-top: 44px;
          background: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 20 20'%3E%3Ccircle cx='10' cy='10' r='8' fill='none' stroke='%239aa0a6' stroke-width='2.5' stroke-linecap='round' stroke-dasharray='34 17'%3E%3CanimateTransform attributeName='transform' type='rotate' from='0 10 10' to='360 10 10' dur='0.9s' repeatCount='indefinite'/%3E%3C/circle%3E%3C/svg%3E") no-repeat center 14px / 20px 20px; }
        html.gm-unread-only.gm-unread-done:not(.gm-unread-loading) [data-gm-scroller]::after {
          content: attr(data-gm-done); opacity: .7; }
        html.gm-unread-only.gm-unread-partial:not(.gm-unread-loading) [data-gm-scroller]::after {
          content: 'Couldn’t reach older chats. Switch to All and back to try again.'; opacity: .7; }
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

      let listEl = null;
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
        // Mark the scrolling list so the status lines (drawn in CSS) attach to it.
        if (items.length && !(listEl && listEl.isConnected && listEl.contains(items[0]))) {
          if (listEl) listEl.removeAttribute('data-gm-scroller');
          listEl = scroller();
          if (listEl) listEl.setAttribute('data-gm-scroller', '');
        }
        // Google's list container can have dark text even in dark mode, so
        // borrow the color of a chat name, which is always readable.
        const name = items[0] && nameEl(items[0]);
        if (name && listEl) {
          const color = getComputedStyle(name).color;
          if (listEl.style.getPropertyValue('--gm-unread-color') !== color) listEl.style.setProperty('--gm-unread-color', color);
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
      const MAX_ITEMS = 1500, ROUND_WAIT_MS = 4000, SPINNER_WAIT_MS = 10000, STALLS = 3, HANG_MS = 30000,
        GIVE_UP_MS = 180000, SLOW_PAUSE_MS = 5000;
      const scroller = () => {
        const first = document.querySelector(ITEM);
        for (let el = first && first.parentElement; el && el !== document.body; el = el.parentElement) {
          const oy = getComputedStyle(el).overflowY;
          if ((oy === 'auto' || oy === 'scroll' || oy === 'overlay') && el.clientHeight > 0) return el;
        }
        return null;
      };
      const count = () => document.querySelectorAll(ITEM).length;
      const unreadCount = () => [...document.querySelectorAll(ITEM)].filter(isUnread).length;
      // Google's own "there are older chats" flag. From Google's page code
      // (Jan 2027): the chat list renders div.load-more-container, holding
      // a hidden "Load more conversations" button, only while Google's
      // hasMoreConversations is true. When it's gone, Google has no older
      // chats to send: that is the only reliable "everything is loaded".
      const moreContainer = (sc) => sc.querySelector('.load-more-container');
      let sawMore = false;
      const progressText = (still) => still
        ? 'Waiting for your phone to send older chats… (' + count().toLocaleString() + ' checked so far)'
        : 'Finding older unread chats… (' + count().toLocaleString() + ' checked so far)';
      // Google shows a spinner (mws-spinner) under the list while it fetches.
      const spinning = (sc) => [...sc.querySelectorAll('mws-spinner *, mat-spinner, mat-progress-spinner, [role="progressbar"]')]
        .some((el) => el.getClientRects().length > 0 && el.offsetWidth > 0);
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
        sc.setAttribute('data-gm-progress', progressText(false));
        html.classList.add('gm-unread-loading');
        html.classList.remove('gm-unread-partial', 'gm-unread-done');
        // Read chats stay hidden, so the list is too short to scroll. Padding
        // at the bottom of the list makes it just a few pixels taller than the
        // window, so reaching the bottom (which is what makes Google load
        // more) is a tiny nudge you can't see, not a jump. Only when the
        // unread chats themselves fill the window does a round have to jump
        // down and back. It's padding on the list itself, not an element
        // among Google's chats, so it can't end up in the middle of the list.
        const NUDGE = 4;
        const oldPadding = sc.style.paddingBottom;
        const basePadding = parseFloat(getComputedStyle(sc).paddingBottom) || 0;
        const unpad = () => { sc.style.paddingBottom = oldPadding; };
        runSpacer = { remove: unpad };
        const fitSpacer = () => {
          sc.style.paddingBottom = basePadding + 'px';
          const short = sc.clientHeight - sc.scrollHeight;
          sc.style.paddingBottom = basePadding + Math.max(0, short) + NUDGE + 'px';
        };
        try {
          // Count progress by the most chats seen so far, so a list that
          // drops and re-adds chats can't keep the search going forever.
          let best = -1, still = 0, grewAt = Date.now();
          while (on && current()) {
            lastRoundAt = Date.now();
            const n = count();
            rounds++;
            counts.push(n);
            const more = moreContainer(sc);
            if (more) sawMore = true;
            // Google says there's nothing older, and isn't still fetching.
            if (!more && !spinning(sc)) { endedBy = sawMore ? 'end of list' : 'no load-more seen'; break; }
            if (n >= MAX_ITEMS) { endedBy = 'chat cap'; break; }
            if (n > best) { still = 0; best = n; grewAt = Date.now(); } else still++;
            // Stalls never count as the end while Google says there's more;
            // after a long wait with nothing new, say so plainly.
            if (Date.now() - grewAt > GIVE_UP_MS) { endedBy = 'phone stopped sending'; break; }
            sc.setAttribute('data-gm-progress', progressText(still >= STALLS));
            if (still >= STALLS) { await pause(SLOW_PAUSE_MS); if (!current()) return; lastRoundAt = Date.now(); }
            // Ask Google for more the way its own hidden button does.
            const btn = more && more.querySelector('button');
            if (btn) btn.click();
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
          if (endedBy === 'end of list' || endedBy === 'chat cap') reachedEndAt = count();
          // "All" is said only when Google itself says there's nothing older.
          const c = count().toLocaleString();
          const doneText = {
            'end of list': 'All ' + c + ' chats loaded. Nothing older on your phone.',
            'no load-more seen': 'Checked ' + c + ' chats.',
            'chat cap': 'Checked your newest ' + c + ' chats.',
            'phone stopped sending': 'Your phone stopped sending older chats after ' + c + '. Switch to All and back to try again.'
          }[endedBy];
          if (doneText) {
            sc.setAttribute('data-gm-done', doneText);
            html.classList.add('gm-unread-done');
          }
        } finally {
          if (current()) {
          lastRun = 'list ' + describe(sc) + ', ' + startCount + ' -> ' + count() + ' chats, ' + rounds + ' rounds (' + counts.join(' ') + '), ' +
            Math.round((Date.now() - started) / 1000) + 's, stopped: ' + endedBy;
          unpad();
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
            'Google says older chats exist: ' + (listEl && moreContainer(listEl) ? 'yes' : 'no') + ' (seen this page: ' + (sawMore ? 'yes' : 'no') + '), unread on page: ' + unreadCount(),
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
