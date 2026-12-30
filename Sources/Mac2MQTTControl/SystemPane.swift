import Mac2MQTTCore
import SwiftUI

/// What Home Assistant sees of the system itself: macOS updates and Time Machine; and waking it.
struct SystemPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $model.softwareUpdates) {
                    Text("Show macOS updates in Home Assistant")
                    Text("Home Assistant lists them with its own updates and shows how many are pending.")
                }
            } header: {
                Text("macOS updates")
            } footer: {
                Footnote("Install in Home Assistant only opens Software Update on this Mac and shows a notification. Nothing is installed until you confirm it here.")
            }
            Section {
                Toggle(isOn: $model.timeMachine) {
                    Text("Show Time Machine in Home Assistant")
                    Text("Whether a backup is running, its phase and progress, and when the last run ended.")
                }
                if model.hasBackupDisk == false {
                    Label("Time Machine has no backup disk on this Mac. Home Assistant gets these entities once one is set up and the service has restarted.",
                          systemImage: "externaldrive.badge.questionmark")
                }
            } header: {
                Text("Time Machine")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Footnote("Unsupported feature: it reads the state with a command that Apple does not document. After a macOS update it may stop working. Use at your own risk.")
                    Footnote("The end of a run does not say whether the backup was successful.")
                }
            }
            Section {
                Toggle("Wake over the network", isOn: $model.networkWake)
                if model.networkWake {
                    CommitField("Port", text: $model.networkWakePort)
                }
            } header: {
                Text("Waking")
            } footer: {
                Footnote("For a Mac whose network card does not wake on a magic packet, such as a MacBook with Wi-Fi only. The service then accepts a magic packet for this Mac on this UDP port while the Mac sleeps, and wakes it. Use it with the “Wake a Mac” blueprint. Whether this also works on battery is decided by “Wake for network access” in System Settings.")
            }
        }
        .formStyle(.grouped)
        .task { await model.lookForBackupDisk() }
    }
}

extension SettingsModel {
    // Both are off by default, which stays out of the file.
    var softwareUpdates: Bool {
        get { config.softwareUpdatesEnabled }
        set {
            let simulate = config.softwareUpdates?.simulate   // written by hand, not shown here
            config.softwareUpdates = newValue || simulate != nil ? .init(enabled: newValue, simulate: simulate) : nil
        }
    }
    var timeMachine: Bool {
        get { config.timeMachineEnabled }
        set { config.timeMachine = newValue ? AppConfig.Feature(enabled: true) : nil }
    }

    func lookForBackupDisk() async {
        hasBackupDisk = await Task.detached {
            (try? ToolRunner.run("/usr/bin/tmutil", ["destinationinfo", "-X"], timeout: 10)).flatMap { BackupStatus.hasDestination(plist: $0.output) }
        }.value
    }
}
