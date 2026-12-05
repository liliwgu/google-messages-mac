import AppKit

/// Shows the unread count from the page title, e.g. "(3) Messages", on the Dock icon.
enum DockBadge {
    static func update(fromTitle title: String) {
        NSApp.dockTile.badgeLabel = unreadCount(in: title).map { $0 > 99 ? "99+" : String($0) }
    }

    static func unreadCount(in title: String) -> Int? {
        guard let open = title.firstIndex(of: "("),
              let close = title[open...].firstIndex(of: ")"),
              let n = Int(title[title.index(after: open)..<close]),
              n > 0
        else { return nil }
        return n
    }
}
