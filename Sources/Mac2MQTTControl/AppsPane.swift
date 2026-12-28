import Mac2MQTTCore
import SwiftUI

/// Which apps Home Assistant may start and whose state it may see, and which shortcuts it may run.
struct AppsPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                AppList(entries: $model.appEntries)
                    .frame(height: 300)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Footnote("Start: Home Assistant can open the app. Its selection has the order of this list.")
                    Footnote("Monitor: Home Assistant sees whether the app is running and whether it is in front. Apps you do not monitor are never named.")
                    Footnote("An app without a tick is not saved. It is gone from this list the next time you open the settings.")
                }
            }
            Section {
                ShortcutList(model: model)
            } header: {
                Text("Shortcuts")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Footnote("Home Assistant gets a button for each allowed shortcut, or with Text input a notify entity whose message the shortcut receives as its input.")
                    Footnote("A shortcut can run scripts and send data itself. Anyone who may write to your MQTT broker can run the shortcuts you allow here.")
                    Footnote("Run each shortcut once on this Mac first, so that macOS can ask for the permissions it needs.")
                }
            }
        }
        .formStyle(.grouped)
        .task { await model.loadShortcuts() }
    }
}

private struct ShortcutList: View {
    @Bindable var model: SettingsModel

    var body: some View {
        let rows = model.shortcutChoices
        // Not before the list is there: a table that grows while it appears makes AppKit warn about reentrant changes.
        if rows.isEmpty || model.shortcutsLoaded == nil {
            switch model.shortcutsLoaded {
            case nil: ProgressView().controlSize(.small)
            case true?: Text("There are no shortcuts on this Mac yet. Create them in the Shortcuts app.").foregroundStyle(.secondary)
            case false?: unreadable
            }
        } else {
            if model.shortcutsLoaded == false { unreadable }
            Table(rows) {
                TableColumn("Shortcut") { row in
                    HStack(spacing: 6) {
                        Text(verbatim: row.shortcut.title).lineLimit(1).truncationMode(.middle)
                        if row.missing {
                            Label("Not found", systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                                .help("This shortcut is no longer in the Shortcuts app.")
                        }
                    }
                }
                TableColumn("Allow") { row in
                    Toggle(isOn: Binding(get: { row.allowed }, set: { model.allow(row.shortcut, $0) })) { Text("Allow \(row.shortcut.title)") }
                        .labelsHidden()
                }
                .width(80)
                TableColumn("Text input") { row in
                    Toggle(isOn: Binding(get: { row.shortcut.takesText }, set: { model.setTextInput(row.shortcut, $0) })) {
                        Text("Text input for \(row.shortcut.title)")
                    }
                    .labelsHidden()
                    .disabled(!row.allowed)
                }
                .width(90)
            }
            .toggleStyle(.checkbox)
            .frame(height: 260)
        }
    }

    private var unreadable: some View {
        Label("The list of shortcuts could not be read. Open these settings again to retry.", systemImage: "exclamationmark.triangle")
    }
}

extension SettingsModel {
    var shortcutChoices: [ShortcutChoice] { ShortcutChoice.all(allowed: config.allowedShortcuts, available: availableShortcuts) }
    /// nil while loading, false if it failed.
    var shortcutsLoaded: Bool? { shortcutsAsked ? availableShortcuts != nil : nil }

    /// Only while the list is on screen; the names go nowhere else.
    func loadShortcuts() async {
        let list = await Task.detached { () -> [Shortcut]? in
            guard let answer = try? ToolRunner.run("/usr/bin/shortcuts", ["list", "--show-identifiers"], timeout: 10), answer.status == 0 else { return nil }
            return [Shortcut](listing: answer.output)
        }.value
        availableShortcuts = list
        shortcutsAsked = true
    }

    func allow(_ shortcut: Shortcut, _ allowed: Bool) {
        var list = config.allowedShortcuts.filter { $0.id.caseInsensitiveCompare(shortcut.id) != .orderedSame }
        if allowed { list.append(Shortcut(id: shortcut.id, name: shortcut.name)) }
        save(list)
    }

    func setTextInput(_ shortcut: Shortcut, _ on: Bool) {
        save(config.allowedShortcuts.map { entry in
            entry.id.caseInsensitiveCompare(shortcut.id) == .orderedSame ? Shortcut(id: entry.id, name: entry.name, input: on ? true : nil) : entry
        })
    }

    private func save(_ list: [Shortcut]) {
        config.shortcuts = list.isEmpty ? nil : list.renamed(after: availableShortcuts ?? [])
    }
}

/// The AppKit list with dragging, icons and the delete key.
private struct AppList: NSViewRepresentable {
    @Binding var entries: [AppEntry]

    func makeNSView(context: Context) -> AppListView {
        let view = AppListView()
        view.entries = entries
        view.onChange = { entries = $0 }
        return view
    }

    func updateNSView(_ view: AppListView, context: Context) {
        if view.entries != entries { view.entries = entries }
    }
}
