import AppKit
import Foundation
import Mac2MQTTCore
import Mac2MQTTKeychain
import UniformTypeIdentifiers
import Yams

enum Paths {
    static let home = NSHomeDirectory()
    static let appDir = "\(home)/Library/Application Support/Mac2MQTT"
    /// Früherer Ablageort, wird beim Start der App einmalig umgezogen.
    static let legacyDir = "\(home)/mac2mqtt"
    static let daemonPath = "\(appDir)/mac2mqttd"
    static let nowPlayingLibName = "libMac2MQTTNowPlaying.dylib"
    static let configPath = "\(appDir)/mac2mqtt.yaml"
    static let plistPath = "\(home)/Library/LaunchAgents/com.example.mac2mqttd.plist"
    static let logsPath = "\(home)/Library/Logs/mac2mqttd.log"
    static let errorsPath = "\(home)/Library/Logs/mac2mqttd.error.log"
}

@discardableResult
func run(_ command: String, _ args: [String]) -> (Int32, String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: command)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
    } catch {
        return (-1, "Failed to run \(command): \(error.localizedDescription)")
    }
    process.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let output = String(data: data, encoding: .utf8) ?? ""
    return (process.terminationStatus, output)
}

func ensureBaseFiles() {
    _ = run("/bin/mkdir", ["-p", Paths.appDir])
    _ = run("/bin/mkdir", ["-p", "\(Paths.home)/Library/LaunchAgents"])
    _ = run("/bin/mkdir", ["-p", "\(Paths.home)/Library/Logs"])
}

func bundledResourcePath(_ name: String) -> String? {
    Bundle.main.resourceURL?.appendingPathComponent(name).path
}

func filesDiffer(_ firstPath: String, _ secondPath: String) -> Bool {
    guard let first = try? Data(contentsOf: URL(fileURLWithPath: firstPath)),
          let second = try? Data(contentsOf: URL(fileURLWithPath: secondPath)) else {
        return true
    }
    return first != second
}

func installBundledRuntimeIfNeeded() -> String? {
    let fm = FileManager.default

    guard let bundledDaemon = bundledResourcePath("mac2mqttd") else {
        return String(localized: "Bundled daemon not found. Please rebuild the app.")
    }

    do {
        if !fm.fileExists(atPath: Paths.daemonPath) {
            try fm.copyItem(atPath: bundledDaemon, toPath: Paths.daemonPath)
            _ = run("/bin/chmod", ["755", Paths.daemonPath])
        } else if filesDiffer(bundledDaemon, Paths.daemonPath) {
            try fm.removeItem(atPath: Paths.daemonPath)
            try fm.copyItem(atPath: bundledDaemon, toPath: Paths.daemonPath)
            _ = run("/bin/chmod", ["755", Paths.daemonPath])
        }

        // Now-Playing-Helfer (wird von mac2mqttd über /usr/bin/perl geladen)
        if let bundledLib = bundledResourcePath(Paths.nowPlayingLibName), fm.fileExists(atPath: bundledLib) {
            let target = "\(Paths.appDir)/\(Paths.nowPlayingLibName)"
            if !fm.fileExists(atPath: target) || filesDiffer(bundledLib, target) {
                try? fm.removeItem(atPath: target)
                try fm.copyItem(atPath: bundledLib, toPath: target)
            }
        }

        if !fm.fileExists(atPath: Paths.configPath) {
            let legacyConfig = "\(Paths.legacyDir)/mac2mqtt.yaml"
            if fm.fileExists(atPath: legacyConfig) {
                try fm.copyItem(atPath: legacyConfig, toPath: Paths.configPath)
            } else if let bundledConfig = bundledResourcePath("mac2mqtt.yaml.example"), fm.fileExists(atPath: bundledConfig) {
                try fm.copyItem(atPath: bundledConfig, toPath: Paths.configPath)
            } else {
                let yaml = try YAMLEncoder().encode(defaultConfig())
                try yaml.write(toFile: Paths.configPath, atomically: true, encoding: .utf8)
            }
            restrictConfigPermissions()
        }
    } catch {
        return String(localized: "Runtime installation failed: \(error.localizedDescription)")
    }

    return nil
}

