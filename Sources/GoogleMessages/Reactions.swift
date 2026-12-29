import AppKit
import WebKit

/// "React with Emoji" for one message: opens Google's own reaction picker, so
/// the reaction is sent by Google, the other person sees it and it shows on
/// your phone too.
///
/// Runs only when you choose it, in the isolated script world the page can't
/// see. It presses the one reaction button Google puts beside the message and
/// stops there: you pick the emoji yourself, so nothing is ever sent by the
/// app. It reads no message text and sends nothing anywhere.
enum Reactions {
    /// Opens the picker for the message last right-clicked ("context") or
    /// under the pointer ("hover"). Completes with opened, no-conversation,
    /// no-message, no-button or failed.
    static func openPicker(at source: String, in webView: WKWebView, completion: @escaping (String) -> Void) {
        webView.callAsyncJavaScript(script, arguments: ["source": source], in: nil, in: UnreadFilter.world) { result in
            completion(((try? result.get()) as? String) ?? "failed")
        }
    }

    private static let script = """
    const app = window.__gmTodo;
    if (!app) return 'failed';
    if (!app.inConversation()) return 'no-conversation';
    const message = app.messageAt(source);
    if (!message) return 'no-message';
    // Google's own "add a reaction" button, one per message. It is hidden
    // until the pointer is on the message, but can still be pressed. Reactions
    // already on the message are separate elements and never match.
    const button = message.querySelector('button[data-e2e-message-reactions-menu], mw-message-reactions-menu button');
    if (button) { button.click(); return 'opened'; }
    return 'no-button';
    """

    static func explainFailure(_ outcome: String, in window: NSWindow?) {
        guard outcome != "opened", let window else { return }
        let alert = NSAlert()
        switch outcome {
        case "no-conversation":
            alert.messageText = "Open a conversation first"
            alert.informativeText = "Then point at a message and press Cmd-E, or right-click it."
        case "no-message":
            alert.messageText = "Point at a message first"
            alert.informativeText = "Rest the pointer on the message you want, then press Cmd-E. "
                + "You can also right-click the message and choose React with Emoji."
        case "no-button":
            alert.messageText = "Google isn't offering reactions on this message"
            alert.informativeText = "The app couldn't find Google's reaction button beside it. "
                + "You can still react on your phone: press and hold the message."
        default:
            alert.messageText = "Couldn't open the reactions"
            alert.informativeText = "Try reloading the page (Cmd-R), then try again."
        }
        alert.beginSheetModal(for: window)
    }
}
