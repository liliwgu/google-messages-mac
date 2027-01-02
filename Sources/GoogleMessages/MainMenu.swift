import AppKit

/// Menu bar with standard Mac shortcuts.
enum MainMenu {
    static func build(target: AppDelegate) -> NSMenu {
        let main = NSMenu()
        let appName = "Messages for Web"

        func item(_ title: String, _ action: Selector, _ key: String, _ mods: NSEvent.ModifierFlags = .command,
                  target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = target
            return i
        }
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
            return menu
        }

        _ = submenu(appName, [
            item("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            item("Check for Updates\u{2026}", #selector(AppDelegate.checkForUpdates(_:)), "", target: target),
            item("No automatic updates yet", #selector(AppDelegate.autoUpdateStatus(_:)), "", target: target),
            .separator(),
            item("Open at Login", #selector(AppDelegate.toggleOpenAtLogin(_:)), "", target: target),
            item("Ask Before Opening Every Link Again", #selector(AppDelegate.forgetTrustedLinkSites(_:)), "", target: target),
            notificationPreviewItem(target: target),
            .separator(),
            item("Lock Now", #selector(AppDelegate.lockNow(_:)), "l", target: target),
            item("Require Touch ID", #selector(AppDelegate.toggleAppLock(_:)), "", target: target),
            item("Block Screenshots", #selector(AppDelegate.toggleScreenshotBlock(_:)), "", target: target),
            lockAfterItem(target: target),
            .separator(),
            item("Hide \(appName)", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""),
            .separator(),
            item("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q"),
        ])

        _ = submenu("File", [
            item("New Conversation", #selector(AppDelegate.newConversation(_:)), "n", target: target),
            item("Mark as Unread", #selector(AppDelegate.markUnread(_:)), "u", target: target),
            item("Pin or Unpin Conversation", #selector(AppDelegate.togglePin(_:)), "p", target: target),
            item("React to Message Under Pointer", #selector(AppDelegate.react(_:)), "e", target: target),
            item("Add Message Under Pointer to To-Do List", #selector(AppDelegate.toggleTodo(_:)), "t", target: target),
            .separator(),
            item("Export To-Dos\u{2026}", #selector(AppDelegate.exportTodos(_:)), "", target: target),
            item("Import To-Dos\u{2026}", #selector(AppDelegate.importTodos(_:)), "", target: target),
            .separator(),
            item("Automatic Backup: Off", #selector(AppDelegate.backupStatus(_:)), "", target: target),
            item("Turn On Automatic Backup\u{2026}", #selector(AppDelegate.setUpAutoBackup(_:)), "", target: target),
            item("Back Up To-Dos Now", #selector(AppDelegate.backUpNow(_:)), "", target: target),
            item("Turn Off Automatic Backup", #selector(AppDelegate.turnOffAutoBackup(_:)), "", target: target),
            .separator(),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ])

        _ = submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])

        _ = submenu("View", [
            item("Show Unread Only", #selector(AppDelegate.toggleUnreadOnly(_:)), "u", [.command, .shift], target: target),
            item("Preview on Hover", #selector(AppDelegate.togglePeekOnHover(_:)), "", target: target),
            item("Show Media Inline", #selector(AppDelegate.toggleInlineMedia(_:)), "", target: target),
            item("Show in Menu Bar", #selector(AppDelegate.toggleMenuBarIcon(_:)), "", target: target),
            .separator(),
            item("Reload", #selector(AppDelegate.reloadPage(_:)), "r", target: target),
            item("Clear Cache and Reload", #selector(AppDelegate.clearCacheAndReload(_:)), "r", [.command, .shift], target: target),
            .separator(),
            item("Actual Size", #selector(AppDelegate.actualSize(_:)), "0", target: target),
            item("Zoom In", #selector(AppDelegate.zoomIn(_:)), "=", target: target),
            item("Zoom Out", #selector(AppDelegate.zoomOut(_:)), "-", target: target),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])

        let numbered: [NSMenuItem] = (1...9).map { n in
            let i = item("Conversation \(n)", #selector(AppDelegate.goToConversationNumber(_:)), String(n), target: target)
            i.tag = n - 1
            return i
        }
        _ = submenu("Go", [
            item("Next Conversation", #selector(AppDelegate.nextConversation(_:)), "]", target: target),
            item("Previous Conversation", #selector(AppDelegate.previousConversation(_:)), "[", target: target),
            .separator(),
        ] + numbered)

        let windowMenu = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Messages", #selector(AppDelegate.showMainWindow(_:)), "0", [.command, .option], target: target),
            item("To-Do List", #selector(AppDelegate.showTodoList(_:)), "t", [.command, .shift], target: target),
        ])
        NSApp.windowsMenu = windowMenu

        let helpMenu = submenu("Help", [
            item("Copy Unread Tab Report", #selector(AppDelegate.copyUnreadReport(_:)), "", target: target),
        ])
        NSApp.helpMenu = helpMenu

        return main
    }

    /// "Notification Previews" submenu: how much of a new message notifications show.
    private static func notificationPreviewItem(target: AppDelegate) -> NSMenuItem {
        let menu = NSMenu(title: "Notification Previews")
        for preview in NotificationBridge.Preview.allCases {
            let i = NSMenuItem(title: preview.title, action: #selector(AppDelegate.setNotificationPreview(_:)),
                               keyEquivalent: "")
            i.tag = preview.rawValue
            i.target = target
            menu.addItem(i)
        }
        let holder = NSMenuItem(title: "Notification Previews", action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    /// "Lock After" submenu: how long the app may sit unused before it locks.
    private static func lockAfterItem(target: AppDelegate) -> NSMenuItem {
        let menu = NSMenu(title: "Lock After")
        for minutes in AppLock.minuteChoices {
            let title: String
            switch minutes {
            case AppLock.onlyAtLaunch: title = "Only When the App Opens"
            case 0: title = "When Mac Sleeps or Locks"
            case 60: title = "1 Hour"
            case 1: title = "1 Minute"
            default: title = "\(minutes) Minutes"
            }
            let i = NSMenuItem(title: title, action: #selector(AppDelegate.setLockMinutes(_:)), keyEquivalent: "")
            i.tag = minutes
            i.target = target
            menu.addItem(i)
        }
        let holder = NSMenuItem(title: "Lock After", action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }
}
