import WebKit

/// "Show media inline": videos, GIFs, voice messages and photos that Google
/// shows only as a file chip (name, size and a download arrow) are played
/// right in the conversation instead.
///
/// Why Google shows a chip: Google's own video player plays a file from a
/// `blob:` link it makes in the page. WebKit (unlike Chrome) won't play a
/// blob that has no file type on it, so `play()` fails, Google decides the
/// format is unsupported and falls back to the download chip. This script
/// does two things:
///
/// 1. When the page builds a file from raw bytes with no type, it looks at the
///    first bytes and, if they are a known video or audio format, labels the
///    file with that type. Google's own player then plays it.
/// 2. If a chip still shows, it presses Google's download arrow itself,
///    catches the file on its way to Google's hidden save frame, labels it
///    with the right type, and plays it under the chip from memory.
///
/// Nothing is written to disk and nothing is sent anywhere; the file comes
/// from the same Google request the arrow would make. This script has to run
/// in the page's own script world, because the file only exists inside the
/// page's scripts. It only touches media chips inside the open conversation,
/// and builds the player with DOM calls (never HTML text), so a file name
/// can't inject code.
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
      const FETCH_TIMEOUT_MS = 60000;  // the phone can be slow to send a file
      const MEDIA = /\\.(mp4|m4v|mov|3gp|3gpp|webm|gif|jpe?g|png|webp|heic|heif|mp3|m4a|aac|amr|ogg|oga|opus|wav)$/i;
      const extOf = (name) => ((name.match(/\\.([a-z0-9]+)$/i) || [])[1] || '').toLowerCase();
      const kindOf = (name) => {
        const ext = extOf(name);
        if (/^(mp4|m4v|mov|3gp|3gpp|webm)$/.test(ext)) return 'video';
        if (/^(mp3|m4a|aac|amr|ogg|oga|opus|wav)$/.test(ext)) return 'audio';
        return 'image';
      };
      const TYPE_BY_EXT = {
        mp4: 'video/mp4', m4v: 'video/mp4', mov: 'video/quicktime', '3gp': 'video/3gpp', '3gpp': 'video/3gpp',
        webm: 'video/webm', gif: 'image/gif', jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png',
        webp: 'image/webp', heic: 'image/heic', heif: 'image/heif', mp3: 'audio/mpeg', m4a: 'audio/mp4',
        aac: 'audio/aac', amr: 'audio/amr', ogg: 'audio/ogg', oga: 'audio/ogg', opus: 'audio/ogg', wav: 'audio/wav',
      };
      const isGeneric = (t) => !t || /^application\\/(octet-stream|binary)$/i.test(t);
      let enabled = true;

      // --- 1. Label untyped media files so WebKit will play them -----------
      // Reads only the first 12 bytes of byte arrays the page hands to Blob.
      const sniff = (b) => {
        if (b.length < 12) return '';
        const at = (i, str) => [...str].every((c, k) => b[i + k] === c.charCodeAt(0));
        if (at(4, 'ftyp')) {
          if (at(8, 'qt  ')) return 'video/quicktime';
          if (at(8, '3gp') || at(8, '3g2')) return 'video/3gpp';
          if (at(8, 'M4A ')) return 'audio/mp4';
          if (at(8, 'heic') || at(8, 'heix') || at(8, 'mif1')) return '';
          return 'video/mp4';
        }
        if (b[0] === 0x1a && b[1] === 0x45 && b[2] === 0xdf && b[3] === 0xa3) return 'video/webm';
        if (at(0, '#!AMR')) return 'audio/amr';
        if (at(0, 'OggS')) return 'audio/ogg';
        if (at(0, 'RIFF') && at(8, 'WAVE')) return 'audio/wav';
        return '';
      };
      const bytesOf = (part) => {
        if (part instanceof ArrayBuffer) return new Uint8Array(part, 0, Math.min(12, part.byteLength));
        if (ArrayBuffer.isView(part)) return new Uint8Array(part.buffer, part.byteOffset, Math.min(12, part.byteLength));
        return null;
      };
      const OrigBlob = window.Blob;
      try {
        window.Blob = new Proxy(OrigBlob, {
          construct(target, args, newTarget) {
            try {
              const [parts, opts] = args;
              if (enabled && Array.isArray(parts) && parts.length && isGeneric(opts && opts.type)) {
                const head = bytesOf(parts[0]);
                const type = head && sniff(head);
                if (type) args = [parts, Object.assign({}, opts, { type })];
              }
            } catch (_) {}
            return Reflect.construct(target, args, newTarget);
          },
        });
      } catch (_) {}

      // --- 2. Catch the file Google hands to its hidden save frame ----------
      // Google's download arrow posts { code, paramNames: ['blob', 'filename'],
      // values } over a MessageChannel to a sandboxed frame that saves it.
      // While one of our own presses is in flight, take the Blob from that
      // message, answer Google's channel so its code carries on normally, and
      // don't pass the save request on.
      let waiting = null;  // { resolve, timer } while our own press is in flight
      const finish = (found) => {
        const w = waiting; waiting = null;
        if (w) { clearTimeout(w.timer); w.resolve(found); }
      };
      const origPost = MessagePort.prototype.postMessage;
      MessagePort.prototype.postMessage = function (data, transfer) {
        try {
          if (waiting && data && typeof data.code === 'string' && Array.isArray(data.paramNames)) {
            const i = data.paramNames.indexOf('blob');
            const blob = i >= 0 && data.values && data.values[i];
            if (blob instanceof OrigBlob) {
              const list = Array.isArray(transfer) ? transfer : (transfer && transfer.transfer) || [];
              const reply = list.find((p) => p instanceof MessagePort);
              finish({ blob });
              if (reply) { try { reply.postMessage({ result: null }); } catch (_) {} }
              return;
            }
          }
        } catch (_) {}
        return origPost.apply(this, arguments);
      };

      // Older path: the page clicks an <a download> itself.
      const isGoogle = (h) => h === 'google.com' || /\\.(google|gstatic|googleusercontent|googleapis)\\.com$/.test(h);
      const catchAnchor = (a) => {
        if (!waiting || !(a instanceof HTMLAnchorElement) || !a.hasAttribute('download')) return false;
        try {
          const u = new URL(a.href, location.href);
          if (u.protocol === 'blob:' || u.protocol === 'data:' || (u.protocol === 'https:' && isGoogle(u.hostname))) {
            finish({ url: u.href });
            return true;
          }
        } catch (_) {}
        return false;
      };
      const origClick = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function () {
        if (catchAnchor(this)) return;
        return origClick.apply(this, arguments);
      };
      const origDispatch = EventTarget.prototype.dispatchEvent;
      EventTarget.prototype.dispatchEvent = function (ev) {
        if (ev && ev.type === 'click' && catchAnchor(this)) return false;
        return origDispatch.apply(this, arguments);
      };
      window.addEventListener('click', (ev) => {
        const a = ev.target && ev.target.closest && ev.target.closest('a[download]');
        if (a && catchAnchor(a)) { ev.preventDefault(); ev.stopImmediatePropagation(); }
      }, true);

      // Presses Google's download arrow and waits for the file. One at a time,
      // and never longer than FETCH_TIMEOUT_MS, so nothing can stay stuck.
      let queue = Promise.resolve();
      const fetchVia = (button) => {
        const job = queue.then(() => new Promise((resolve) => {
          waiting = { resolve, timer: setTimeout(() => { waiting = null; resolve(null); }, FETCH_TIMEOUT_MS) };
          try { button.click(); } catch (_) { finish(null); }
        }));
        queue = job.then(() => {}, () => {});
        return job;
      };

      // Gives the file a playable blob: URL with the right type on it.
      const toPlayable = async (found, name) => {
        let blob = found.blob;
        if (!blob && found.url && /^(blob|data):/.test(found.url)) {
          blob = await (await fetch(found.url)).blob();
        }
        if (!blob) return { src: found.url, size: 0, own: false };
        let type = blob.type;
        if (isGeneric(type)) {
          const head = new Uint8Array(await blob.slice(0, 12).arrayBuffer());
          type = sniff(head) || TYPE_BY_EXT[extOf(name)] || '';
        }
        if (type && type !== blob.type) blob = new OrigBlob([blob], { type });
        return { src: URL.createObjectURL(blob), size: blob.size, own: true };
      };

      // --- Find media chips in the open conversation ------------------------
      const STYLE_ID = 'gm-inline-media-style';
      const addStyle = () => {
        if (document.getElementById(STYLE_ID)) return;
        const s = document.createElement('style');
        s.id = STYLE_ID;
        s.textContent = `
          .gm-inline-media { display: block; box-sizing: border-box; margin: 6px 0 2px; max-width: min(420px, 100%);
            color: var(--gm-im-fg, #e3e3e3); font: 13px/1.4 -apple-system, sans-serif; flex: 0 0 auto; align-self: flex-start; }
          .gm-inline-media video, .gm-inline-media img { display: block; max-width: 100%; max-height: 480px;
            border-radius: 14px; background: #000; }
          .gm-inline-media audio { display: block; width: 300px; max-width: 100%; }
          .gm-inline-media .gm-row { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; padding: 4px 2px; }
          .gm-inline-media .gm-note { opacity: .85; }
          .gm-inline-media button { font: 13px -apple-system, sans-serif; padding: 6px 12px; border-radius: 14px;
            border: 0; cursor: pointer; background: rgba(127,127,127,.3); color: inherit; }
          .gm-inline-media button:hover { background: rgba(127,127,127,.45); }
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
        let el = nameEl.closest('mws-file-download') || nameEl.parentElement;
        for (let i = 0; el && i < 6; i++, el = el.parentElement) {
          const buttons = [...el.querySelectorAll('button, [role="button"]')];
          const dl = buttons.find(isDownloadButton);
          if (dl) return { chip: el, button: dl };
          if (el.matches('mws-message-wrapper, mws-messages-list, main, body')) break;
        }
        return null;
      };

      // Where the player goes: after the chip's whole bordered box, inside the
      // message's column, so it isn't squeezed into the chip or cut off by it.
      const anchorFor = (chip) =>
        chip.closest('[data-e2e-message-content], .unsupported-video, .file-attachment-msg') || chip;

      // Text colour that matches the chip's own text, so it reads on light and dark themes.
      const textColor = (el) => {
        try {
          const c = getComputedStyle(el).color;
          const m = c && c.match(/\\d+(\\.\\d+)?/g);
          if (m && m.length >= 3 && (m.length < 4 || parseFloat(m[3]) > 0.3)) return c;
        } catch (_) {}
        return '';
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
      const forget = (key) => {
        const old = cache.get(key);
        cache.delete(key);
        if (old && old.own) URL.revokeObjectURL(old.src);
      };
      const recall = (key) => {
        const file = cache.get(key);
        if (file) { cache.delete(key); cache.set(key, file); }  // most recently used goes last
        return file;
      };

      // A line of text with an optional button, e.g. "Couldn't load this video. [Try again]".
      const status = (box, text, buttonLabel, onClick) => {
        const row = document.createElement('div');
        row.className = 'gm-row';
        if (text) {
          const note = document.createElement('span');
          note.className = 'gm-note';
          note.textContent = text;
          row.appendChild(note);
        }
        if (buttonLabel) {
          const b = document.createElement('button');
          b.type = 'button';
          b.textContent = buttonLabel;
          b.addEventListener('click', (ev) => { ev.stopPropagation(); onClick(); });
          row.appendChild(b);
        }
        box.replaceChildren(row);
      };

      const MEDIA_ERRORS = { 1: 'stopped', 2: 'network error', 3: "couldn't decode it", 4: 'format not supported' };

      const render = (job, src) => {
        const { box, key, kind } = job;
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
          const why = el.error && MEDIA_ERRORS[el.error.code];
          forget(key);
          status(box, "This " + kind + " won't play in the app" + (why ? ' (' + why + ').' : '.'),
                 'Try again', () => load(job));
        });
        el.src = src;
        box.appendChild(el);
      };

      const load = async (job) => {
        const { box, key, kind, name } = job;
        status(box, 'Loading ' + kind + '…');
        let file = null, problem = 'Google didn\\'t send the file';
        try {
          const found = await fetchVia(job.button);
          if (found) file = await toPlayable(found, name);
          else problem = 'Google didn\\'t send the file in time. Your phone may be offline';
        } catch (_) {
          problem = 'Something went wrong getting the file';
        }
        if (!box.isConnected) { if (file) remember(key, file); return; }
        if (!file || !file.src) {
          status(box, 'Couldn\\'t load this ' + kind + '. ' + problem + '.', 'Try again', () => load(job));
          return;
        }
        remember(key, file);
        render(job, file.src);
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
          const fg = textColor(n.parentElement);
          if (fg) box.style.setProperty('--gm-im-fg', fg);
          box.addEventListener('click', (ev) => ev.stopPropagation());
          anchorFor(chip).insertAdjacentElement('afterend', box);
          const job = { box, key, kind, name, button };
          const cached = recall(key);
          if (cached) render(job, cached.src);
          else if (sizeMB(chip) > LIMIT_MB) status(box, '', 'Load ' + kind, () => load(job));
          else whenNearScreen(box, () => load(job));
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
