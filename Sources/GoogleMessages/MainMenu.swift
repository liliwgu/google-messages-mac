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
            .separator(),
            item("Open at Login", #selector(AppDelegate.toggleOpenAtLogin(_:)), "", target: target),
            notificationPreviewItem(target: target),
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
            item("Add Message Under Pointer to To-Do List", #selector(AppDelegate.toggleTodo(_:)), "t", target: target),
            .separator(),
            item("Export To-Dos\u{2026}", #selector(AppDelegate.exportTodos(_:)), "", target: target),
            item("Import To-Dos\u{2026}", #selector(AppDelegate.importTodos(_:)), "", target: target),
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

        let windowMenu = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Messages", #selector(AppDelegate.showMainWindow(_:)), "1", target: target),
            item("To-Do List", #selector(AppDelegate.showTodoList(_:)), "t", [.command, .shift], target: target),
        ])
        NSApp.windowsMenu = windowMenu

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
}
