import WebKit

/// "Preview on hover": resting the pointer on a conversation in the list shows
/// a popover with the sender, time and the latest message, without opening the
/// conversation. Nothing is clicked, so the chat stays unread and no read
/// receipt is sent.
///
/// The only text available without opening a chat is what Google already puts
/// in the conversation list: the latest message (or a summary like "Photo").
/// The list cuts that text off with "…" to fit one line; the popover shows all
/// of it. Older messages aren't in the page until the chat is opened.
///
/// Runs in the same isolated script world as the unread filter. It reads only
/// the list row under the pointer, writes text with `textContent` (never as
/// HTML), and sends nothing anywhere.
enum PeekPreview {
    private static let defaultsKey = "peekOnHover"

    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: UnreadFilter.world)
    }

    static func apply(to webView: WKWebView) {
        webView.evaluateJavaScript("window.__gmPeek && window.__gmPeek.set(\(isOn));",
                                   in: nil, in: UnreadFilter.world) { _ in }
    }

    private static var source: String { """
    (() => {
      if (window.__gmPeek) return;
      const ITEM = 'mws-conversation-list-item';
      const DELAY_MS = 450;
      let enabled = true, timer = null, current = null;

      // The popover lives in a closed shadow root so Google's styles can't
      // reach it, and pointer-events:none so it can never take a click.
      const host = document.createElement('div');
      host.style.cssText = 'position:fixed;top:0;left:0;width:0;height:0;z-index:2147483647;pointer-events:none;';
      const root = host.attachShadow({ mode: 'closed' });
      root.innerHTML = `<style>
        .box { position: fixed; display: none; max-width: 360px; min-width: 200px; padding: 10px 12px;
          border-radius: 10px; font: 13px/1.4 -apple-system, sans-serif; color: #1f1f1f; background: #fff;
          box-shadow: 0 4px 18px rgba(0,0,0,.22); overflow-wrap: anywhere; }
        .head { display: flex; justify-content: space-between; gap: 12px; font-weight: 600; margin-bottom: 4px; }
        .time { font-weight: 400; opacity: .6; white-space: nowrap; }
        .body { max-height: 240px; overflow: hidden; white-space: pre-wrap; }
        .note { margin-top: 6px; font-size: 11px; opacity: .55; }
        @media (prefers-color-scheme: dark) { .box { color: #e3e3e3; background: #2b2b2b; } }
      </style>
      <div class="box"><div class="head"><span class="name"></span><span class="time"></span></div>
      <div class="body"></div><div class="note">Latest message only. The chat stays unread.</div></div>`;
      const box = root.querySelector('.box');
      const $ = (sel) => root.querySelector(sel);
      const mount = () => { if (!host.isConnected) document.documentElement.appendChild(host); };

      // Several selectors per field, because Google can change its markup.
      const text = (item, sels) => {
        for (const s of sels) {
          const el = item.querySelector(s);
          const t = el && el.textContent.trim();
          if (t) return t;
        }
        return '';
      };
      const read = (item) => {
        const name = text(item, ['[data-e2e-conversation-name]', '.name', 'h3', 'h2']);
        const time = text(item, ['mws-relative-timestamp', '[data-e2e-conversation-timestamp]', 'time']);
        let body = text(item, ['mws-conversation-snippet', '[data-e2e-conversation-snippet]', '.snippet-text']);
        if (!body) {
          // Fall back to the row's own text minus the name and time.
          body = (item.innerText || '').split('\\n').map((l) => l.trim())
            .filter((l) => l && l !== name && l !== time).join('\\n');
        }
        return { name, time, body };
      };

      const show = (item) => {
        const { name, time, body } = read(item);
        if (!body && !name) return;
        mount();
        $('.name').textContent = name;
        $('.time').textContent = time;
        $('.body').textContent = body;
        box.style.display = 'block';
        const r = item.getBoundingClientRect();
        const w = box.offsetWidth, h = box.offsetHeight;
        let left = r.right + 8, top = r.top;
        if (left + w > innerWidth - 8) {
          // No room beside the list (narrow window): show below the row, or above it.
          left = Math.max(8, Math.min(r.left + 24, innerWidth - w - 8));
          top = r.bottom + 4 + h <= innerHeight - 8 ? r.bottom + 4 : r.top - h - 4;
        } else if (top + h > innerHeight - 8) {
          top = innerHeight - h - 8;
        }
        box.style.left = left + 'px';
        box.style.top = Math.max(8, top) + 'px';
      };
      const hide = () => { clearTimeout(timer); timer = null; current = null; box.style.display = 'none'; };

      document.addEventListener('mouseover', (e) => {
        if (!enabled) return;
        const item = e.target instanceof Element ? e.target.closest(ITEM) : null;
        if (item === current) return;
        hide();
        if (!item) return;
        current = item;
        timer = setTimeout(() => { if (current === item && item.isConnected) show(item); }, DELAY_MS);
      }, true);
      // Any click, key or scroll dismisses it.
      ['mousedown', 'keydown', 'wheel', 'blur'].forEach((t) => window.addEventListener(t, hide, true));
      document.addEventListener('mouseleave', hide);

      window.__gmPeek = { set(on) { enabled = !!on; if (!enabled) hide(); } };
    })();
    """ }
}
