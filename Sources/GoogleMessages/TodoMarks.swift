import WebKit

/// "To do" marks on single messages.
///
/// Rest the pointer on a message in an open chat and a small "To do" button
/// appears on its top edge. Clicking it adds the message to the To-Do list (Shift-Cmd-T)
/// and puts a yellow bar beside the message; clicking again takes it off.
///
/// The script runs in the same isolated script world as the unread filter, so
/// Google's page can't see it or call the app. The bridge it talks to is only
/// registered in that world, accepts messages only from the main
/// messages.google.com page, and caps every field's length. Only the message
/// you click is read, and only when you click.
enum TodoMarks {
    static let handlerName = "gmTodo"

    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: UnreadFilter.world)
    }

    /// Re-reads the marks for the open chat (after the list changed elsewhere).
    static func refresh(_ webView: WKWebView) {
        webView.evaluateJavaScript("window.__gmTodo && window.__gmTodo.reload();", in: nil, in: UnreadFilter.world) { _ in }
    }

    /// Adds or removes the message last right-clicked ("context") or under
    /// the pointer ("hover"). Completes with added, removed, no-message,
    /// no-conversation or failed.
    static func toggle(at source: String, in webView: WKWebView, completion: @escaping (String) -> Void) {
        webView.callAsyncJavaScript("return window.__gmTodo ? await window.__gmTodo.toggleAt(source) : 'failed';",
                                    arguments: ["source": source], in: nil, in: UnreadFilter.world) { result in
            completion(((try? result.get()) as? String) ?? "failed")
        }
    }

    /// Opens the chat and scrolls to the message, if Google has it loaded.
    static func reveal(_ item: TodoItem, in webView: WKWebView, completion: @escaping (Bool) -> Void) {
        webView.callAsyncJavaScript("return window.__gmTodo ? await window.__gmTodo.reveal(conv, msg) : false;",
                                    arguments: ["conv": item.conversationID, "msg": item.messageID],
                                    in: nil, in: UnreadFilter.world) { result in
            completion(((try? result.get()) as? Bool) ?? false)
        }
    }

    private static var source: String { """
    (() => {
      if (window.__gmTodo) return;
      const MSG = 'mws-message-wrapper, [data-e2e-message-wrapper]';
      // Google's message markup isn't documented and changes, so a message is
      // found by several signals: known tags first, then the row of the chat's
      // message list that the pointer is in.
      const HINT = MSG + ', [msg-id], [data-msg-id], [data-message-id], mws-message-part-router';
      const NOT_MESSAGE = 'mws-conversation-list-item, mws-conversations-list, nav, header, mws-conversation-header, '
        + 'mws-message-compose, textarea, input, [contenteditable="true"], [role="dialog"], [role="menu"]';
      const PAINTABLE = HINT + ', mws-messages-list > *, [data-e2e-messages-list] > *, [role="log"] > *';
      const findMessage = (el) => {
        if (!(el instanceof Element) || !conversationId() || el.closest(NOT_MESSAGE)) return null;
        const known = el.closest(HINT);
        if (known) return known.closest(MSG) || known;
        const list = el.closest('mws-messages-list, [data-e2e-messages-list], [role="log"], [role="list"]');
        if (!list) return null;
        // Climb to the child of the message list that holds the pointer.
        for (let n = el; n && n !== list; n = n.parentElement) {
          if (n.parentElement === list) return n;
        }
        return null;
      };
      const bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(handlerName);
      if (!bridge) return;

      const conversationId = () => {
        const m = location.pathname.match(/\\/web\\/conversations\\/([^/?#]+)/);
        return m && m[1] !== 'new' ? decodeURIComponent(m[1]) : null;
      };
      const firstText = (root, sels) => {
        for (const s of sels) {
          const el = root.querySelector(s);
          const t = el && (el.innerText || el.textContent || '').trim();
          if (t) return t;
        }
        return '';
      };
      // Google's own message id when there is one; otherwise a fingerprint of
      // the message's time and text, which stays the same between visits.
      const messageId = (w) => {
        const own = w.getAttribute('msg-id') || w.getAttribute('data-msg-id') || w.getAttribute('data-e2e-message-id');
        if (own) return own;
        // Text only: relative times like "5 min" change between visits.
        const basis = (firstText(w, ['mws-text-message-part', '.text-msg-content']) || w.innerText || '').trim();
        let h = 5381;
        for (let i = 0; i < basis.length; i++) h = ((h * 33) ^ basis.charCodeAt(i)) >>> 0;
        return 'fp:' + h.toString(36) + ':' + basis.length;
      };
      const isOutgoing = (w) =>
        w.getAttribute('is-outgoing') === 'true' || /\\boutgoing\\b/.test(w.className) ||
        !!w.querySelector('[is-outgoing="true"], .outgoing');
      const read = (w) => {
        const conversationName = firstText(document, ['mws-conversation-header h2', 'mws-conversation-header [data-e2e-conversation-name]',
          '[data-e2e-conversation-header] h2', 'mws-conversation-container h2']);
        let text = firstText(w, ['mws-text-message-part', '.text-msg-content', '[data-e2e-text-message-content]']);
        if (!text) text = (w.innerText || '').trim() || 'Photo or attachment';
        const sender = isOutgoing(w) ? 'You'
          : (firstText(w, ['.sender-name', '[data-e2e-sender-name]']) || conversationName);
        const time = firstText(w, ['mws-relative-timestamp', '.timestamp', 'time']) || w.getAttribute('aria-label') || '';
        return { conversation: conversationId(), message: messageId(w), conversationName, sender, text, time: time.slice(0, 120) };
      };

      const style = document.createElement('style');
      style.textContent = `
        [data-gm-todo="1"] { box-shadow: inset 4px 0 0 #f9ab00 !important; }
        .gm-todo-flash { outline: 3px solid #f9ab00 !important; outline-offset: 2px; transition: outline-color 1s; }
      `;
      document.documentElement.appendChild(style);

      // The hover button lives in a closed shadow root so Google's styles and
      // scripts can't reach into it.
      const host = document.createElement('div');
      host.style.cssText = 'position:fixed;top:0;left:0;width:0;height:0;z-index:2147483646;';
      const root = host.attachShadow({ mode: 'closed' });
      root.innerHTML = `<style>
        button { position: fixed; display: none; padding: 2px 8px; border-radius: 10px; border: 1px solid rgba(0,0,0,.15);
          font: 11px -apple-system, sans-serif; background: #fff; color: #1f1f1f; cursor: pointer;
          box-shadow: 0 1px 4px rgba(0,0,0,.2); }
        button.on { background: #f9ab00; color: #000; border-color: #f9ab00; }
        @media (prefers-color-scheme: dark) { button { background: #2b2b2b; color: #e3e3e3; } button.on { background: #f9ab00; color: #000; } }
      </style><button type="button"></button>`;
      const button = root.querySelector('button');
      const mount = () => { if (!host.isConnected) document.documentElement.appendChild(host); };

      let marked = new Set(), shownFor = null, hovered = null, hideTimer = null, loadedFor = undefined;

      const paint = () => {
        document.querySelectorAll(PAINTABLE).forEach((w) => {
          if (marked.has(messageId(w))) w.setAttribute('data-gm-todo', '1'); else w.removeAttribute('data-gm-todo');
        });
      };
      const reload = async () => {
        const conversation = conversationId();
        loadedFor = conversation;
        if (!conversation) { marked = new Set(); paint(); return; }
        try {
          const ids = await bridge.postMessage({ action: 'list', conversation });
          if (loadedFor === conversation) { marked = new Set(Array.isArray(ids) ? ids : []); paint(); }
        } catch (e) {}
      };

      const place = (w) => {
        const bubble = w.querySelector('mws-message-part-content, .msg-content, [data-e2e-message-content], '
          + 'mws-text-message-part, .text-msg-content') || w;
        const r = bubble.getBoundingClientRect();
        mount();
        const on = marked.has(messageId(w));
        button.textContent = on ? '\\u2713 To do' : '+ To do';
        button.title = on ? 'Remove from your To-Do list' : 'Add this message to your To-Do list';
        button.className = on ? 'on' : '';
        button.style.display = 'block';
        const bw = button.offsetWidth;
        // On the bubble's top edge, at its outer corner. Google shows its own
        // buttons (react, reply, more) beside the bubble's inner side, so the
        // button must stay out of that space.
        const left = isOutgoing(w) ? r.right - bw - 8 : r.left + 8;
        button.style.left = Math.max(4, Math.min(left, innerWidth - bw - 4)) + 'px';
        button.style.top = Math.max(4, r.top - button.offsetHeight + 6) + 'px';
        shownFor = w;
      };
      const hide = () => { button.style.display = 'none'; shownFor = null; };

      document.addEventListener('mouseover', (e) => {
        if (e.composedPath().includes(host)) { clearTimeout(hideTimer); return; }
        const w = findMessage(e.target);
        hovered = w;
        clearTimeout(hideTimer);
        if (w && conversationId()) { if (w !== shownFor) place(w); }
        else hideTimer = setTimeout(hide, 300);
      }, true);
      window.addEventListener('wheel', hide, true);

      const toggle = async (w) => {
        const now = await bridge.postMessage(Object.assign({ action: 'toggle' }, read(w)));
        const id = messageId(w);
        if (now === true) marked.add(id); else if (now === false) marked.delete(id);
        paint();
        return now === true ? 'added' : 'removed';
      };
      button.addEventListener('click', async (e) => {
        e.preventDefault();
        e.stopPropagation();
        const w = shownFor;
        if (!w || !w.isConnected) return hide();
        try { await toggle(w); place(w); } catch (err) {}
      });

      // Right-click (the app adds "Add to To-Do List" to the menu) and Cmd-T
      // act on the message last right-clicked or under the pointer.
      let contextTarget = null;
      document.addEventListener('contextmenu', (e) => { contextTarget = e.target; }, true);

      // Keep marks painted as Google adds messages or you switch chats.
      let pending = false;
      new MutationObserver(() => {
        if (pending) return;
        pending = true;
        requestAnimationFrame(() => {
          pending = false;
          if (conversationId() !== loadedFor) { hide(); reload(); } else paint();
          if (shownFor && !shownFor.isConnected) hide();
        });
      }).observe(document.documentElement, { subtree: true, childList: true });

      const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
      window.__gmTodo = {
        reload,
        inConversation: () => !!conversationId(),
        // The message last right-clicked, or the one under the pointer.
        messageAt(source) {
          const w = source === 'context' ? findMessage(contextTarget) : hovered;
          return w && w.isConnected ? w : null;
        },
        async toggleAt(source) {
          if (!conversationId()) return 'no-conversation';
          const w = this.messageAt(source);
          if (!w) return 'no-message';
          try { return await toggle(w); } catch (err) { return 'failed'; }
        },
        async reveal(conv, msg) {
          if (conversationId() !== conv) {
            history.pushState(null, '', '/web/conversations/' + encodeURIComponent(conv));
            window.dispatchEvent(new PopStateEvent('popstate', { state: null }));
          }
          for (let i = 0; i < 40; i++) {
            await sleep(150);
            const w = [...document.querySelectorAll(PAINTABLE)].find((el) => messageId(el) === msg);
            if (w) {
              w.scrollIntoView({ block: 'center' });
              w.classList.add('gm-todo-flash');
              setTimeout(() => w.classList.remove('gm-todo-flash'), 1600);
              return true;
            }
          }
          return false;
        }
      };
      reload();
    })();
    """ }
}

/// Receives "list" and "toggle" requests from the to-do script.
final class TodoBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        // Only the main Google Messages page, over HTTPS.
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, origin.protocol == "https", origin.host == NavigationPolicy.appHost,
              let body = message.body as? [String: Any], let action = body["action"] as? String,
              let conversation = body["conversation"] as? String, !conversation.isEmpty,
              conversation.count <= TodoItem.maxField else {
            return replyHandler(nil, "rejected")
        }
        let store = TodoStore.shared
        switch action {
        case "list":
            replyHandler(store.openMessageIDs(in: conversation), nil)
        case "toggle":
            func str(_ key: String) -> String { (body[key] as? String) ?? "" }
            guard let item = TodoItem(conversationID: conversation, messageID: str("message"),
                                      conversationName: str("conversationName"), sender: str("sender"),
                                      text: str("text"), messageTime: str("time")) else {
                return replyHandler(nil, "rejected")
            }
            replyHandler(store.toggle(item), nil)
        default:
            replyHandler(nil, "rejected")
        }
    }
}
