import Mac2MQTTCore
import SwiftUI

/// Which apps Home Assistant may start and whose state it may see.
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
        }
        .formStyle(.grouped)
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
