import WebKit

/// Keyboard shortcuts for moving between conversations:
/// Cmd-] next, Cmd-[ previous, Cmd-1 to Cmd-9 the first nine in the list
/// (pinned conversations come first, so those are your pins).
///
/// Runs in the isolated script world when you press a shortcut. It only
/// clicks a row in the conversation list, the same as you would; it reads no
/// message text and sends nothing anywhere. Rows hidden by Show Unread Only
/// are skipped.
enum ChatNavigation {
    enum Move {
        case next, previous, index(Int)
    }

    static func go(_ move: Move, in webView: WKWebView, completion: @escaping (Bool) -> Void) {
        let (step, index): (Int, Int) = {
            switch move {
            case .next: return (1, -1)
            case .previous: return (-1, -1)
            case .index(let i): return (0, i)
            }
        }()
        webView.callAsyncJavaScript(source, arguments: ["step": step, "index": index],
                                    in: nil, in: UnreadFilter.world) { result in
            completion(((try? result.get()) as? Bool) ?? false)
        }
    }

    private static let source = """
    const rows = [...document.querySelectorAll('mws-conversation-list-item')]
      .filter((r) => r.getClientRects().length > 0 && getComputedStyle(r).visibility !== 'hidden');
    if (!rows.length) return false;
    const open = (location.pathname.match(/\\/web\\/conversations\\/([^/?#]+)/) || [])[1];
    const isOpen = (r) => {
      const a = r.querySelector('a[href*="/web/conversations/"]');
      if (open && open !== 'new' && a) return (a.getAttribute('href') || '').includes('/conversations/' + open);
      return !!r.querySelector('[aria-selected="true"], .selected') || r.classList.contains('selected');
    };
    let target;
    if (index >= 0) {
      target = rows[index];
    } else {
      const now = rows.findIndex(isOpen);
      const next = now < 0 ? (step > 0 ? 0 : rows.length - 1) : now + step;
      target = rows[Math.max(0, Math.min(rows.length - 1, next))];
    }
    if (!target || isOpen(target)) return !!target;
    target.scrollIntoView({ block: 'nearest' });
    (target.querySelector('a[href*="/web/conversations/"]') || target.querySelector('a') || target).click();
    return true;
    """
}
