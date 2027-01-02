import AppKit
import Sparkle

/// Automatic updates, using Sparkle (the standard Mac self-updater).
///
/// Every 10 minutes the app reads `appcast.xml` from the latest GitHub release (`SUFeedURL` in Info.plist).
/// When there's a newer build, Sparkle downloads it in the background and checks its EdDSA signature
/// against `SUPublicEDKey`. A build that isn't signed with the project's private key is thrown away.
///
/// Installing restarts the app (about two seconds, and you stay paired), so it waits until you're away:
/// no typing or mouse for 3 minutes, the screen locked, or the app in the background for 3 minutes.
/// It never restarts while a half-typed message is in the reply box. The app comes back the way it
/// was: in front if it was in front, behind your other windows if it wasn't. The "Update" pill in the
/// title bar installs it right away, and quitting installs it too.
final class Updater: NSObject, SPUUpdaterDelegate {
    /// Set just before a quiet restart, so the relaunched app stays in the background.
    static let quietRelaunchKey = "RelaunchedForUpdate"
    /// How long you have to be away before an update installs by itself.
    private static let quietAfter: TimeInterval = 3 * 60
    /// The version installed by the last automatic restart, and when (shown in the app menu).
    static let lastAutoUpdateKey = "LastAutomaticUpdate"
    /// Sparkle won't schedule its own checks more often than hourly, so the app asks it every 10 minutes.
    private static let checkEvery: TimeInterval = 10 * 60
    /// Posted when an update becomes ready to install (the title bar shows the pill).
    static let readyDidChange = Notification.Name("UpdaterReadyDidChange")

    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    private var installNow: (() -> Void)?
    private var timer: Timer?
    private var inactiveSince: Date?
    private var checkTimer: Timer?
    private var screenLocked = false
    private var installing = false

    /// Answers true when the reply box holds a message you haven't sent. Set by the app delegate.
    var hasUnsentMessage: (@escaping (Bool) -> Void) -> Void = { $0(false) }

    /// True once a verified update is downloaded and waiting to be installed.
    var isUpdateReady: Bool { installNow != nil }

    func start() {
        _ = controller
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.inactiveSince = Date()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.inactiveSince = nil
        }
        if !NSApp.isActive { inactiveSince = Date() }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = true
            self?.installIfQuiet()
        }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = false
        }
        // After the Mac wakes, look for an update right away rather than waiting for the next timer.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            guard let self, self.installNow == nil, self.controller.updater.canCheckForUpdates else { return }
            self.controller.updater.checkForUpdatesInBackground()
        }
        checkTimer = Timer.scheduledTimer(withTimeInterval: Self.checkEvery, repeats: true) { [weak self] _ in
            guard let self, self.installNow == nil, self.controller.updater.canCheckForUpdates else { return }
            self.controller.updater.checkForUpdatesInBackground()
        }
    }

    /// The "Update" pill: restart into the new version now, and come back to the front.
    @objc func installUpdateNow(_ sender: Any?) {
        guard let install = installNow else { return }
        installNow = nil
        timer?.invalidate()
        timer = nil
        install()
    }

    @objc func checkForUpdates(_ sender: Any?) { controller.checkForUpdates(sender) }

    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    // MARK: - SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        installNow = immediateInstallHandler
        NotificationCenter.default.post(name: Self.readyDidChange, object: self)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.installIfQuiet()
        }
        timer?.tolerance = 10
        installIfQuiet()
        return true
    }

    /// Seconds since the last key press, click or mouse move anywhere on the Mac.
    private var secondsSinceInput: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private var isAway: Bool {
        if screenLocked || secondsSinceInput >= Self.quietAfter { return true }
        if !NSApp.isActive, let since = inactiveSince, Date().timeIntervalSince(since) >= Self.quietAfter { return true }
        return false
    }

    private func installIfQuiet() {
        guard installNow != nil, !installing, isAway else { return }
        installing = true
        hasUnsentMessage { [weak self] unsent in
            guard let self else { return }
            self.installing = false
            // Keep a half-typed message: try again on the next tick, after it's sent or cleared.
            guard !unsent, self.isAway, let install = self.installNow else { return }
            self.installNow = nil
            self.timer?.invalidate()
            self.timer = nil
            // Come back in the background unless the app was the one in front.
            UserDefaults.standard.set(!NSApp.isActive, forKey: Self.quietRelaunchKey)
            let from = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            UserDefaults.standard.set(["from": from, "at": Date()], forKey: Self.lastAutoUpdateKey)
            install()
        }
    }

    /// True if a reply box on the page holds text you haven't sent. Reads only whether it's empty.
    static let unsentMessageScript = """
    for (const el of document.querySelectorAll('mws-message-compose textarea, mws-message-compose [contenteditable="true"], textarea')) {
      const text = 'value' in el && typeof el.value === 'string' ? el.value : el.textContent;
      if (text && text.trim().length > 0) return true;
    }
    return false;
    """

    /// For the app menu, e.g. "Updated by itself from 0.1.66 on Jan 2, 9:14 PM".
    static var lastAutoUpdateLine: String {
        guard let info = UserDefaults.standard.dictionary(forKey: lastAutoUpdateKey),
              let from = info["from"] as? String, let at = info["at"] as? Date else {
            return "No automatic updates yet"
        }
        let when = DateFormatter.localizedString(from: at, dateStyle: .medium, timeStyle: .short)
        return "Updated by itself from \(from) on \(when)"
    }
}
