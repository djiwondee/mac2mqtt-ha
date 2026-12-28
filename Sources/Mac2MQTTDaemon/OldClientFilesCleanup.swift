import Foundation
import Mac2MQTTCore

/// Removes the empty settings files of our earlier random client IDs. Runs at every start, and finds
/// nothing any more after the first one.
func removeOldClientFiles() {
    let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Preferences")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
    var removed = 0
    for domain in OldClientFiles.domains(in: names) {
        let file = folder.appending(path: "\(domain).plist")
        guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let data = try? Data(contentsOf: file), OldClientFiles.isEmpty(data),
              // macOS keeps settings in memory: also empty there?
              UserDefaults.standard.persistentDomain(forName: domain)?.isEmpty != false else { continue }
        // Let macOS forget the settings first, otherwise it could write the file again.
        UserDefaults.standard.removePersistentDomain(forName: domain)
        CFPreferencesAppSynchronize(domain as CFString)
        if (try? FileManager.default.removeItem(at: file)) != nil || !FileManager.default.fileExists(atPath: file.path) { removed += 1 }
    }
    if removed > 0 { logMessage("Removed \(removed) empty settings files of earlier MQTT connections") }
}