func defaultConfig() -> AppConfig {
    AppConfig(
        computerName: Host.current().localizedName?.replacingOccurrences(of: " ", with: "-").lowercased() ?? "my-macbook",
        mqtt: .init(host: "127.0.0.1", port: 1883, username: nil, password: nil, useTLS: false, keepAliveSeconds: 30),
        topics: .init(base: "mac2mqtt"),
        intervals: .init(volumeSeconds: 2, batterySeconds: 60, displaySeconds: 5, mediaSeconds: 1)
    )
}

func loadConfig() -> AppConfig {
    let path = Paths.configPath
    guard FileManager.default.fileExists(atPath: path),
          let content = try? String(contentsOfFile: path, encoding: .utf8),
          let cfg = try? YAMLDecoder().decode(AppConfig.self, from: content) else {
        return defaultConfig()
    }
    return cfg
}

func saveConfig(_ config: AppConfig) -> String? {
    do {
        let yaml = try YAMLEncoder().encode(config)
        try yaml.write(toFile: Paths.configPath, atomically: true, encoding: .utf8)
        restrictConfigPermissions()
        return nil
    } catch {
        return String(localized: "The configuration could not be saved: \(error.localizedDescription)")
    }
}

/// Config nur für den eigenen Benutzer lesbar machen.
func restrictConfigPermissions() {
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.configPath)
}

/// Passwort in den Schlüsselbund, der Rest in die YAML. Scheitert der Schlüsselbund, bleibt die YAML unverändert.
func saveSettings(_ config: AppConfig) -> String? {
    do {
        if let password = config.mqtt.password, !password.isEmpty {
            try MQTTPassword.save(password)
        } else {
            try MQTTPassword.delete()
        }
    } catch {
        return String(localized: "The password could not be saved: \(error.localizedDescription)")
    }
    var stored = config
    stored.mqtt.password = nil
    return saveConfig(stored)
}

/// Übernimmt einmalig ein Klartext-Passwort aus der YAML in den Schlüsselbund – erst wenn der
/// installierte Dienst aktuell ist, denn ältere Versionen lesen nur die YAML.
func movePasswordToKeychainIfNeeded() -> String? {
    let config = loadConfig()
    guard let password = config.mqtt.password, !password.isEmpty,
          let bundledDaemon = bundledResourcePath("mac2mqttd"),
          !filesDiffer(bundledDaemon, Paths.daemonPath) else { return nil }
    return saveSettings(config)
}

