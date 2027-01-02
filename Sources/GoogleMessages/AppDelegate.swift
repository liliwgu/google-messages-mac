import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var windowController: MainWindowController!
    let updater = Updater()
    private lazy var todoListController = TodoListWindowController { [weak self] item in
        self?.windowController.reveal(item)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppLock.shared.start()
        windowController = MainWindowController()
        TodoAutoBackup.start()
        NSApp.mainMenu = MainMenu.build(target: self)
        MenuBarItem.shared.install(target: self)
        updater.hasUnsentMessage = { [weak self] reply in
            guard let webView = self?.windowController.webView else { return reply(false) }
            webView.callAsyncJavaScript(Updater.unsentMessageScript, arguments: [:], in: nil,
                                        in: UnreadFilter.world) { result in
                // If the page can't be asked, assume there's a draft and try again later.
                reply(((try? result.get()) as? Bool) ?? true)
            }
        }
        updater.start()
        // After a quiet restart for an update, reopen in the background instead of jumping in front of you.
        if UserDefaults.standard.bool(forKey: Updater.quietRelaunchKey) {
            UserDefaults.standard.removeObject(forKey: Updater.quietRelaunchKey)
            windowController.window?.orderBack(nil)
        } else {
            windowController.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(lockChanged(_:)),
                                               name: AppLock.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appActivated(_:)),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
        if let problem = TodoStore.shared.loadError {
            let alert = NSAlert()
            alert.messageText = "Couldn't read your to-do list"
            alert.informativeText = "A copy of the file was kept next to it, so nothing is lost.\n\n\(problem)"
            alert.runModal()
        }
    }

    // While locked, the To-Do list (which holds message text) is put away too.
    @objc private func lockChanged(_ note: Notification) {
        if AppLock.shared.isLocked { todoListController.window?.orderOut(nil) }
    }

    // Coming back to a locked app asks for Touch ID right away.
    @objc private func appActivated(_ note: Notification) {
        DispatchQueue.main.async { AppLock.shared.unlockOnReturn() }
    }

    // Closing the window keeps the app running so notifications keep arriving.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Clicking the Dock icon brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController.bringToFront()
        return true
    }

    // MARK: - Menu actions

    @objc func checkForUpdates(_ sender: Any?) { updater.checkForUpdates(sender) }
    @objc func installUpdateNow(_ sender: Any?) { updater.installUpdateNow(sender) }
    @objc func autoUpdateStatus(_ sender: Any?) {}
    @objc func showMainWindow(_ sender: Any?) { windowController.bringToFront() }
    @objc func newConversation(_ sender: Any?) { windowController.newConversation() }
    @objc func toggleUnreadOnly(_ sender: Any?) { windowController.setUnreadOnly(!UnreadFilter.isOn) }
    @objc func togglePeekOnHover(_ sender: Any?) { windowController.setPeekOnHover(!PeekPreview.isOn) }
    @objc func toggleInlineMedia(_ sender: Any?) { windowController.setInlineMedia(!InlineMedia.isOn) }
    @objc func markUnread(_ sender: Any?) { windowController.markCurrentConversationUnread() }
    @objc func togglePin(_ sender: Any?) { windowController.togglePinCurrentConversation() }
    @objc func react(_ sender: Any?) { windowController.react(at: "hover") }
    @objc func toggleTodo(_ sender: Any?) { windowController.toggleTodo(at: "hover") }
    @objc func showTodoList(_ sender: Any?) {
        todoListController.showWindow(nil)
        todoListController.window?.makeKeyAndOrderFront(nil)
    }
    @objc func exportTodos(_ sender: Any?) { TodoBackup.export(from: NSApp.keyWindow) }
    @objc func importTodos(_ sender: Any?) { TodoBackup.importBackup(into: NSApp.keyWindow) }
    @objc func toggleMenuBarIcon(_ sender: Any?) {
        MenuBarItem.isOn.toggle()
        MenuBarItem.shared.refresh()
    }
    @objc func quitFromMenuBar(_ sender: Any?) { NSApp.terminate(sender) }
    @objc func nextConversation(_ sender: Any?) { windowController.goToConversation(.next) }
    @objc func previousConversation(_ sender: Any?) { windowController.goToConversation(.previous) }
    @objc func goToConversationNumber(_ sender: NSMenuItem) { windowController.goToConversation(.index(sender.tag)) }
    @objc func setUpAutoBackup(_ sender: Any?) { TodoAutoBackup.setUp(from: NSApp.keyWindow) }
    @objc func backUpNow(_ sender: Any?) { TodoAutoBackup.backUpNow(reportTo: NSApp.keyWindow) }
    @objc func turnOffAutoBackup(_ sender: Any?) { TodoAutoBackup.turnOff(from: NSApp.keyWindow) }
    @objc func backupStatus(_ sender: Any?) {}
    @objc func copyUnreadReport(_ sender: Any?) {
        guard !AppLock.shared.isLocked else { return }  // chat names stay behind the lock
        let webView = windowController.webView
        LoadTiming.report(from: webView) { timing in
            UnreadFilter.report(from: webView) { unread in
                let text = timing.isEmpty ? unread : timing + "\n\n" + unread
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                let alert = NSAlert()
                alert.messageText = "Report copied"
                alert.informativeText = "Paste it into your chat with Claude. It lists how long the page took to load, chat names and which ones count as unread, but no message text."
                alert.runModal()
            }
        }
    }
    @objc func reloadPage(_ sender: Any?) { windowController.webView.reload() }
    @objc func clearCacheAndReload(_ sender: Any?) { windowController.clearCacheAndReload() }
    @objc func zoomIn(_ sender: Any?) { windowController.setZoom(windowController.webView.pageZoom + 0.1) }
    @objc func zoomOut(_ sender: Any?) { windowController.setZoom(windowController.webView.pageZoom - 0.1) }
    @objc func actualSize(_ sender: Any?) { windowController.setZoom(1.0) }

    @objc func forgetTrustedLinkSites(_ sender: Any?) {
        let count = LinkPrompt.trustedSites.count
        LinkPrompt.trustedSites = []
        let alert = NSAlert()
        alert.messageText = count == 0 ? "No websites were trusted" : "Links will ask before opening again"
        alert.informativeText = count == 0 ? "" : "Forgot \(count) website\(count == 1 ? "" : "s") you chose to always open."
        alert.runModal()
    }
    @objc func setNotificationPreview(_ sender: NSMenuItem) {
        NotificationBridge.preview = NotificationBridge.Preview(rawValue: sender.tag) ?? .nameOnly
    }
    @objc func toggleScreenshotBlock(_ sender: Any?) { ScreenCaptureBlock.isOn.toggle() }
    @objc func lockNow(_ sender: Any?) { AppLock.shared.lock() }
    @objc func toggleAppLock(_ sender: Any?) { AppLock.shared.setEnabled(!AppLock.shared.isEnabled) }
    @objc func setLockMinutes(_ sender: NSMenuItem) { AppLock.shared.minutes = sender.tag }

    @objc func toggleOpenAtLogin(_ sender: Any?) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at Login"
            alert.informativeText = "You can set it in System Settings > General > Login Items.\n\n\(error.localizedDescription)"
            alert.runModal()
        }
    }

    /// Actions that show or change messages, or the to-do list. Off while locked.
    private static let lockedActions: Set<Selector> = [
        #selector(newConversation(_:)), #selector(markUnread(_:)), #selector(togglePin(_:)),
        #selector(react(_:)), #selector(toggleTodo(_:)), #selector(showTodoList(_:)), #selector(exportTodos(_:)),
        #selector(importTodos(_:)), #selector(reloadPage(_:)), #selector(clearCacheAndReload(_:)),
        #selector(setUpAutoBackup(_:)), #selector(nextConversation(_:)), #selector(previousConversation(_:)),
        #selector(goToConversationNumber(_:)),
    ]

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(checkForUpdates(_:)) {
            return updater.canCheckForUpdates
        }
        if item.action == #selector(autoUpdateStatus(_:)) {
            item.title = Updater.lastAutoUpdateLine
            return false
        }
        if item.action == #selector(backupStatus(_:)) {
            item.title = TodoAutoBackup.statusLine
            return false
        }
        if item.action == #selector(copyUnreadReport(_:)) { return !AppLock.shared.isLocked }
        if item.action == #selector(backUpNow(_:)) || item.action == #selector(turnOffAutoBackup(_:)) {
            return TodoAutoBackup.isOn && !AppLock.shared.isLocked
        }
        if item.action == #selector(setUpAutoBackup(_:)) {
            item.title = TodoAutoBackup.isOn ? "Change Automatic Backup\u{2026}" : "Turn On Automatic Backup\u{2026}"
        }
        if item.action == #selector(setNotificationPreview(_:)) {
            item.state = NotificationBridge.preview.rawValue == item.tag ? .on : .off
        }
        if item.action == #selector(toggleScreenshotBlock(_:)) {
            item.state = ScreenCaptureBlock.isOn ? .on : .off
        }
        if item.action == #selector(toggleAppLock(_:)) {
            item.state = AppLock.shared.isEnabled ? .on : .off
        }
        if item.action == #selector(setLockMinutes(_:)) {
            item.state = AppLock.shared.minutes == item.tag ? .on : .off
            return AppLock.shared.isEnabled
        }
        if item.action == #selector(lockNow(_:)) {
            return AppLock.shared.isEnabled && !AppLock.shared.isLocked
        }
        if let action = item.action, Self.lockedActions.contains(action), AppLock.shared.isLocked {
            return false
        }
        if item.action == #selector(toggleUnreadOnly(_:)) {
            item.state = UnreadFilter.isOn ? .on : .off
        }
        if item.action == #selector(togglePeekOnHover(_:)) {
            item.state = PeekPreview.isOn ? .on : .off
        }
        if item.action == #selector(toggleMenuBarIcon(_:)), item.title == "Show in Menu Bar" {
            item.state = MenuBarItem.isOn ? .on : .off
        }
        if item.action == #selector(toggleInlineMedia(_:)) {
            item.state = InlineMedia.isOn ? .on : .off
        }
        if item.action == #selector(toggleOpenAtLogin(_:)) {
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
        return true
    }
}
