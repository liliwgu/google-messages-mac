import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var windowController: MainWindowController!
    private lazy var todoListController = TodoListWindowController { [weak self] item in
        self?.windowController.reveal(item)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        windowController = MainWindowController()
        TodoAutoBackup.start()
        NSApp.mainMenu = MainMenu.build(target: self)
        windowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let problem = TodoStore.shared.loadError {
            let alert = NSAlert()
            alert.messageText = "Couldn't read your to-do list"
            alert.informativeText = "A copy of the file was kept next to it, so nothing is lost.\n\n\(problem)"
            alert.runModal()
        }
    }

    // Closing the window keeps the app running so notifications keep arriving.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Clicking the Dock icon brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController.bringToFront()
        return true
    }

    // MARK: - Menu actions

    @objc func showMainWindow(_ sender: Any?) { windowController.bringToFront() }
    @objc func newConversation(_ sender: Any?) { windowController.newConversation() }
    @objc func toggleUnreadOnly(_ sender: Any?) { windowController.setUnreadOnly(!UnreadFilter.isOn) }
    @objc func togglePeekOnHover(_ sender: Any?) { windowController.setPeekOnHover(!PeekPreview.isOn) }
    @objc func toggleInlineMedia(_ sender: Any?) { windowController.setInlineMedia(!InlineMedia.isOn) }
    @objc func markUnread(_ sender: Any?) { windowController.markCurrentConversationUnread() }
    @objc func togglePin(_ sender: Any?) { windowController.togglePinCurrentConversation() }
    @objc func toggleTodo(_ sender: Any?) { windowController.toggleTodo(at: "hover") }
    @objc func showTodoList(_ sender: Any?) {
        todoListController.showWindow(nil)
        todoListController.window?.makeKeyAndOrderFront(nil)
    }
    @objc func exportTodos(_ sender: Any?) { TodoBackup.export(from: NSApp.keyWindow) }
    @objc func importTodos(_ sender: Any?) { TodoBackup.importBackup(into: NSApp.keyWindow) }
    @objc func setUpAutoBackup(_ sender: Any?) { TodoAutoBackup.setUp(from: NSApp.keyWindow) }
    @objc func backUpNow(_ sender: Any?) { TodoAutoBackup.backUpNow(reportTo: NSApp.keyWindow) }
    @objc func turnOffAutoBackup(_ sender: Any?) { TodoAutoBackup.turnOff(from: NSApp.keyWindow) }
    @objc func backupStatus(_ sender: Any?) {}
    @objc func reloadPage(_ sender: Any?) { windowController.webView.reload() }
    @objc func clearCacheAndReload(_ sender: Any?) { windowController.clearCacheAndReload() }
    @objc func zoomIn(_ sender: Any?) { windowController.setZoom(windowController.webView.pageZoom + 0.1) }
    @objc func zoomOut(_ sender: Any?) { windowController.setZoom(windowController.webView.pageZoom - 0.1) }
    @objc func actualSize(_ sender: Any?) { windowController.setZoom(1.0) }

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

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(backupStatus(_:)) {
            item.title = TodoAutoBackup.statusLine
            return false
        }
        if item.action == #selector(backUpNow(_:)) || item.action == #selector(turnOffAutoBackup(_:)) {
            return TodoAutoBackup.isOn
        }
        if item.action == #selector(setUpAutoBackup(_:)) {
            item.title = TodoAutoBackup.isOn ? "Change Automatic Backup\u{2026}" : "Turn On Automatic Backup\u{2026}"
        }
        if item.action == #selector(toggleUnreadOnly(_:)) {
            item.state = UnreadFilter.isOn ? .on : .off
        }
        if item.action == #selector(togglePeekOnHover(_:)) {
            item.state = PeekPreview.isOn ? .on : .off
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
