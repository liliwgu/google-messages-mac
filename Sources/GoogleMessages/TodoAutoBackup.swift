import AppKit
import Security

/// Automatic, password-protected backups of the to-do list to a folder you
/// pick, such as iCloud Drive, so the list survives if the Mac dies.
///
/// A backup is written a little while after the list changes. The file is the
/// same encrypted format as File > Export To-Dos, so File > Import To-Dos on a
/// new Mac reads it with the same password. The newest backup is always
/// "Messages To-Dos.mfwtodos"; one dated copy per week is kept as well (the
/// last four), in case a bad change gets backed up.
///
/// The password is kept in this Mac's Keychain (never synced, only readable
/// while you're logged in), and access to the folder is kept as a sandbox
/// bookmark, so the app can reach only that one folder.
enum TodoAutoBackup {
    private static let folderKey = "todoBackupFolderBookmark"
    private static let lastKey = "todoBackupLast"
    private static let keychainService = "com.liliwgu.google-messages-mac.todo-backup"
    private static let keychainAccount = "backup-password"
    static let latestName = "Messages To-Dos.\(TodoBackup.fileExtension)"
    private static let weeklyToKeep = 4

    private static var pending: DispatchWorkItem?
    private static let queue = DispatchQueue(label: "todo-auto-backup", qos: .utility)
    private static var warnedThisSession = false

    static var isOn: Bool { UserDefaults.standard.data(forKey: folderKey) != nil }

    static var lastBackup: Date? { UserDefaults.standard.object(forKey: lastKey) as? Date }

    /// Starts backing up after every change to the list.
    static func start() {
        NotificationCenter.default.addObserver(forName: TodoStore.didChange, object: nil, queue: .main) { _ in
            schedule()
        }
    }

    /// Backs up 30 seconds after the last change, so a burst of edits makes one backup.
    static func schedule(after delay: TimeInterval = 30) {
        guard isOn else { return }
        pending?.cancel()
        let work = DispatchWorkItem { backUpNow(reportTo: nil) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Setup

    /// Asks for a folder and a password, then makes the first backup.
    static func setUp(from window: NSWindow?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Back Up Here"
        panel.message = "Choose a folder for automatic to-do backups. A folder in iCloud Drive keeps them safe "
            + "if this Mac is lost."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        guard let password = TodoBackup.askPassword(
            title: "Protect the backups with a password",
            info: "You'll need this password to import the to-dos on a new Mac. Save it in your password manager "
                + "now: it's kept in this Mac's Keychain, which you won't have if the Mac is lost. "
                + "At least \(TodoBackup.minPasswordLength) characters.",
            confirm: true, in: window) else { return }
        do {
            let bookmark = try folder.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil,
                                                   relativeTo: nil)
            try savePassword(password)
            UserDefaults.standard.set(bookmark, forKey: folderKey)
        } catch {
            return TodoBackup.show("Couldn't turn on automatic backups", info: error.localizedDescription, in: window)
        }
        backUpNow(reportTo: window)
    }

    static func turnOff(from window: NSWindow?) {
        pending?.cancel()
        UserDefaults.standard.removeObject(forKey: folderKey)
        deletePassword()
        TodoBackup.show("Automatic backups are off",
                        info: "Backups already made are still in their folder.", in: window)
    }

    /// One line for the menu, such as "Last backup: Today 9:41".
    static var statusLine: String {
        guard isOn else { return "Automatic Backup: Off" }
        guard let last = lastBackup else { return "Automatic Backup: Not yet made" }
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return "Last Backup: \(f.string(from: last))"
    }

    // MARK: - Backing up

    /// Encrypts the list and writes it to the folder, off the main thread.
    /// With a window, reports the result; without one, warns once per session on failure.
    static func backUpNow(reportTo window: NSWindow?) {
        pending?.cancel()
        guard let password = password(), let bookmark = UserDefaults.standard.data(forKey: folderKey) else { return }
        let items = TodoStore.shared.items
        queue.async {
            let result = Result { try write(items, password: password, bookmark: bookmark) }
            DispatchQueue.main.async {
                switch result {
                case .success(let folderName):
                    UserDefaults.standard.set(Date(), forKey: lastKey)
                    if let window {
                        TodoBackup.show("Backed up \(items.count) to-do\(items.count == 1 ? "" : "s")",
                                        info: "Saved to \u{201C}\(folderName)\u{201D}. New changes are backed up automatically.",
                                        in: window)
                    }
                case .failure(let error):
                    if window != nil || !warnedThisSession {
                        warnedThisSession = true
                        TodoBackup.show("Couldn't back up your to-dos",
                                        info: "\(error.localizedDescription)\n\nChoose File > Automatic Backup… to pick the folder again.",
                                        in: window)
                    }
                }
            }
        }
    }

    private static func write(_ items: [TodoItem], password: String, bookmark: Data) throws -> String {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil,
                             bookmarkDataIsStale: &stale)
        guard folder.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileWriteNoPermission)
        }
        defer { folder.stopAccessingSecurityScopedResource() }
        if stale, let fresh = try? folder.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil,
                                                      relativeTo: nil) {
            DispatchQueue.main.async { UserDefaults.standard.set(fresh, forKey: folderKey) }
        }

        let data = try TodoBackup.encrypt(items, password: password)
        try data.write(to: folder.appendingPathComponent(latestName), options: [.atomic])

        // One dated copy per week, keeping the last few.
        let week = Calendar(identifier: .iso8601).dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
        let weekly = String(format: "Messages To-Dos %04d-W%02d.%@", week.yearForWeekOfYear ?? 0, week.weekOfYear ?? 0,
                            TodoBackup.fileExtension)
        try data.write(to: folder.appendingPathComponent(weekly), options: [.atomic])
        let fm = FileManager.default
        let olds = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        let dated = olds.filter { $0.hasPrefix("Messages To-Dos 20") && $0.hasSuffix("." + TodoBackup.fileExtension) }.sorted()
        for name in dated.dropLast(weeklyToKeep) {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
        return folder.lastPathComponent
    }

    // MARK: - Keychain

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: keychainService,
         kSecAttrAccount as String: keychainAccount]
    }

    private static func savePassword(_ password: String) throws {
        deletePassword()
        var query = baseQuery
        query[kSecValueData as String] = Data(password.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecAttrLabel as String] = "Messages for Web to-do backup password"
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "Couldn't save the password in the Keychain (\(status))."])
        }
    }

    private static func password() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func deletePassword() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}
