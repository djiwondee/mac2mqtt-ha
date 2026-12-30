import AppKit
import Mac2MQTTCore
import UniformTypeIdentifiers

/// Editable list of apps with ticks for starting, monitoring and screenshots. The order is also the one
/// of the selection in Home Assistant.
final class AppListView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private static let dragType = NSPasteboard.PasteboardType("io.github.djiwondee.mac2mqtt-ha.app-row")

    private let table = DeletableTableView()
    private var addButton: NSButton!
    private var removeButton: NSButton!
    private var upButton: NSButton!
    private var downButton: NSButton!

    var entries: [AppEntry] = [] {
        didSet {
            if !tickChanging { table.reloadData() }
            updateButtons()
            if entries != oldValue { onChange?(entries) }
        }
    }
    /// After every change of the list, also by dragging or deleting.
    var onChange: (([AppEntry]) -> Void)?
    /// A new tick only redraws the name; reloading the table would take the keyboard focus away.
    private var tickChanging = false

    private enum Column: String, CaseIterable {
        case app, start, monitor, screenshot

        var title: String {
            switch self {
            case .app: String(localized: "App")
            case .start: String(localized: "Start")
            case .monitor: String(localized: "Monitor")
            case .screenshot: String(localized: "Screenshot")
            }
        }
    }

    init() {
        super.init(frame: .zero)

        for kind in Column.allCases {
            let column = NSTableColumn(identifier: .init(kind.rawValue))
            column.title = kind.title
            if kind == .app {
                column.resizingMask = .autoresizingMask
            } else {
                column.width = 90
                column.resizingMask = []
                column.headerCell.alignment = .center
            }
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.rowHeight = 22
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([Self.dragType])
        table.onDelete = { [weak self] in self?.removeSelected() }
        table.setAccessibilityLabel(String(localized: "Apps"))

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
        downButton.isEnabled = selected.last.map { $0 < entries.count - 1 } ?? false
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
        add(panel.urls)
    }

    /// Apps that are already on the list are only selected.
    func add(_ urls: [URL]) {
        var all = entries
        var rows = IndexSet()
        for url in urls {
            let new = AppEntry(name: InstalledApps.name(of: url), bundleID: Bundle(url: url)?.bundleIdentifier, start: true, monitor: false)
            if let row = all.firstIndex(where: { $0.isSameApp(as: new) }) {
                rows.insert(row)
            } else {
                all.append(new)
                rows.insert(all.count - 1)
            }
        }
        entries = all
        select(rows)
    }

    @objc func removeSelected() {
        let rows = table.selectedRowIndexes
        guard let first = rows.first else { return }
        var remaining = entries
        for row in rows.reversed() { remaining.remove(at: row) }
        entries = remaining
        // Select the next one, so that several can be deleted one after the other.
        select(entries.isEmpty ? [] : [min(first, entries.count - 1)])
    }

    @objc func moveSelectionUp() {
        guard let first = table.selectedRowIndexes.first, first > 0 else { return }
        move(table.selectedRowIndexes, before: first - 1)
    }

    @objc func moveSelectionDown() {
        guard let last = table.selectedRowIndexes.last, last < entries.count - 1 else { return }
        move(table.selectedRowIndexes, before: last + 2)
    }

    private func move(_ rows: IndexSet, before row: Int) {
        var reordered = entries
        let selection = reordered.move(rows, before: row)
        entries = reordered
        select(selection)
    }

    @objc private func tickChanged(_ sender: NSButton) {
        let row = table.row(for: sender), column = table.column(for: sender)
        guard entries.indices.contains(row), table.tableColumns.indices.contains(column) else { return }
        tickChanging = true
        switch Column(rawValue: table.tableColumns[column].identifier.rawValue) {
        case .start: entries[row].start = sender.state == .on
        case .monitor: entries[row].monitor = sender.state == .on
        case .screenshot: entries[row].screenshot = sender.state == .on
        default: break
        }
        tickChanging = false
        table.reloadData(forRowIndexes: [row], columnIndexes: [0])
    }

    // MARK: Tabelle

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        switch tableColumn.flatMap({ Column(rawValue: $0.identifier.rawValue) }) {
        case .start: return tick(entry.start, String(localized: "Start \(entry.name)"))
        case .monitor:
            let cell = tick(entry.monitor, String(localized: "Monitor \(entry.name)"), enabled: entry.bundleID != nil)
            if entry.bundleID == nil { cell.toolTip = String(localized: "This app was not found on this Mac, so it cannot be monitored.") }
            return cell
        case .screenshot:
            let cell = tick(entry.screenshot, String(localized: "Allow \(entry.name) in screenshots"), enabled: entry.bundleID != nil)
            if entry.bundleID == nil { cell.toolTip = String(localized: "This app was not found on this Mac, so it cannot be in a screenshot.") }
            return cell
        default: return nameCell(entry)
        }
    }

    private func tick(_ on: Bool, _ label: String, enabled: Bool = true) -> NSView {
        tickCell(on, label, enabled: enabled, target: self, action: #selector(tickChanged))
    }

    private func nameCell(_ entry: AppEntry) -> NSView {
        let cell = NSTableCellView()
        let icon = NSImageView(image: InstalledApps.icon(for: entry.bundleID ?? entry.name))
        let name = NSTextField(labelWithString: entry.name)
        name.font = .systemFont(ofSize: 12)
        name.lineBreakMode = .byTruncatingMiddle
        // Grey: not saved, see the note below the list.
        name.textColor = entry.isSaved ? .labelColor : .tertiaryLabelColor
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
}

/// A centred checkbox without a title; the label is for VoiceOver.
@MainActor func tickCell(_ on: Bool, _ label: String, enabled: Bool, target: AnyObject, action: Selector) -> NSView {
    let box = NSButton(checkboxWithTitle: "", target: target, action: action)
    box.state = on ? .on : .off
    box.isEnabled = enabled
    box.setAccessibilityLabel(label)
    box.translatesAutoresizingMaskIntoConstraints = false
    let cell = NSTableCellView()
    cell.addSubview(box)
    NSLayoutConstraint.activate([box.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                                 box.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
    return cell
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
