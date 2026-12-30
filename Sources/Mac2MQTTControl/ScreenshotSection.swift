import Mac2MQTTCore
import SwiftUI

/// Under Camera & Screenshot: whether Home Assistant gets pictures of the screen, and what they may show.
struct ScreenshotSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section {
            Toggle(isOn: $model.screenshot) {
                Text("Allow screenshots from Home Assistant")
                Text("Takes a picture when Home Assistant asks for one, not while the Mac is locked.")
            }
            Picker("Capture area", selection: $model.screenshotArea) {
                Text("Entire screen").tag(Screenshot.Area?.some(.screen))
                Text("App in front").tag(Screenshot.Area?.some(.frontApp))
                Text("Allowed apps only").tag(Screenshot.Area?.some(.allowedApps))
            }
            .disabled(!model.screenshot)
            if model.screenshot, model.screenshotArea == nil {
                Label("The capture area in the settings file is unknown, so there are no screenshots. Choose one here.", systemImage: "exclamationmark.triangle")
            } else if model.screenshot, model.screenshotArea == .allowedApps, model.config.screenshotApps.isEmpty {
                Label("No app is allowed yet, so there are no screenshots. Tick Screenshot for your apps under Apps & Shortcuts.", systemImage: "exclamationmark.triangle")
            }
        } header: {
            Text("Screenshot")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Footnote("Entire screen shows the main display. App in front shows only the front window of the active app. Allowed apps only shows their windows on the main display and leaves the rest black, even if another window covers them.")
                Footnote("Anyone with access to your MQTT broker can request the picture and see everything in it. It is not stored on the Mac or the broker.")
            }
        }
    }
}
