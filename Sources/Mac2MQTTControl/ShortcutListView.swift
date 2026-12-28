import AppKit
import Mac2MQTTCore

/// All shortcuts of this Mac with a search field, a tick to allow one and one for text input.
/// In AppKit, because a SwiftUI table inside a form does not scroll.
final class ShortcutListView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let search = NSSearchField()
    private let table = NSTableView()
    private let noMatch = NSTextField(labelWithString: String(localized: "No shortcut with this name"))
    /// Indices of the rows that match the search. The search never changes the rows themselves.
    private var shown: [Int] = []

    var rows: [ShortcutChoice] = [] {
        didSet { if !tickChanging { filter() } }
    }
    /// After every tick, with all rows, also the hidden ones.
    var onChange: (([ShortcutChoice]) -> Void)?
    private var tickChanging = false

    private enum Column: String, CaseIterable {
        case name, allow, text

        var title: String {
            switch self {
            case .name: String(localized: "Shortcut")
            case .allow: String(localized: "Allow")
            case .text: String(localized: "Text input")
            }
        }
    }

    init() {
        super.init(frame: .zero)
        for kind in Column.allCases {
            let column = NSTableColumn(identifier: .init(kind.rawValue))
            column.title = kind.title
            if kind == .name {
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
        table.usesAlternatingRowBackgroundColors = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(String(localized: "Shortcuts"))

        search.placeholderString = String(localized: "Search shortcuts")
        search.setAccessibilityLabel(String(localized: "Search shortcuts"))
        search.sendsSearchStringImmediately = true
        search.delegate = self
        noMatch.textColor = .secondaryLabelColor
        noMatch.isHidden = true

        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        for view in [search, scroll, noMatch] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: topAnchor),
            search.trailingAnchor.constraint(equalTo: trailingAnchor),
            search.widthAnchor.constraint(equalToConstant: 220),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            noMatch.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            noMatch.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func controlTextDidChange(_ notification: Notification) {
        filter()
        if !shown.isEmpty { table.scrollRowToVisible(0) }
    }

    private func filter() {
        shown = rows.indices.filter { rows[$0].matches(search.stringValue) }
        noMatch.isHidden = !shown.isEmpty
        table.reloadData()
    }

    @objc private func tickChanged(_ sender: NSButton) {
        let row = table.row(for: sender), column = table.column(for: sender)
        guard shown.indices.contains(row), table.tableColumns.indices.contains(column) else { return }
        // Without reloading the table, which would take the keyboard focus away.
        tickChanging = true
        defer { tickChanging = false }
        if table.tableColumns[column].identifier.rawValue == Column.allow.rawValue {
            rows[shown[row]].allowed = sender.state == .on
            table.reloadData(forRowIndexes: [row], columnIndexes: [table.column(withIdentifier: .init(Column.text.rawValue))])
        } else {
            rows[shown[row]].shortcut.input = sender.state == .on ? true : nil
        }
        onChange?(rows)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let choice = rows[shown[row]], title = choice.shortcut.title
        switch tableColumn.flatMap({ Column(rawValue: $0.identifier.rawValue) }) {
        case .allow: return tickCell(choice.allowed, String(localized: "Allow \(title)"), enabled: true, target: self, action: #selector(tickChanged))
        case .text:
            return tickCell(choice.shortcut.takesText, String(localized: "Text input for \(title)"), enabled: choice.allowed,
                            target: self, action: #selector(tickChanged))
        default: return nameCell(choice)
        }
    }

    private func nameCell(_ choice: ShortcutChoice) -> NSView {
        let name = NSTextField(labelWithString: choice.shortcut.title)
        name.font = .systemFont(ofSize: 12)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [name])
        stack.spacing = 6
        if choice.missing {
            let mark = NSTextField(labelWithString: "⚠︎ " + String(localized: "Not found"))
            mark.font = .systemFont(ofSize: 11)
            mark.textColor = .systemOrange
            mark.toolTip = String(localized: "This shortcut is no longer in the Shortcuts app.")
            stack.addArrangedSubview(mark)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.textField = name
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }
}
