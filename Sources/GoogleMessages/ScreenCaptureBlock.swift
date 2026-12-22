import AppKit

/// "Block Screenshots": asks macOS to leave the app's windows out of
/// screenshots, screen recordings and screen sharing. On by default; turned
/// off, the windows can be captured like any other.
enum ScreenCaptureBlock {
    private static let defaultsKey = "blockScreenshots"

    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
            NSApp.windows.forEach(apply)
        }
    }

    static func apply(to window: NSWindow) {
        window.sharingType = isOn ? .none : .readOnly
    }
}
