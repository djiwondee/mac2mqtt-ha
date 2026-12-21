import AppKit
import Mac2MQTTCore
import UniformTypeIdentifiers

/// Bearbeitbare Liste der erlaubten Apps. Die Reihenfolge ist auch die der Auswahl in Home Assistant.
final class AppListView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private static let dragType = NSPasteboard.PasteboardType("io.github.djiwondee.mac2mqtt-ha.app-row")

    private let table = DeletableTableView()
    private var addButton: NSButton!
    private var removeButton: NSButton!
    private var upButton: NSButton!
    private var downButton: NSButton!

    var apps: [String] = [] {
        didSet {
            table.reloadData(); updateButtons()
            if apps != oldValue { onChange?(apps) }
        }
    }
    /// Nach jeder Änderung der Liste, auch durch Ziehen oder Löschen.
    var onChange: (([String]) -> Void)?

    init() {
        super.init(frame: .zero)

        let column = NSTableColumn(identifier: .init("app"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 22
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([Self.dragType])
        table.onDelete = { [weak self] in self?.removeSelected() }
        table.setAccessibilityLabel(String(localized: "Apps that may be started"))

        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.documentView = table

        addButton = button("plus", String(localized: "Add app"), #selector(chooseApps))
        removeButton = button("minus", String(localized: "Remove selected apps"), #selector(removeSelected))
        upButton = button("chevron.up", String(localized: "Move up"), #selector(moveSelectionUp))
        downButton = button("chevron.down", String(localized: "Move down"), #selector(moveSelectionDown))
        let buttons = NSStackView(views: [addButton, removeButton, upButton, downButton])
        buttons.spacing = 4
        buttons.setCustomSpacing(16, after: removeButton)

        for view in [scroll, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.heightAnchor.constraint(equalToConstant: 116),
            buttons.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        updateButtons()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func button(_ symbol: String, _ help: String, _ action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: help) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.bezelStyle = .smallSquare
        button.toolTip = help
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return button
    }

    private func updateButtons() {
        let selected = table.selectedRowIndexes
        removeButton.isEnabled = !selected.isEmpty
        upButton.isEnabled = selected.first.map { $0 > 0 } ?? false
        downButton.isEnabled = selected.last.map { $0 < apps.count - 1 } ?? false
    }

    private func select(_ rows: IndexSet) {
        table.selectRowIndexes(rows, byExtendingSelection: false)
        if let first = rows.first { table.scrollRowToVisible(first) }
        updateButtons()
    }

    // MARK: Bearbeiten

    @objc private func chooseApps() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add")
        guard panel.runModal() == .OK else { return }
        add(names: panel.urls.map { $0.deletingPathExtension().lastPathComponent })
    }

    func add(names: [String]) {
        let new = names.filter { name in !apps.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
        guard !new.isEmpty else { return }
        apps += new
        select(IndexSet(integersIn: (apps.count - new.count)..<apps.count))
    }

    @objc func removeSelected() {
        let rows = table.selectedRowIndexes
        guard let first = rows.first else { return }
        var remaining = apps
        for row in rows.reversed() { remaining.remove(at: row) }
        apps = remaining
        // Den Nachrücker auswählen, damit sich mehrere nacheinander löschen lassen.
        select(apps.isEmpty ? [] : [min(first, apps.count - 1)])
    }

    @objc func moveSelectionUp() {
        guard let first = table.selectedRowIndexes.first, first > 0 else { return }
        move(table.selectedRowIndexes, before: first - 1)
    }

    @objc func moveSelectionDown() {
        guard let last = table.selectedRowIndexes.last, last < apps.count - 1 else { return }
        move(table.selectedRowIndexes, before: last + 2)
    }

    private func move(_ rows: IndexSet, before row: Int) {
        var reordered = apps
        let selection = reordered.move(rows, before: row)
        apps = reordered
        select(selection)
    }

    // MARK: Tabelle

    func numberOfRows(in tableView: NSTableView) -> Int { apps.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let icon = NSImageView(image: Self.icon(for: apps[row]))
        let name = NSTextField(labelWithString: apps[row])
        name.font = .systemFont(ofSize: 12)
        name.lineBreakMode = .byTruncatingMiddle
        cell.textField = name
        cell.imageView = icon
        for view in [icon, name] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            name.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.dragType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        info.draggingSource as? NSTableView === table && dropOperation == .above ? .move : []
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        let rows = (info.draggingPasteboard.pasteboardItems ?? [])
            .compactMap { $0.string(forType: Self.dragType) }.compactMap(Int.init)
        guard !rows.isEmpty else { return false }
        move(IndexSet(rows), before: row)
        return true
    }

    /// Einträge sind Name, Bundle-ID oder Pfad; ohne Treffer erscheint das allgemeine App-Symbol.
    private static func icon(for entry: String) -> NSImage {
        let workspace = NSWorkspace.shared
        if entry.hasPrefix("/"), FileManager.default.fileExists(atPath: entry) { return workspace.icon(forFile: entry) }
        if let url = workspace.urlForApplication(withBundleIdentifier: entry) { return workspace.icon(forFile: url.path) }
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications",
                       "/System/Applications/Utilities", "\(NSHomeDirectory())/Applications"]
        let path = folders.map { "\($0)/\(entry).app" }.first { FileManager.default.fileExists(atPath: $0) }
        // Safari ist in /Applications nur ein Verweis und bekäme sonst einen Pfeil ins Symbol.
        return path.map { workspace.icon(forFile: URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) } ?? workspace.icon(for: .application)
    }
}

/// Löscht die Auswahl auch mit der Rückschritt- oder Entfernen-Taste.
private final class DeletableTableView: NSTableView {
    var onDelete: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.specialKey == .delete || event.specialKey == .deleteForward || event.specialKey == .backspace {
            onDelete?()
        } else {
            super.keyDown(with: event)
        }
    }
}
