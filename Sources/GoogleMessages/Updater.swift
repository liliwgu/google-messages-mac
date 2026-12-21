import AppKit
import Sparkle

/// Automatic updates, using Sparkle (the standard Mac self-updater).
///
/// Every hour the app reads `appcast.xml` from the latest GitHub release (`SUFeedURL` in Info.plist).
/// When there's a newer build, Sparkle downloads it in the background and checks its EdDSA signature
/// against `SUPublicEDKey`. A build that isn't signed with the project's private key is thrown away.
///
/// Installing restarts the app, so it waits for a quiet moment: once the app has been in the
/// background for 10 minutes, the update is installed and the app reopens without coming to the front.
/// It's also installed whenever you quit, and Messages for Web > Check for Updates… installs it right away.
final class Updater: NSObject, SPUUpdaterDelegate {
    /// Set just before a quiet restart, so the relaunched app stays in the background.
    static let quietRelaunchKey = "RelaunchedForUpdate"
    private static let quietAfter: TimeInterval = 10 * 60

    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    private var installNow: (() -> Void)?
    private var timer: Timer?
    private var inactiveSince: Date?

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
    }

    @objc func checkForUpdates(_ sender: Any?) { controller.checkForUpdates(sender) }

    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    // MARK: - SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        installNow = immediateInstallHandler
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
