import AppKit
import CommonCrypto
import CryptoKit
import Security

/// Password-protected backup of the to-do list, for moving to a new Mac.
///
/// The file is encrypted with AES-256-GCM. The key comes from your password
/// through PBKDF2-SHA256 with a random salt and 600,000 rounds, so the file is
/// useless without the password. The password is never stored anywhere.
enum TodoBackup {
    static let fileExtension = "mfwtodos"
    private static let format = "messages-for-web-todos"
    private static let iterations = 600_000
    static let minPasswordLength = 8

    struct Envelope: Codable {
        var format: String
        var version: Int
        var kdf: String
        var iterations: Int
        var salt: String     // base64
        var sealed: String   // base64 of AES-GCM nonce + ciphertext + tag
    }

    enum BackupError: LocalizedError {
        case notABackup, wrongPassword, keyDerivation
        var errorDescription: String? {
            switch self {
            case .notABackup: return "This file isn't a Messages for Web to-do backup."
            case .wrongPassword: return "The password is wrong, or the file was damaged."
            case .keyDerivation: return "Couldn't prepare the encryption key."
            }
        }
    }

    static func encrypt(_ items: [TodoItem], password: String) throws -> Data {
        var salt = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt) == errSecSuccess else {
            throw BackupError.keyDerivation
        }
        let key = try deriveKey(password, salt: Data(salt), iterations: iterations)
        let plain = try TodoStore.encoder.encode(items)
        guard let sealed = try AES.GCM.seal(plain, using: key, authenticating: Data(format.utf8)).combined else {
            throw BackupError.keyDerivation
        }
        let envelope = Envelope(format: format, version: 1, kdf: "PBKDF2-SHA256", iterations: iterations,
                                salt: Data(salt).base64EncodedString(), sealed: sealed.base64EncodedString())
        return try TodoStore.encoder.encode(envelope)
    }

    static func decrypt(_ data: Data, password: String) throws -> [TodoItem] {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.format == format, envelope.version == 1, envelope.kdf == "PBKDF2-SHA256",
              (100_000...10_000_000).contains(envelope.iterations),
              let salt = Data(base64Encoded: envelope.salt),
              let sealed = Data(base64Encoded: envelope.sealed) else {
            throw BackupError.notABackup
        }
        let key = try deriveKey(password, salt: salt, iterations: envelope.iterations)
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key, authenticating: Data(format.utf8)) else {
            throw BackupError.wrongPassword
        }
        guard let items = try? TodoStore.decoder.decode([TodoItem].self, from: plain) else {
            throw BackupError.notABackup
        }
        // Apply the same length limits as items made in the app.
        return items.filter {
            !$0.conversationID.isEmpty && $0.conversationID.count <= TodoItem.maxField
                && !$0.messageID.isEmpty && $0.messageID.count <= TodoItem.maxField
        }.map { item in
            var c = item
            c.text = String(c.text.prefix(TodoItem.maxText))
            c.conversationName = String(c.conversationName.prefix(TodoItem.maxField))
            c.sender = String(c.sender.prefix(TodoItem.maxField))
            c.messageTime = String(c.messageTime.prefix(TodoItem.maxField))
            return c
        }
    }

    private static func deriveKey(_ password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let passwordBytes = Array(password.utf8)
        guard !passwordBytes.isEmpty else { throw BackupError.wrongPassword }
        var derived = [UInt8](repeating: 0, count: 32)
        let status = passwordBytes.withUnsafeBufferPointer { pw in
            salt.withUnsafeBytes { s in
                pw.baseAddress!.withMemoryRebound(to: CChar.self, capacity: max(pw.count, 1)) { pwPtr in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                         pwPtr, pw.count,
                                         s.bindMemory(to: UInt8.self).baseAddress!, salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations),
                                         &derived, derived.count)
                }
            }
        }
        guard Int(status) == Int(kCCSuccess) else { throw BackupError.keyDerivation }
        defer { derived.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        return SymmetricKey(data: derived)
    }

    // MARK: - Export and import, with the standard Mac dialogs

    static func export(from window: NSWindow?) {
        let items = TodoStore.shared.items
        guard !items.isEmpty else {
            return show("There are no to-dos to export yet.", info: "", in: window)
        }
        guard let password = askPassword(
            title: "Protect the backup with a password",
            info: "You'll need this password to import the to-dos on another Mac. It isn't saved anywhere, "
                + "so keep it somewhere safe, like your password manager. At least \(minPasswordLength) characters.",
            confirm: true, in: window) else { return }

        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Messages To-Dos.\(fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try encrypt(items, password: password)
            try data.write(to: url, options: [.atomic])
            show("Exported \(items.count) to-do\(items.count == 1 ? "" : "s")",
                 info: "Saved to \(url.lastPathComponent). To use it on a new Mac, open the app there and choose "
                    + "File > Import To-Dos.", in: window)
        } catch {
            show("Couldn't export the to-dos", info: error.localizedDescription, in: window)
        }
    }

    static func importBackup(into window: NSWindow?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a to-do backup (.\(fileExtension)) made with File > Export To-Dos."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), data.count < 50_000_000 else {
            return show("Couldn't read that file", info: "", in: window)
        }
        guard let password = askPassword(title: "Enter the backup's password",
                                         info: "This is the password you chose when you exported the to-dos.",
                                         confirm: false, in: window) else { return }
        do {
            let items = try decrypt(data, password: password)
            let added = TodoStore.shared.merge(items)
            show("Imported \(added) to-do\(added == 1 ? "" : "s")",
                 info: added < items.count ? "\(items.count - added) were already in your list." : "", in: window)
        } catch {
            show("Couldn't import the to-dos", info: error.localizedDescription, in: window)
        }
    }

    private static func askPassword(title: String, info: String, confirm: Bool, in window: NSWindow?) -> String? {
        var message = info
        while true {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            let first = NSSecureTextField(frame: NSRect(x: 0, y: confirm ? 30 : 0, width: 260, height: 24))
            first.placeholderString = "Password"
            let second = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            second.placeholderString = "Repeat password"
            let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: confirm ? 54 : 24))
            box.addSubview(first)
            if confirm { box.addSubview(second) }
            alert.accessoryView = box
            alert.window.initialFirstResponder = first
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let password = first.stringValue
            if confirm && password.count < minPasswordLength {
                message = "The password needs at least \(minPasswordLength) characters."
            } else if confirm && password != second.stringValue {
                message = "The two passwords don't match. Try again."
            } else if password.isEmpty {
                message = info
            } else {
                return password
            }
        }
    }

    private static func show(_ title: String, info: String, in window: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        alert.runModal()
    }
}
