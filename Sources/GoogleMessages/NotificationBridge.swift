import AppKit
import UserNotifications
import WebKit

/// Web pages inside WKWebView cannot show macOS notifications on their own.
/// A small script replaces the page's `Notification` API and forwards
/// title/body text to this class, which shows a native notification.
final class NotificationBridge: NSObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    static let handlerName = "gmNotify"
    private static let maxTitle = 200
    private static let maxBody = 1000

    var onActivate: (() -> Void)?

    static let userScript = WKUserScript(source: """
    (() => {
      const post = (title, options) => {
        try {
          window.webkit.messageHandlers.\(handlerName).postMessage({
            title: String(title ?? ''),
            body: String((options && options.body) ?? ''),
            tag: String((options && options.tag) ?? '')
          });
        } catch (e) {}
      };
      class NativeNotification extends EventTarget {
        constructor(title, options) {
          super();
          this.title = title; this.body = options && options.body;
          this.onclick = null; this.onclose = null; this.onshow = null; this.onerror = null;
          post(title, options);
        }
        close() {}
        static get permission() { return 'granted'; }
        static requestPermission(cb) {
          if (typeof cb === 'function') cb('granted');
          return Promise.resolve('granted');
        }
      }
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
        content.title = String(title.prefix(Self.maxTitle))
        content.body = String(((dict["body"] as? String) ?? "").prefix(Self.maxBody))
        content.sound = .default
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
        DispatchQueue.main.async { self.onActivate?() }
        completionHandler()
    }
}
