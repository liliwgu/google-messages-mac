import AppKit

/// An icon in the menu bar with the unread count, so you can see the app is
/// still running (and receiving messages) after you close its window.
/// View > Show in Menu Bar turns it off.
final class MenuBarItem: NSObject, NSMenuDelegate {
    static let shared = MenuBarItem()
    private static let defaultsKey = "showMenuBarIcon"

    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    private var item: NSStatusItem?
    private var unread = 0
    private weak var target: AppDelegate?
    private let countItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    func install(target: AppDelegate) {
        self.target = target
        refresh()
    }

    func update(unread: Int) {
        self.unread = unread
        draw()
    }

    /// Shows or removes the icon to match the setting.
    func refresh() {
        if Self.isOn, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.menu = buildMenu()
            self.item = item
            draw()
        } else if !Self.isOn, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    private func draw() {
        guard let button = item?.button else { return }
        let symbol = unread > 0 ? "message.badge.filled.fill" : "message"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Messages for Web")
            ?? NSImage(systemSymbolName: "message", accessibilityDescription: "Messages for Web")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.title = unread > 0 ? " " + (unread > 99 ? "99+" : String(unread)) : ""
        button.toolTip = unread == 0 ? "Messages for Web: no unread messages"
            : "Messages for Web: \(unread) unread conversation\(unread == 1 ? "" : "s")"
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        countItem.isEnabled = false
        menu.addItem(countItem)
        menu.addItem(.separator())
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = target
            menu.addItem(i)
        }
        add("Open Messages", #selector(AppDelegate.showMainWindow(_:)))
        add("New Conversation", #selector(AppDelegate.newConversation(_:)))
        add("To-Do List", #selector(AppDelegate.showTodoList(_:)))
        menu.addItem(.separator())
        add("Require Touch ID", #selector(AppDelegate.toggleAppLock(_:)))
        add("Block Screenshots", #selector(AppDelegate.toggleScreenshotBlock(_:)))
        add("Hide This Icon", #selector(AppDelegate.toggleMenuBarIcon(_:)))
        add("Quit Messages for Web", #selector(AppDelegate.quitFromMenuBar(_:)))
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        countItem.title = unread == 0 ? "No unread messages"
            : "\(unread) unread conversation\(unread == 1 ? "" : "s")"
    }
}
