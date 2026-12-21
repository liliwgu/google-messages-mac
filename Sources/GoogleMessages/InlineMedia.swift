import WebKit

/// "Show media inline": videos, GIFs, voice messages and photos that Google
/// shows only as a file chip (name, size and a download arrow) are played
/// right in the conversation instead.
///
/// How it works: Google's download arrow fetches the attachment, decrypts it in
/// the page, and hands it to the browser as a `blob:` link to save. For each
/// media chip this script presses that arrow itself, catches the file before
/// it would be saved, and puts a player under the chip that plays it from
/// memory. Nothing is written to disk and nothing is sent anywhere; the file
/// comes from the same Google request the arrow would make.
///
/// This script has to run in the page's own script world, because the file
/// only exists inside the page's scripts. It only touches media chips inside
/// the open conversation, and builds the player with DOM calls (never HTML
/// text), so a file name can't inject code.
enum InlineMedia {
    private static let defaultsKey = "inlineMedia"

    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    /// Larger files get a "Load" button instead of loading by themselves.
    static let autoLoadLimitMB = 40

    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)
    }

    static func apply(to webView: WKWebView) {
        webView.evaluateJavaScript("window.__gmInlineMedia && window.__gmInlineMedia.set(\(isOn));",
                                   in: nil, in: .page) { _ in }
    }

    private static var source: String { """
    (() => {
      if (location.hostname !== 'messages.google.com' || window.__gmInlineMedia) return;
      const LIMIT_MB = \(autoLoadLimitMB);
      const MEDIA = /\\.(mp4|m4v|mov|3gp|3gpp|webm|gif|jpe?g|png|webp|heic|heif|mp3|m4a|aac|amr|ogg|oga|opus|wav)$/i;
      const kindOf = (name) => {
        const ext = (name.match(/\\.([a-z0-9]+)$/i) || [])[1] || '';
        if (/^(mp4|m4v|mov|3gp|3gpp|webm)$/i.test(ext)) return 'video';
        if (/^(mp3|m4a|aac|amr|ogg|oga|opus|wav)$/i.test(ext)) return 'audio';
        return 'image';
      };
      let enabled = true;

      // --- Catch the file Google hands to the browser to save --------------
      // While one of our own presses is in flight, remember the Blobs the page
      // turns into blob: URLs, so the caught file can be played even if the
      // page revokes its own URL. Nothing is kept outside that window, so
      // files the page makes for other reasons are never held in memory.
      let waiting = null;  // { resolve, timer } while our own press is in flight
      const blobs = new Map();
      const origCreate = URL.createObjectURL;
      URL.createObjectURL = function (obj) {
        const url = origCreate.apply(this, arguments);
        if (waiting && obj instanceof Blob) blobs.set(url, obj);
        return url;
      };

      const isGoogle = (h) => h === 'google.com' || /\\.(google|gstatic|googleusercontent|googleapis)\\.com$/.test(h);
      const catchDownload = (a) => {
        if (!waiting || !(a instanceof HTMLAnchorElement) || !a.hasAttribute('download')) return false;
        let found = null;
        try {
          const u = new URL(a.href, location.href);
          if (u.protocol === 'blob:') {
            const blob = blobs.get(a.href);
            // Our own URL for the file, so it lives exactly as long as our player needs it.
            found = blob ? { src: origCreate.call(URL, blob), size: blob.size, own: true }
                         : { src: a.href, size: 0, own: false };
          } else if (u.protocol === 'https:' && isGoogle(u.hostname)) {
            found = { src: u.href, size: 0, own: false };
          }
        } catch (_) {}
        if (!found) return false;
        const w = waiting; waiting = null; clearTimeout(w.timer);
        blobs.clear();
        w.resolve(found);
        return true;
      };
      const origClick = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function () {
        if (catchDownload(this)) return;
        return origClick.apply(this, arguments);
      };
      const origDispatch = EventTarget.prototype.dispatchEvent;
      EventTarget.prototype.dispatchEvent = function (ev) {
        if (ev && ev.type === 'click' && catchDownload(this)) return false;
        return origDispatch.apply(this, arguments);
      };
      window.addEventListener('click', (ev) => {
        const a = ev.target && ev.target.closest && ev.target.closest('a[download]');
        if (a && catchDownload(a)) { ev.preventDefault(); ev.stopImmediatePropagation(); }
      }, true);

      // Presses Google's download arrow and waits for the file. One at a time.
      let queue = Promise.resolve();
      const fetchVia = (button) => {
        const job = queue.then(() => new Promise((resolve) => {
          waiting = { resolve, timer: setTimeout(() => { waiting = null; blobs.clear(); resolve(null); }, 30000) };
          button.click();
        }));
        queue = job.then(() => {}, () => {});
        return job;
      };

      // --- Find media chips in the open conversation ------------------------
      const STYLE_ID = 'gm-inline-media-style';
      const addStyle = () => {
        if (document.getElementById(STYLE_ID)) return;
        const s = document.createElement('style');
        s.id = STYLE_ID;
        s.textContent = `
          .gm-inline-media { display: block; margin: 6px 0 2px; max-width: min(420px, 100%); }
          .gm-inline-media video, .gm-inline-media img { display: block; max-width: 100%; max-height: 480px;
            border-radius: 14px; background: #000; }
          .gm-inline-media audio { display: block; width: 300px; max-width: 100%; }
          .gm-inline-media button { font: 13px -apple-system, sans-serif; padding: 6px 12px; border-radius: 14px;
            border: 0; cursor: pointer; background: rgba(127,127,127,.25); color: inherit; }
          .gm-inline-media .gm-note { font: 12px -apple-system, sans-serif; opacity: .6; padding: 4px 2px; }
          html.gm-inline-media-off .gm-inline-media { display: none; }
        `;
        (document.head || document.documentElement).appendChild(s);
      };

      const isDownloadButton = (b) => {
        const label = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' +
                       (b.getAttribute('data-e2e-action') || '') + ' ' + (b.textContent || '')).toLowerCase();
        return /download|file_download|save/.test(label);
      };

      // A chip: the nearest ancestor of the file name that also holds a
      // download button, without reaching out to a whole message list.
      const chipFor = (nameEl) => {
        let el = nameEl.parentElement;
        for (let i = 0; el && i < 6; i++, el = el.parentElement) {
          const buttons = [...el.querySelectorAll('button, [role="button"]')];
          const dl = buttons.find(isDownloadButton);
          if (dl) return { chip: el, button: dl };
          if (el.matches('mws-message-wrapper, mws-messages-list, main, body')) break;
        }
        return null;
      };

      const sizeMB = (chip) => {
        // Read each piece of text on its own, so "IMG_1.mp4" + "2.1 MB" isn't read as "12.1 MB".
        let m = null;
        const walker = document.createTreeWalker(chip, NodeFilter.SHOW_TEXT);
        for (let n = walker.nextNode(); n && !m; n = walker.nextNode()) {
          m = n.nodeValue.match(/(?:^|[^\\w.,])([\\d.,]+)\\s*(KB|MB|GB)\\b/i);
        }
        if (!m) return 0;
        const n = parseFloat(m[1].replace(',', '.'));
        return m[2].toUpperCase() === 'GB' ? n * 1024 : m[2].toUpperCase() === 'KB' ? n / 1024 : n;
      };

      // Recently played files, so a redrawn chip doesn't fetch again. Kept to a
      // few files and a size limit; older ones are let go so memory stays low.
      const cache = new Map();  // chip key -> { src, size, own }
      const CACHE_FILES = 24, CACHE_BYTES = 200 * 1024 * 1024;
      const remember = (key, file) => {
        cache.delete(key);
        cache.set(key, file);
        let total = 0;
        for (const f of cache.values()) total += f.size;
        while (cache.size > CACHE_FILES || (total > CACHE_BYTES && cache.size > 1)) {
          const [oldKey, old] = cache.entries().next().value;
          cache.delete(oldKey);
          total -= old.size;
          if (old.own) setTimeout(() => URL.revokeObjectURL(old.src), 60000);  // let a playing copy finish loading
        }
      };
      const recall = (key) => {
        const file = cache.get(key);
        if (file) { cache.delete(key); cache.set(key, file); }  // most recently used goes last
        return file;
      };

      const render = (box, kind, src) => {
        box.replaceChildren();
        let el;
        if (kind === 'video') {
          el = document.createElement('video');
          el.controls = true; el.playsInline = true; el.preload = 'metadata';
        } else if (kind === 'audio') {
          el = document.createElement('audio');
          el.controls = true; el.preload = 'metadata';
        } else {
          el = document.createElement('img');
          el.alt = '';
        }
        el.addEventListener('error', () => {
          const note = document.createElement('div');
          note.className = 'gm-note';
          note.textContent = "This file can't be played here.";
          box.replaceChildren(note);
        });
        el.src = src;
        box.appendChild(el);
      };

      const load = async (box, key, kind, button) => {
        const note = document.createElement('div');
        note.className = 'gm-note';
        note.textContent = 'Loading…';
        box.replaceChildren(note);
        const file = await fetchVia(button);
        if (!file) { offerLoad(box, key, kind, button, 'Couldn\\'t load. Try again'); return; }
        remember(key, file);
        if (box.isConnected) render(box, kind, file.src);
      };

      const offerLoad = (box, key, kind, button, label) => {
        const b = document.createElement('button');
        b.type = 'button';
        b.textContent = label;
        b.addEventListener('click', (ev) => { ev.stopPropagation(); load(box, key, kind, button); });
        box.replaceChildren(b);
      };

      const scan = () => {
        if (!enabled) return;
        const root = document.querySelector('mws-messages-list') || document.querySelector('main');
        if (!root) return;
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
        const names = [];
        for (let n = walker.nextNode(); n; n = walker.nextNode()) {
          const t = n.nodeValue.trim();
          if (t.length < 80 && MEDIA.test(t) && !n.parentElement.closest('.gm-inline-media')) names.push(n);
        }
        for (const n of names) {
          const found = chipFor(n.parentElement);
          if (!found || found.chip.dataset.gmInline) continue;
          const { chip, button } = found;
          chip.dataset.gmInline = '1';
          addStyle();
          const name = n.nodeValue.trim();
          const kind = kindOf(name);
          const wrapper = chip.closest('mws-message-wrapper');
          const key = (wrapper && (wrapper.getAttribute('msg-id') || wrapper.getAttribute('data-e2e-message-id'))) +
                      '|' + name + '|' + sizeMB(chip);
          const box = document.createElement('div');
          box.className = 'gm-inline-media';
          box.addEventListener('click', (ev) => ev.stopPropagation());
          chip.insertAdjacentElement('afterend', box);
          const cached = recall(key);
          if (cached) render(box, kind, cached.src);
          else if (sizeMB(chip) > LIMIT_MB) offerLoad(box, key, kind, button, 'Load ' + kind);
          else whenNearScreen(box, () => load(box, key, kind, button));
        }
      };

      // Only fetch a file when it's on screen or about to be, so opening a
      // long chat doesn't download every photo and video in it.
      const waitingBoxes = new WeakMap();
      const nearScreen = new IntersectionObserver((entries) => {
        for (const e of entries) {
          if (!e.isIntersecting) continue;
          nearScreen.unobserve(e.target);
          const start = waitingBoxes.get(e.target);
          waitingBoxes.delete(e.target);
          if (start && e.target.isConnected) start();
        }
      }, { rootMargin: '600px 0px' });
      const whenNearScreen = (box, start) => {
        waitingBoxes.set(box, start);
        nearScreen.observe(box);
      };

      let pending = false;
      const schedule = () => {
        if (pending) return;
        pending = true;
        setTimeout(() => { pending = false; scan(); }, 300);
      };
      const start = () => {
        new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
        schedule();
      };
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
      else start();

      Object.defineProperty(window, '__gmInlineMedia', { value: Object.freeze({
        set(on) {
          enabled = !!on;
          document.documentElement.classList.toggle('gm-inline-media-off', !enabled);
          if (enabled) schedule();
        },
      }) });
    })();
    """ }
}
