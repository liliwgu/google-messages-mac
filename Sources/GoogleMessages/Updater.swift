import AppKit
import Sparkle

/// Automatic updates, using Sparkle (the standard Mac self-updater).
///
/// Every 10 minutes the app reads `appcast.xml` from the latest GitHub release (`SUFeedURL` in Info.plist).
/// When there's a newer build, Sparkle downloads it in the background and checks its EdDSA signature
/// against `SUPublicEDKey`. A build that isn't signed with the project's private key is thrown away.
///
/// Installing restarts the app, so it never happens while you're using it. When an update is ready,
/// an "Update" pill shows in the title bar: click it to restart into the new version now. Otherwise,
/// once the app has been in the background for 10 minutes, the update is installed and the app reopens
/// without coming to the front. It's also installed whenever you quit.
final class Updater: NSObject, SPUUpdaterDelegate {
    /// Set just before a quiet restart, so the relaunched app stays in the background.
    static let quietRelaunchKey = "RelaunchedForUpdate"
    private static let quietAfter: TimeInterval = 10 * 60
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
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.installIfQuiet()
        }
        installIfQuiet()
        return true
    }

    private func installIfQuiet() {
        guard let install = installNow, !NSApp.isActive,
              let since = inactiveSince, Date().timeIntervalSince(since) >= Self.quietAfter else { return }
        installNow = nil
        timer?.invalidate()
        timer = nil
        UserDefaults.standard.set(true, forKey: Self.quietRelaunchKey)
        install()
    }
}
