import Foundation

/// One message you marked "to do".
///
/// Google Messages has no to-do marks, so these are kept by this app. The
/// message text is copied here so the To-Do list still makes sense after the
/// chat scrolls away or the Mac is replaced.
struct TodoItem: Codable, Equatable {
    var id: UUID
    var conversationID: String
    var messageID: String
    var conversationName: String
    var sender: String
    var text: String
    var messageTime: String
    var createdAt: Date
    var done: Bool
    var doneAt: Date?

    static let maxText = 4000
    static let maxField = 300

    /// Builds an item from what the page sent, with every field length-capped.
    init?(conversationID: String, messageID: String, conversationName: String,
          sender: String, text: String, messageTime: String) {
        func cap(_ s: String, _ n: Int) -> String { String(s.prefix(n)) }
        guard !conversationID.isEmpty, conversationID.count <= Self.maxField,
              !messageID.isEmpty, messageID.count <= Self.maxField else { return nil }
        self.id = UUID()
        self.conversationID = conversationID
        self.messageID = messageID
        self.conversationName = cap(conversationName, Self.maxField)
        self.sender = cap(sender, Self.maxField)
        self.text = cap(text, Self.maxText)
        self.messageTime = cap(messageTime, Self.maxField)
        self.createdAt = Date()
        self.done = false
        self.doneAt = nil
    }

    func isSameMessage(_ other: TodoItem) -> Bool {
        conversationID == other.conversationID && messageID == other.messageID
    }
}

/// Keeps the to-do list in a file inside the app's sandbox container
/// (~/Library/Containers/<app>/Data/Library/Application Support/Messages for Web/todos.json),
/// readable only by your user account. Migration Assistant and Time Machine
/// carry it to a new Mac; File > Export To-Dos makes a password-protected copy too.
final class TodoStore {
    static let shared = TodoStore()
    static let didChange = Notification.Name("TodoStoreDidChange")

    private(set) var items: [TodoItem] = []
    private(set) var loadError: String?

    let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Messages for Web", isDirectory: true)
            .appendingPathComponent("todos.json")
    }()

    private init() { load() }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            items = try Self.decoder.decode([TodoItem].self, from: data)
        } catch {
            // Never overwrite a file we couldn't read: keep a copy aside first.
            loadError = error.localizedDescription
            let aside = fileURL.deletingLastPathComponent()
                .appendingPathComponent("todos-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: aside)
        }
    }

    private func save() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try Self.encoder.encode(items).write(to: fileURL, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            NSLog("Couldn't save to-dos: \(error.localizedDescription)")
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: - Queries

    /// Message ids in a conversation that are marked and not yet done.
    func openMessageIDs(in conversationID: String) -> [String] {
        items.filter { $0.conversationID == conversationID && !$0.done }.map(\.messageID)
    }

    var openCount: Int { items.filter { !$0.done }.count }

    func item(withID id: UUID) -> TodoItem? { items.first { $0.id == id } }

    // MARK: - Changes

    /// Marks a message "to do", or clears the mark if it's already open.
    /// A message whose to-do was done is opened again. Returns true if the
    /// message is now an open to-do.
    @discardableResult
    func toggle(_ new: TodoItem) -> Bool {
        if let i = items.firstIndex(where: { $0.isSameMessage(new) }) {
            if items[i].done {
                items[i].done = false
                items[i].doneAt = nil
                save()
                return true
            }
            items.remove(at: i)
            save()
            return false
        }
        items.append(new)
        save()
        return true
    }

    func setDone(_ id: UUID, _ done: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].done != done else { return }
        items[i].done = done
        items[i].doneAt = done ? Date() : nil
        save()
    }

    func remove(_ ids: Set<UUID>) {
        let before = items.count
        items.removeAll { ids.contains($0.id) }
        if items.count != before { save() }
    }

    /// Adds items from a backup, skipping messages that are already in the list.
    /// Returns how many were added.
    func merge(_ incoming: [TodoItem]) -> Int {
        var added = 0
        for item in incoming where !items.contains(where: { $0.isSameMessage(item) || $0.id == item.id }) {
            items.append(item)
            added += 1
        }
        if added > 0 { save() }
        return added
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
