import AppKit
import UserNotifications
import WebKit

/// Web pages inside WKWebView cannot show macOS notifications on their own.
/// A small script replaces the page's `Notification` API and forwards
/// title/body text to this class, which shows a native notification.
///
/// Clicking the notification hands the click back to the page's own
/// notification, so Google opens that chat, just as in a browser. How much of
/// the message shows is up to you (Messages for Web > Notification Previews).
final class NotificationBridge: NSObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    static let handlerName = "gmNotify"
    private static let maxTitle = 200
    private static let maxBody = 1000

    /// Called when a notification is clicked, with the page's notification id and its title.
    var onActivate: ((_ id: String, _ title: String) -> Void)?

    /// How much of a new message the notification shows. Message text shows on
    /// the lock screen and to anyone near the Mac, so the default is the name only.
    enum Preview: Int, CaseIterable {
        case nameAndMessage, nameOnly, nothing
        var title: String {
            switch self {
            case .nameAndMessage: return "Show Name and Message"
            case .nameOnly: return "Show Name Only"
            case .nothing: return "Show No Details"
            }
        }
    }
    private static let previewKey = "notificationPreview"
    static var preview: Preview {
        get { Preview(rawValue: UserDefaults.standard.object(forKey: previewKey) as? Int ?? 1) ?? .nameOnly }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: previewKey) }
    }

    static let userScript = WKUserScript(source: """
    (() => {
      const post = (title, options, id) => {
        try {
          window.webkit.messageHandlers.\(handlerName).postMessage({
            id: String(id || ''),
            title: String(title ?? ''),
            body: String((options && options.body) ?? ''),
            tag: String((options && options.tag) ?? '')
          });
        } catch (e) {}
      };
      // Recent notifications, so a click on the Mac notification can be passed
      // back to the one the page made, and the page's own click handler runs.
      const live = new Map();
      let nextId = 1;
      class NativeNotification extends EventTarget {
        constructor(title, options) {
          super();
          this.title = title; this.body = options && options.body; this.data = options && options.data;
          this.onclick = null; this.onclose = null; this.onshow = null; this.onerror = null;
          this.__listensForClick = false;
          const id = 'n' + (nextId++);
          live.set(id, this);
          if (live.size > 50) live.delete(live.keys().next().value);
          post(title, options, id);
        }
        addEventListener(type, ...rest) {
          if (type === 'click') this.__listensForClick = true;
          return super.addEventListener(type, ...rest);
        }
        close() {}
        static get permission() { return 'granted'; }
        static requestPermission(cb) {
          if (typeof cb === 'function') cb('granted');
          return Promise.resolve('granted');
        }
      }
      // Returns true if the page had a click handler for this notification.
      const clicked = (id) => {
        const n = live.get(String(id));
        if (!n) return false;
        const handled = n.__listensForClick || typeof n.onclick === 'function';
        const ev = new Event('click', { cancelable: true });
        n.dispatchEvent(ev);
        if (typeof n.onclick === 'function') { try { n.onclick.call(n, ev); } catch (e) {} }
        return handled;
      };
      Object.defineProperty(window, '__gmNotifyClicked', { value: clicked, configurable: false, writable: false });
      Object.defineProperty(window, 'Notification', { value: NativeNotification, configurable: false, writable: false });
      if (window.ServiceWorkerRegistration) {
        ServiceWorkerRegistration.prototype.showNotification = function (title, options) {
          post(title, options); return Promise.resolve();
        };
      }
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only accept messages from the Google Messages page itself.
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame,
              origin.protocol == "https",
              origin.host == NavigationPolicy.appHost,
              let dict = message.body as? [String: Any],
              let title = dict["title"] as? String
        else { return }

        let content = UNMutableNotificationContent()
        let name = String(title.prefix(Self.maxTitle))
        switch Self.preview {
        case .nameAndMessage:
            content.title = name
            content.body = String(((dict["body"] as? String) ?? "").prefix(Self.maxBody))
        case .nameOnly:
            content.title = name
            content.body = "New message"
        case .nothing:
            content.title = "Messages for Web"
            content.body = "New message"
        }
        content.sound = .default
        // Kept with the notification so a click can open the right chat.
        content.userInfo = ["id": String(((dict["id"] as? String) ?? "").prefix(20)), "title": name]
        let tag = (dict["tag"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(100)) }
        let request = UNNotificationRequest(identifier: tag ?? UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // Show banners even while the app is in front but the window isn't focused.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(NSApp.isActive && NSApp.keyWindow != nil ? [] : [.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let id = info["id"] as? String ?? ""
        let title = info["title"] as? String ?? ""
        DispatchQueue.main.async { self.onActivate?(id, title) }
        completionHandler()
    }
}
