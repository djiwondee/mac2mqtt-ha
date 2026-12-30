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
                    Footnote("Screenshot: windows of the app can be in a screenshot when the capture area under Camera & Screenshot is Allowed apps only.")
                    Footnote("An app without a tick is not saved. It is gone from this list the next time you open the settings.")
                }
            }
            Section {
                ShortcutSection(model: model)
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

private struct ShortcutSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        if let rows = model.shortcutRows {
            if model.shortcutsUnreadable {
                Label("The list of shortcuts could not be read. Open these settings again to retry.", systemImage: "exclamationmark.triangle")
            } else if rows.isEmpty {
                Text("There are no shortcuts on this Mac yet. Create them in the Shortcuts app.").foregroundStyle(.secondary)
            }
            if !rows.isEmpty {
                ShortcutList(rows: rows, onChange: model.choose)
                    .frame(height: 300)
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

private struct ShortcutList: NSViewRepresentable {
    let rows: [ShortcutChoice]
    let onChange: ([ShortcutChoice]) -> Void

    func makeNSView(context: Context) -> ShortcutListView {
        let view = ShortcutListView()
        view.rows = rows
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ShortcutListView, context: Context) {
        if view.rows != rows { view.rows = rows }
    }
}

extension SettingsModel {
    /// Only while the list is on screen; the names go nowhere else.
    func loadShortcuts() async {
        let available = await Task.detached { () -> [Shortcut]? in
            guard let answer = try? ToolRunner.run("/usr/bin/shortcuts", ["list", "--show-identifiers"], timeout: 10), answer.status == 0 else { return nil }
            return [Shortcut](listing: answer.output)
        }.value
        shortcutsUnreadable = available == nil
        shortcutRows = ShortcutChoice.all(allowed: config.allowedShortcuts, available: available)
    }

    func choose(_ rows: [ShortcutChoice]) {
        shortcutRows = rows
        config.shortcuts = rows.allowed.isEmpty ? nil : rows.allowed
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
