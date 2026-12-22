import AppKit

/// The To-Do list window (Shift-Cmd-T): every message you marked "to do".
/// Tick the box when it's done; double-click a row to jump to the message.
final class TodoListWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private enum Filter: Int { case open, done, all }

    private let table = NSTableView()
    private let filterControl = NSSegmentedControl(labels: ["To Do", "Done", "All"], trackingMode: .selectOne,
                                                   target: nil, action: nil)
    private let emptyLabel = NSTextField(labelWithString: "")
    private var rows: [TodoItem] = []
    private let onReveal: (TodoItem) -> Void

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    init(onReveal: @escaping (TodoItem) -> Void) {
        self.onReveal = onReveal
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 420),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "To-Do List"
        window.minSize = NSSize(width: 480, height: 240)
        window.isReleasedWhenClosed = false
        ScreenCaptureBlock.apply(to: window)  // keep message text out of screenshots unless turned off
        window.setFrameAutosaveName("TodoListWindow")
        if !window.setFrameUsingName("TodoListWindow") { window.center() }
        super.init(window: window)
        buildUI()
        reloadRows()
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: TodoStore.didChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func column(_ id: String, _ title: String, width: CGFloat, cell: NSCell? = nil) -> NSTableColumn {
        let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        c.title = title
        c.width = width
        if let cell { c.dataCell = cell }
        return c
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let check = NSButtonCell()
        check.setButtonType(.switch)
        check.title = ""
        let doneColumn = column("done", "Done", width: 40, cell: check)
        doneColumn.headerToolTip = "Tick when it's done"
        doneColumn.minWidth = 40
        doneColumn.maxWidth = 40
        let textCell = NSTextFieldCell()
        textCell.lineBreakMode = .byTruncatingTail
        table.addTableColumn(doneColumn)
        table.addTableColumn(column("text", "Message", width: 330, cell: textCell.copy() as? NSCell))
        table.addTableColumn(column("sender", "From", width: 110, cell: textCell.copy() as? NSCell))
        table.addTableColumn(column("chat", "Chat", width: 110, cell: textCell.copy() as? NSCell))
        table.addTableColumn(column("added", "Added", width: 110, cell: textCell.copy() as? NSCell))
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 22
        table.target = self
        table.doubleAction = #selector(showInChat(_:))
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        filterControl.selectedSegment = Filter.open.rawValue
        filterControl.target = self
        filterControl.action = #selector(filterChanged(_:))

        func button(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: action)
            b.bezelStyle = .rounded
            return b
        }
        let showButton = button("Show in Chat", #selector(showInChat(_:)))
        let removeButton = button("Remove", #selector(removeSelected(_:)))
        let exportButton = button("Export\u{2026}", #selector(exportTodos(_:)))
        let importButton = button("Import\u{2026}", #selector(importTodos(_:)))
        exportButton.toolTip = "Save a password-protected copy for another Mac"

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [filterControl, spacer, importButton, exportButton, removeButton, showButton])
        bar.orientation = .horizontal
        bar.spacing = 8

        emptyLabel.alignment = .center
        emptyLabel.textColor = .secondaryLabelColor

        for v in [scroll, bar, emptyLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -40),
        ])
    }

    private var filter: Filter { Filter(rawValue: filterControl.selectedSegment) ?? .open }

    private func reloadRows() {
        let all = TodoStore.shared.items
        switch filter {
        case .open: rows = all.filter { !$0.done }.sorted { $0.createdAt > $1.createdAt }
        case .done: rows = all.filter { $0.done }.sorted { ($0.doneAt ?? $0.createdAt) > ($1.doneAt ?? $1.createdAt) }
        case .all: rows = all.sorted { $0.createdAt > $1.createdAt }
        }
        table.reloadData()
        emptyLabel.isHidden = !rows.isEmpty
        emptyLabel.stringValue = filter == .done
            ? "Nothing done yet."
            : "No to-dos. In a chat, rest the pointer on a message and click \u{201C}+ To do\u{201D}."
        let open = TodoStore.shared.openCount
        window?.title = open == 0 ? "To-Do List" : "To-Do List (\(open))"
    }

    @objc private func storeChanged() { reloadRows() }
    @objc private func filterChanged(_ sender: Any?) { reloadRows() }

    private var selectedItems: [TodoItem] {
        var indexes = table.selectedRowIndexes
        if indexes.isEmpty, table.clickedRow >= 0 { indexes = [table.clickedRow] }
        return indexes.compactMap { $0 < rows.count ? rows[$0] : nil }
    }

    @objc private func showInChat(_ sender: Any?) {
        guard let item = selectedItems.first else { return }
        onReveal(item)
    }

    @objc private func removeSelected(_ sender: Any?) {
        let items = selectedItems
        guard !items.isEmpty else { return }
        TodoStore.shared.remove(Set(items.map(\.id)))
    }

    @objc private func exportTodos(_ sender: Any?) { TodoBackup.export(from: window) }
    @objc private func importTodos(_ sender: Any?) { TodoBackup.importBackup(into: window) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { removeSelected(nil) } else { super.keyDown(with: event) }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, objectValueFor column: NSTableColumn?, row: Int) -> Any? {
        guard row < rows.count, let id = column?.identifier.rawValue else { return nil }
        let item = rows[row]
        switch id {
        case "done": return item.done ? NSControl.StateValue.on.rawValue : NSControl.StateValue.off.rawValue
        case "text": return item.text.replacingOccurrences(of: "\n", with: " ")
        case "sender": return item.sender
        case "chat": return item.conversationName
        case "added": return Self.dateFormatter.string(from: item.createdAt)
        default: return nil
        }
    }

    func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for column: NSTableColumn?, row: Int) {
        guard row < rows.count, column?.identifier.rawValue == "done" else { return }
        let on = (object as? Int) == NSControl.StateValue.on.rawValue
        TodoStore.shared.setDone(rows[row].id, on)
    }

    func tableView(_ tableView: NSTableView, shouldEdit column: NSTableColumn?, row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, toolTipFor cell: NSCell, rect: NSRectPointer, tableColumn: NSTableColumn?,
                   row: Int, mouseLocation: NSPoint) -> String {
        guard row < rows.count else { return "" }
        let item = rows[row]
        let when = item.messageTime.isEmpty ? "" : " \u{00B7} \(item.messageTime)"
        return "\(item.sender)\(when)\n\n\(item.text)"
    }
}
