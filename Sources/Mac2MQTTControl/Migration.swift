import AppKit
import Foundation
import Mac2MQTTCore
import Mac2MQTTKeychain

/// Einmaliger Umzug von „Mac2MQTT“ zu „Mac2MQTT-HA“, solange es noch keine neuen Einstellungen gibt.
/// Einstellungen und Passwort werden immer kopiert. Dienst und alte Dateien übernimmt der Umzug nur, wenn
/// sie von einer früheren Version dieser App stammen; eine Installation des Originals bleibt unberührt.
struct Migration {
    var old = AppIdentity.previous
    var new = AppIdentity.current
    var home = NSHomeDirectory()
    /// Legt Dienst und Helfer im neuen Ordner ab; Fehlertext oder nil.
    var installRuntime: () -> String?
    var writeLaunchAgent: () -> String?

    private var oldDir: String { old.supportDirectory(home: home) }
    private var newDir: String { new.supportDirectory(home: home) }
    private var oldConfig: String { "\(oldDir)/mac2mqtt.yaml" }
    private var newConfig: String { "\(newDir)/mac2mqtt.yaml" }

    /// Gibt bei Misserfolg den Fehlertext zurück. Der alte Stand läuft dann weiter, und der nächste
    /// Start versucht es erneut.
    @MainActor
    func runIfNeeded() -> String? {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: newConfig), fm.fileExists(atPath: oldConfig) else { return nil }
        // Diese Datei legt das Original nicht an.
        let isOurs = fm.fileExists(atPath: "\(oldDir)/\(AppLocation.fileName)")
        do {
            try fm.createDirectory(atPath: newDir, withIntermediateDirectories: true)
            if let password = try MQTTPassword.read(service: old.keychainService)
                ?? MQTTPassword.read(service: old.keychainService, account: MQTTPassword.originalAccount) {
                try MQTTPassword.save(password, service: new.keychainService)
            }
            try fm.copyItem(atPath: oldConfig, toPath: newConfig)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: newConfig)
        } catch {
            try? fm.removeItem(atPath: newConfig)
            return error.localizedDescription
        }
        guard isOurs else { return nil }

        for app in NSRunningApplication.runningApplications(withBundleIdentifier: old.bundleID) { app.terminate() }

        let oldAgent = old.launchAgentPath(home: home), newAgent = new.launchAgentPath(home: home)
        let wasLoaded = serviceState(old.serviceLabel) != .stopped
        var error = installRuntime()
        if error == nil, fm.fileExists(atPath: oldAgent) {
            error = writeLaunchAgent()
            // Nie beide zugleich: Sie würden dieselben Topics bedienen.
            if error == nil, wasLoaded {
                unloadService(old.serviceLabel)
                error = loadService(new.serviceLabel, plist: newAgent)
            }
        }
        if let error {
            unloadService(new.serviceLabel)
            try? fm.removeItem(atPath: newAgent)
            try? fm.removeItem(atPath: newConfig)
            if wasLoaded, serviceState(old.serviceLabel) == .stopped { _ = loadService(old.serviceLabel, plist: oldAgent) }
            return error
        }

        // Ab hier läuft der neue Stand. Nur eigene Dateien löschen.
        try? fm.removeItem(atPath: oldAgent)
        for name in ["mac2mqttd", "libMac2MQTTNowPlaying.dylib", "mac2mqttd.lock", "status.json", AppLocation.fileName] {
            try? fm.removeItem(atPath: "\(oldDir)/\(name)")
        }
        if !filesDiffer(oldConfig, newConfig) { try? fm.removeItem(atPath: oldConfig) }
        rmdir(oldDir)   // löscht den Ordner nur, wenn er leer ist
        try? MQTTPassword.delete(service: old.keychainService)
        return nil
    }
}