func writeLaunchAgentPlist() -> String? {
    let content = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>Label</key>
        <string>com.example.mac2mqttd</string>
        <key>ProgramArguments</key>
        <array>
            <string>\(Paths.daemonPath)</string>
            <string>--config</string>
            <string>\(Paths.configPath)</string>
        </array>
        <key>WorkingDirectory</key>
        <string>\(Paths.appDir)</string>
        <key>RunAtLoad</key>
        <true/>
        <key>KeepAlive</key>
        <true/>
        <key>StandardOutPath</key>
        <string>\(Paths.logsPath)</string>
        <key>StandardErrorPath</key>
        <string>\(Paths.errorsPath)</string>
    </dict>
    </plist>
    """
    do {
        try content.write(toFile: Paths.plistPath, atomically: true, encoding: .utf8)
        return nil
    } catch {
        return String(localized: "The LaunchAgent plist could not be written: \(error.localizedDescription)")
    }
}

enum ServiceState {
    case stopped      // nicht in launchd geladen
    case notRunning   // geladen, aber der Prozess läuft nicht (z. B. Absturz beim Start)
    case running
}

func serviceState() -> ServiceState {
    let (code, out) = run("/bin/launchctl", ["print", "gui/\(getuid())/com.example.mac2mqttd"])
    guard code == 0 else { return .stopped }
    return out.contains("\n\tstate = running") ? .running : .notRunning
}

/// Lädt den Dienst (neu) in launchd; RunAtLoad startet ihn dabei. Gibt bei Misserfolg den Fehlertext zurück.
func loadService() -> String? {
    let domain = "gui/\(getuid())"
    _ = run("/bin/launchctl", ["bootout", "\(domain)/com.example.mac2mqttd"])
    // bootout kehrt evtl. zurück, bevor der Dienst beendet ist; bootstrap würde dann scheitern.
    for _ in 0..<50 where serviceState() != .stopped { usleep(100_000) }
    _ = run("/bin/launchctl", ["enable", "\(domain)/com.example.mac2mqttd"])
    let (code, out) = run("/bin/launchctl", ["bootstrap", domain, Paths.plistPath])
    return code == 0 ? nil : out.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Zieht eine Installation aus ~/mac2mqtt nach Application Support um: kopieren, LaunchAgent umstellen,
/// Dienst (falls er lief) neu starten. Alte Dateien werden erst gelöscht, wenn alles geklappt hat.
func migrateLegacyInstallIfNeeded() -> String? {
    let fm = FileManager.default
    let legacyConfig = "\(Paths.legacyDir)/mac2mqtt.yaml"
    let legacyDaemon = "\(Paths.legacyDir)/mac2mqttd"
    guard fm.fileExists(atPath: legacyConfig) || fm.fileExists(atPath: legacyDaemon),
          let bundledDaemon = bundledResourcePath("mac2mqttd"), fm.fileExists(atPath: bundledDaemon) else { return nil }

    if let error = installBundledRuntimeIfNeeded() { return error }

    if fm.fileExists(atPath: Paths.plistPath) {
        let wasLoaded = serviceState() != .stopped
        if let error = writeLaunchAgentPlist() { return error }
        if wasLoaded, let error = loadService() {
            return String(localized: "The service could not be started after the move: \(error)")
        }
    }

    // Nur eigene Dateien löschen; die alte Config nur, wenn sie unverändert übernommen wurde.
    for name in ["mac2mqttd", Paths.nowPlayingLibName, "mac2mqttd.lock"] {
        try? fm.removeItem(atPath: "\(Paths.legacyDir)/\(name)")
    }
    if !filesDiffer(legacyConfig, Paths.configPath) { try? fm.removeItem(atPath: legacyConfig) }
    rmdir(Paths.legacyDir)   // löscht den Ordner nur, wenn er leer ist
    return nil
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var logsWindow: NSWindow?
    private var updateTimer: Timer?
    private var updateMenuItem: NSMenuItem?
    private var availableRelease: ReleaseInfo?
    private var updateBusy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        ensureBaseFiles()
        let migrationError = migrateLegacyInstallIfNeeded()
        if migrationError == nil { syncRuntimeIfBundleChanged() }
        buildMenu()
        refreshStateTitle()
        if let migrationError {
            showAlert(String(localized: "Moving to Application Support failed"), migrationError)
        } else if let error = movePasswordToKeychainIfNeeded() {
            showAlert(String(localized: "The password was not moved to the keychain"), error)
        }
        // Automatisch nach Updates suchen: kurz nach dem Start, danach alle 24 Stunden
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.checkForUpdates(interactive: false) }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForUpdates(interactive: false) }
        }
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = makeMenuBarIcon()
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.title = ""

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: String(localized: "Status: \("…")"), action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Start Service"), action: #selector(startService), keyEquivalent: "s"))
        menu.addItem(NSMenuItem(title: String(localized: "Stop Service"), action: #selector(stopService), keyEquivalent: "x"))
        menu.addItem(NSMenuItem(title: String(localized: "Restart Service"), action: #selector(restartService), keyEquivalent: "r"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Settings"), action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: String(localized: "Logs"), action: #selector(openLogs), keyEquivalent: "l"))
        menu.addItem(.separator())
        let update = NSMenuItem(title: String(localized: "Check for Updates …"), action: #selector(updateMenuClicked), keyEquivalent: "u")
        menu.addItem(update)
        updateMenuItem = update
        let version = NSMenuItem(title: String(localized: "Version \(Updater.currentVersion)"), action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Quit"), action: #selector(quitApp), keyEquivalent: "q"))

        menu.items.forEach { $0.target = self }
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Der Status ist nur im offenen Menü zu sehen, also reicht eine Abfrage beim Öffnen.
    func menuWillOpen(_ menu: NSMenu) {
        refreshStateTitle()
    }

    private func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()

        NSColor.labelColor.set()

        // NSBezierPath nutzt die eigene Linienstärke, nicht die des Grafikkontexts.
        func stroke(_ path: NSBezierPath) {
            path.lineWidth = 1.2
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.stroke()
        }

        // Outer rounded shape: hybrid Finder/remote shell.
        let outer = NSBezierPath(roundedRect: NSRect(x: 1.2, y: 1.2, width: 15.6, height: 15.6), xRadius: 4.2, yRadius: 4.2)
        stroke(outer)

        // Vertical split like Finder face.
        let split = NSBezierPath()
        split.move(to: NSPoint(x: 9.0, y: 2.5))
        split.line(to: NSPoint(x: 9.0, y: 15.5))
        stroke(split)

        // Left side: finder-like eye + smile.
        let leftEye = NSBezierPath(ovalIn: NSRect(x: 5.2, y: 11.1, width: 1.5, height: 1.5))
        leftEye.fill()

        let smile = NSBezierPath()
        smile.move(to: NSPoint(x: 4.8, y: 6.5))
        smile.curve(to: NSPoint(x: 8.0, y: 5.7),
                    controlPoint1: NSPoint(x: 5.8, y: 5.2),
                    controlPoint2: NSPoint(x: 6.9, y: 5.3))
        stroke(smile)

        // Right side: remote control directional ring + buttons.
        let ring = NSBezierPath(ovalIn: NSRect(x: 10.2, y: 9.0, width: 4.0, height: 4.0))
        stroke(ring)

        let center = NSBezierPath(ovalIn: NSRect(x: 11.7, y: 10.5, width: 1.0, height: 1.0))
        center.fill()

        let button1 = NSBezierPath(ovalIn: NSRect(x: 11.0, y: 6.2, width: 1.2, height: 1.2))
        button1.fill()
        let button2 = NSBezierPath(ovalIn: NSRect(x: 13.0, y: 6.2, width: 1.2, height: 1.2))
        button2.fill()

        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    private func setStatus(_ text: String) {
        statusItem.menu?.items.first?.title = String(localized: "Status: \(text)")
    }

    private func refreshStateTitle() {
        switch serviceState() {
        case .running: setStatus(runningStatus())
        case .notRunning: setStatus(String(localized: "not running – see Logs"))
        case .stopped: setStatus(String(localized: "stopped"))
        }
    }

    private func runningStatus() -> String {
        guard let status = ConnectionStatus.read(fromDirectory: Paths.appDir) else { return String(localized: "running") }
        switch status.state {
        case .connecting: return String(localized: "connecting to \(status.broker) …")
        case .connected: return String(localized: "connected to \(status.broker)")
        case .disconnected: return String(localized: "no connection to \(status.broker) – see Logs")
        case .rejected: return String(localized: "\(status.broker) rejects user or password")
        }
    }

    @objc private func startService() {
        launchService()
    }

    /// false, wenn der Start scheiterte; der Fehler wurde dann schon angezeigt.
    @discardableResult
    private func launchService() -> Bool {
        if let installError = installBundledRuntimeIfNeeded() {
            showAlert(String(localized: "Installation error"), installError)
            return false
        }
        if let err = writeLaunchAgentPlist() {
            showAlert(String(localized: "Error"), err)
            return false
        }
        if let error = loadService() {
            refreshStateTitle()
            showAlert(String(localized: "The service could not be started"), error)
            return false
        }
        // Ein Absturz direkt nach dem Start (z. B. ungültige Config) zeigt sich erst kurz danach.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            refreshStateTitle()
            if serviceState() == .notRunning {
                showAlert(String(localized: "The service is not running"), String(localized: "mac2mqttd was started but quit again immediately. The cause is shown under “Logs” in the menu."))
            }
        }
        return true
    }

    @objc private func stopService() {
        let uid = String(getuid())
        _ = run("/bin/launchctl", ["bootout", "gui/\(uid)/com.example.mac2mqttd"])
        refreshStateTitle()
    }

    @objc private func restartService() {
        stopService()
        startService()
    }

    @objc private func openSettings() {
        // Auch im Dock abgelegt gilt als offen, sonst gingen die Eingaben verloren.
        if let settingsWindow, settingsWindow.isVisible || settingsWindow.isMiniaturized {
            bringToFront(settingsWindow)
            return
        }
        var cfg = loadConfig()
        if (cfg.mqtt.password ?? "").isEmpty {
            do { cfg.mqtt.password = try MQTTPassword.read() } catch {
                // Nicht mit leerem Feld öffnen: Speichern würde das Passwort sonst löschen.
                showAlert(String(localized: "The password could not be read"), error.localizedDescription)
                return
            }
        }
        let vc = SettingsViewController(config: cfg) { [weak self] newConfig in
            self?.save(newConfig)
        }
        let window = NSWindow(contentViewController: vc)
        window.isReleasedWhenClosed = false   // gehört ARC, sonst doppelt freigegeben
        window.title = String(localized: "mac2mqtt Settings")
        window.setContentSize(NSSize(width: 540, height: vc.view.fittingSize.height))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.center()
        bringToFront(window)
        settingsWindow = window
    }

    /// Reine Menüleisten-Apps werden beim Klick ins Menü nicht aktiv: Ohne activate
    /// öffnet sich das Fenster hinter der App, die gerade vorne ist.
    private func bringToFront(_ window: NSWindow) {
        window.collectionBehavior.insert(.moveToActiveSpace)
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Greift auch, wenn macOS die Aktivierung verzögert oder ablehnt.
        window.orderFrontRegardless()
    }

    private func save(_ config: AppConfig) {
        if let error = saveSettings(config) {
            // Fenster bleibt offen, damit die Eingaben nicht verloren gehen.
            showAlert(String(localized: "Error"), error)
            return
        }
        settingsWindow?.close()
        // Ohne LaunchAgent wurde der Dienst auf diesem Mac noch nie eingerichtet.
        if serviceState() != .stopped {
            stopService()   // der Dienst liest die Konfiguration nur beim Start
            guard launchService() else { return }
            showAlert(String(localized: "Saved"), String(localized: "The configuration has been saved and the service restarted."))
        } else if FileManager.default.fileExists(atPath: Paths.plistPath) {
            showAlert(String(localized: "Saved"), String(localized: "The configuration has been saved."))
        } else if askToStartService() {
            startService()
        }
    }

    private func askToStartService() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Start the service now?")
        alert.informativeText = String(localized: "The configuration has been saved. This Mac is only connected to the MQTT broker while the service is running; from then on it starts automatically at every login.")
        alert.addButton(withTitle: String(localized: "Start Service"))
        alert.addButton(withTitle: String(localized: "Later"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func openLogs() {
        if let logsWindow, logsWindow.isVisible || logsWindow.isMiniaturized {
            bringToFront(logsWindow)
            return
        }
        let vc = LogsViewController()
        let window = NSWindow(contentViewController: vc)
        window.isReleasedWhenClosed = false
        window.title = String(localized: "mac2mqtt Logs")
        window.setContentSize(NSSize(width: 820, height: 500))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.center()
        bringToFront(window)
        logsWindow = window
    }

    @objc private func updateMenuClicked() {
        if let release = availableRelease {
            offer(release)
        } else {
            checkForUpdates(interactive: true)
        }
    }

    /// interactive = vom Menü ausgelöst (dann auch „aktuell“/Fehler melden).
    private func checkForUpdates(interactive: Bool) {
        guard !updateBusy else { return }
        updateBusy = true
        Task { @MainActor in
            defer { updateBusy = false }
            do {
                let release = try await Updater.fetchLatest()
                guard Updater.isNewer(release.version, than: Updater.referenceVersion) else {
                    availableRelease = nil
                    updateMenuItem?.title = String(localized: "Check for Updates …")
                    if interactive { showAlert(String(localized: "No update"), Updater.installsUpdates
                        ? String(localized: "Mac2MQTT \(Updater.currentVersion) is up to date.")
                        : String(localized: "There is no newer original version. This build is based on \(Updater.upstreamVersion).")) }
                    return
                }
                availableRelease = release
                updateMenuItem?.title = Updater.installsUpdates
                    ? String(localized: "Install update \(release.version) …")
                    : String(localized: "View new original version \(release.version) …")
                // Automatisch nur einmal pro Version nachfragen
                let key = "updateAskedVersion"
                if interactive || UserDefaults.standard.string(forKey: key) != release.version {
                    UserDefaults.standard.set(release.version, forKey: key)
                    offer(release)
                }
            } catch {
                if interactive { showAlert(String(localized: "Update check failed"), error.localizedDescription) }
            }
        }
    }

    private func offer(_ release: ReleaseInfo) {
        if Updater.installsUpdates { askToInstall(release) } else { showNewVersion(release) }
    }

    private func shortNotes(_ release: ReleaseInfo) -> String {
        release.notes.count > 900 ? String(release.notes.prefix(900)) + " …" : release.notes
    }

    /// Nur Hinweis: öffnet auf Wunsch die Release-Seite, lädt und installiert nichts.
    private func showNewVersion(_ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = String(localized: "The original Mac2MQTT \(release.version) is available")
        alert.informativeText = String(localized: "This is your own build, based on \(Updater.upstreamVersion). It is not updated automatically.\n\n\(shortNotes(release))")
        alert.addButton(withTitle: String(localized: "View Release"))
        alert.addButton(withTitle: String(localized: "Later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.pageURL) }
    }

    private func askToInstall(_ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Mac2MQTT \(release.version) is available")
        alert.informativeText = String(localized: "Installed: \(Updater.currentVersion)\n\n\(shortNotes(release))\n\nThe app will be replaced and restarted; the service is then updated automatically.")
        alert.addButton(withTitle: String(localized: "Install"))
        alert.addButton(withTitle: String(localized: "Later"))
        alert.addButton(withTitle: String(localized: "View Release"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            updateMenuItem?.title = String(localized: "Installing update …")
            Task { @MainActor in
                do { try await Updater.install(release) } catch {
                    updateMenuItem?.title = String(localized: "Install update \(release.version) …")
                    showAlert(String(localized: "Update failed"), error.localizedDescription)
                }
            }
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

final class SettingsViewController: NSViewController {
    private var config: AppConfig
    private let onSave: (AppConfig) -> Void

    private let computerName = NSTextField()
    private let mqttHost = NSTextField()
    private let mqttPort = NSTextField()
    private let mqttUser = NSTextField()
    private let mqttPass = NSSecureTextField()
    private let mqttTls = NSButton(checkboxWithTitle: String(localized: "Enable MQTT TLS"), target: nil, action: nil)
    private let topicBase = NSTextField()
    private let volumeInterval = NSTextField()
    private let batteryInterval = NSTextField()
    private let displayInterval = NSTextField()
    private let mediaInterval = NSTextField()
    private let discovery = NSButton(checkboxWithTitle: String(localized: "Announce this Mac to Home Assistant"), target: nil, action: nil)
    private let area = NSTextField()
    private let apps = NSTextView()

    init(config: AppConfig, onSave: @escaping (AppConfig) -> Void) {
        self.config = config
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        view = root

        let grid = NSGridView(views: [
            [label(String(localized: "Computer name")), computerName],
            [label(String(localized: "MQTT host")), mqttHost],
            [label(String(localized: "MQTT port")), mqttPort],
            [label(String(localized: "MQTT user")), mqttUser],
            [label(String(localized: "MQTT password")), mqttPass],
            [label(String(localized: "Topic base")), topicBase],
            [label(String(localized: "Volume interval (s)")), volumeInterval],
            [label(String(localized: "Battery interval (s)")), batteryInterval],
            [label(String(localized: "Display interval (s)")), displayInterval],
            [label(String(localized: "Media interval (s)")), mediaInterval],
            [label(String(localized: "Home Assistant area")), area],
            [label(String(localized: "Apps that may be started")), appList()]
        ])
        area.placeholderString = String(localized: "optional, used when the device is first created")
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        grid.column(at: 1).width = 300

        let cancelButton = NSButton(title: String(localized: "Cancel"), target: self, action: #selector(cancelTapped))
        cancelButton.keyEquivalent = "\u{1b}"   // Escape
        let saveButton = NSButton(title: String(localized: "Save"), target: self, action: #selector(saveTapped))
        saveButton.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancelButton, saveButton])
        buttons.spacing = 12
        buttons.translatesAutoresizingMaskIntoConstraints = false
        mqttTls.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(grid)
        discovery.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(mqttTls)
        root.addSubview(discovery)
        root.addSubview(buttons)

        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            grid.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            mqttTls.topAnchor.constraint(equalTo: grid.bottomAnchor, constant: 16),
            mqttTls.leadingAnchor.constraint(equalTo: grid.leadingAnchor),

            discovery.topAnchor.constraint(equalTo: mqttTls.bottomAnchor, constant: 8),
            discovery.leadingAnchor.constraint(equalTo: grid.leadingAnchor),

            buttons.topAnchor.constraint(equalTo: discovery.bottomAnchor, constant: 20),
            buttons.trailingAnchor.constraint(equalTo: grid.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20)
        ])

        fillValues()
    }

    /// Textfeld mit einer App pro Zeile und Knopf zum Auswählen.
    private func appList() -> NSView {
        apps.isRichText = false
        apps.font = .systemFont(ofSize: 12)
        apps.autoresizingMask = [.width]
        apps.isAutomaticSpellingCorrectionEnabled = false
        apps.isAutomaticTextReplacementEnabled = false
        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.documentView = apps
        let choose = NSButton(title: String(localized: "Choose App …"), target: self, action: #selector(chooseApp))
        let stack = NSStackView(views: [scroll, choose])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        scroll.heightAnchor.constraint(equalToConstant: 70).isActive = true
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private var appEntries: [String] {
        apps.string.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    @objc private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let names = panel.urls.map { $0.deletingPathExtension().lastPathComponent }
        apps.string = (appEntries + names.filter { !appEntries.contains($0) }).joined(separator: "\n")
    }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 12)
        return l
    }

    private func fillValues() {
        computerName.stringValue = config.computerName
        mqttHost.stringValue = config.mqtt.host
        mqttPort.stringValue = String(config.mqtt.port)
        mqttUser.stringValue = config.mqtt.username ?? ""
        mqttPass.stringValue = config.mqtt.password ?? ""
        topicBase.stringValue = config.topics.base
        volumeInterval.stringValue = String(Int(config.intervals.volumeSeconds))
        batteryInterval.stringValue = String(Int(config.intervals.batterySeconds))
        displayInterval.stringValue = String(Int(config.intervals.displaySeconds ?? 5))
        mediaInterval.stringValue = String(Int(config.intervals.mediaSeconds ?? 1))
        mqttTls.state = config.mqtt.useTLS ? .on : .off
        discovery.state = config.discoveryEnabled ? .on : .off
        area.stringValue = config.homeAssistant?.suggestedArea ?? ""
        apps.string = config.allowedApps.joined(separator: "\n")
    }

    @objc private func cancelTapped() {
        view.window?.close()
    }

    @objc private func saveTapped() {
        config.computerName = computerName.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.mqtt.host = mqttHost.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.mqtt.port = Int(mqttPort.stringValue) ?? 1883
        config.mqtt.username = mqttUser.stringValue.isEmpty ? nil : mqttUser.stringValue
        config.mqtt.password = mqttPass.stringValue.isEmpty ? nil : mqttPass.stringValue
        config.mqtt.useTLS = mqttTls.state == .on
        config.topics.base = topicBase.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.intervals.volumeSeconds = TimeInterval(Int(volumeInterval.stringValue) ?? 2)
        config.intervals.batterySeconds = TimeInterval(Int(batteryInterval.stringValue) ?? 60)
        config.intervals.displaySeconds = TimeInterval(Int(displayInterval.stringValue) ?? 5)
        config.intervals.mediaSeconds = TimeInterval(Int(mediaInterval.stringValue) ?? 1)
        var homeAssistant = config.homeAssistant ?? .init()
        homeAssistant.discovery = discovery.state == .on
        let areaName = area.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        homeAssistant.suggestedArea = areaName.isEmpty ? nil : areaName
        config.homeAssistant = homeAssistant
        config.apps = appEntries
        onSave(config)
    }
}

final class LogsViewController: NSViewController {
    private let textView = NSTextView()
    private var timer: Timer?

    override func loadView() {
        let root = NSView()
        view = root

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.autoresizingMask = [.width]
        root.addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)
        ])
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        var text = (try? String(contentsOfFile: Paths.logsPath, encoding: .utf8)) ?? ""
        // stderr enthält nur noch, was nicht vom Dienst selbst protokolliert wird (z. B. Swift-Abstürze).
        if let errors = try? String(contentsOfFile: Paths.errorsPath, encoding: .utf8), !errors.isEmpty {
            text += "\n=== stderr ===\n\(errors)"
        }
        if text.isEmpty { text = String(localized: "(no log entries yet)") }
        guard text != textView.string else { return }
        // Neueste Einträge stehen unten: mitlaufen, außer es wurde hochgescrollt.
        let atEnd = textView.string.isEmpty || textView.visibleRect.maxY >= textView.bounds.maxY - 20
        textView.string = text
        if atEnd { textView.scrollToEndOfDocument(nil) }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
